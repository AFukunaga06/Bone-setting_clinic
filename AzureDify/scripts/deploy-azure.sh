#!/bin/bash

# =====================================
# Dify Azure セキュアデプロイメント自動化スクリプト
# =====================================

# Exit on error, undefined variable, or pipeline failure
set -euo pipefail

# Resolve script and repository root directory
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
cd "$ROOT_DIR"

# 設定変数
TIMESTAMP=$(date +%s)
RESOURCE_GROUP="dify-production-rg-${TIMESTAMP}"
LOCATION="westus2"
VM_NAME="dify-vm"
VM_SIZE="Standard_B2s"
STORAGE_ACCOUNT="difysecurestorage${RANDOM}"
KEYVAULT_NAME="dify-keyvault-${RANDOM}"
VNET_NAME="dify-vnet"
SUBNET_NAME="dify-subnet"
NSG_NAME="dify-nsg"
LOG_WORKSPACE="dify-logs"

# 色付きログ出力
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    
    # リソースのクリーンアップを提案
    if [[ -n "${RESOURCE_GROUP:-}" ]]; then
        echo -e "${YELLOW}リソースをクリーンアップするには以下を実行してください:${NC}"
        echo "az group delete --name $RESOURCE_GROUP --yes --no-wait"
    fi
    
    exit 1
}

# リトライ機能付きのコマンド実行
retry_command() {
    local cmd="$1"
    local max_attempts="${2:-3}"
    local delay="${3:-10}"
    
    for i in $(seq 1 $max_attempts); do
        log "コマンド実行中 (試行 $i/$max_attempts): $cmd"
        if eval "$cmd"; then
            return 0
        fi
        
        if [[ $i -lt $max_attempts ]]; then
            warn "コマンドが失敗しました。$delay 秒後に再試行します..."
            sleep $delay
        fi
    done
    
    error "コマンドが $max_attempts 回失敗しました: $cmd"
}

# 前提条件チェック
check_prerequisites() {
    log "前提条件をチェックしています..."
    
    if ! command -v az &> /dev/null; then
        error "Azure CLI がインストールされていません"
    fi
    
    if ! az account show &> /dev/null; then
        error "Azure にログインしていません。'az login' を実行してください"
    fi
    
    if ! command -v openssl &> /dev/null; then
        error "OpenSSL がインストールされていません"
    fi
    
    log "前提条件チェック完了"
}

# リソースグループの作成
create_resource_group() {
    log "リソースグループを作成しています..."
    
    az group create \
        --name "$RESOURCE_GROUP" \
        --location "$LOCATION" \
        --tags Environment=Production Application=Dify SecurityLevel=High
    
    log "リソースグループ '$RESOURCE_GROUP' を作成しました"
}

# ネットワークセキュリティの設定
setup_network_security() {
    log "ネットワークセキュリティを設定しています..."
    
    # VNet の作成
    az network vnet create \
        --resource-group "$RESOURCE_GROUP" \
        --name "$VNET_NAME" \
        --address-prefix 10.0.0.0/16 \
        --subnet-name "$SUBNET_NAME" \
        --subnet-prefix 10.0.1.0/24
    
    # NSG の作成
    az network nsg create \
        --resource-group "$RESOURCE_GROUP" \
        --name "$NSG_NAME"
    
    # HTTPS アクセス許可
    az network nsg rule create \
        --resource-group "$RESOURCE_GROUP" \
        --nsg-name "$NSG_NAME" \
        --name "allow-https" \
        --protocol tcp \
        --direction inbound \
        --source-address-prefix '*' \
        --source-port-range '*' \
        --destination-address-prefix '*' \
        --destination-port-range 443 \
        --access allow \
        --priority 1000
    
    # HTTP リダイレクト用
    az network nsg rule create \
        --resource-group "$RESOURCE_GROUP" \
        --nsg-name "$NSG_NAME" \
        --name "allow-http-redirect" \
        --protocol tcp \
        --direction inbound \
        --source-address-prefix '*' \
        --source-port-range '*' \
        --destination-address-prefix '*' \
        --destination-port-range 80 \
        --access allow \
        --priority 1010
    
    # SSH アクセス（管理用）
    SSH_SOURCE_IP="${SSH_SOURCE_IP:-0.0.0.0/0}"
    log "SSH接続元IP範囲: $SSH_SOURCE_IP"
    az network nsg rule create \
        --resource-group "$RESOURCE_GROUP" \
        --nsg-name "$NSG_NAME" \
        --name "allow-ssh-mgmt" \
        --protocol tcp \
        --direction inbound \
        --source-address-prefix "$SSH_SOURCE_IP" \
        --source-port-range '*' \
        --destination-address-prefix '*' \
        --destination-port-range 22 \
        --access allow \
        --priority 1020
    
    log "ネットワークセキュリティの設定が完了しました"
}

# Storage Account の作成
create_storage_account() {
    log "セキュアな Storage Account を作成しています..."
    
    az storage account create \
        --name "$STORAGE_ACCOUNT" \
        --resource-group "$RESOURCE_GROUP" \
        --location "$LOCATION" \
        --sku Standard_LRS \
        --https-only true \
        --min-tls-version TLS1_2 \
        --allow-blob-public-access false
    
    # Container の作成
    az storage container create \
        --name "dify-files" \
        --account-name "$STORAGE_ACCOUNT" \
        --public-access off
    
    # バックアップ用 Container
    az storage container create \
        --name "dify-backups" \
        --account-name "$STORAGE_ACCOUNT" \
        --public-access off
    
    log "Storage Account '$STORAGE_ACCOUNT' を作成しました"
}

# Key Vault の作成と秘密情報の設定
create_key_vault() {
    log "Key Vault を作成し、秘密情報を設定しています..."
    
    # 現在のユーザーIDを取得
    CURRENT_USER_ID=$(az ad signed-in-user show --query id -o tsv)
    
    az keyvault create \
        --name "$KEYVAULT_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --location "$LOCATION" \
        --enable-rbac-authorization \
        --enable-purge-protection
    
    # 現在のユーザーにKey Vault Secrets Officerロールを付与
    log "Key Vault への管理権限を設定しています..."
    az role assignment create \
        --assignee "$CURRENT_USER_ID" \
        --role "Key Vault Secrets Officer" \
        --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.KeyVault/vaults/$KEYVAULT_NAME"
    
    # 権限の反映を待つ
    sleep 30
    
    # 強力なパスワードの生成
    DB_PASSWORD=$(openssl rand -base64 32)
    REDIS_PASSWORD=$(openssl rand -base64 32)
    SECRET_KEY=$(openssl rand -base64 64)
    SANDBOX_API_KEY=$(openssl rand -base64 32)
    WEAVIATE_API_KEY=$(openssl rand -base64 32)
    
    # 秘密情報の格納（リトライ機能付き）
    log "秘密情報を格納しています..."
    for i in {1..3}; do
        if az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "db-password" --value "$DB_PASSWORD" 2>/dev/null; then
            break
        fi
        log "秘密情報の格納を再試行中... ($i/3)"
        sleep 10
    done
    
    az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "redis-password" --value "$REDIS_PASSWORD"
    az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "secret-key" --value "$SECRET_KEY"
    az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "sandbox-api-key" --value "$SANDBOX_API_KEY"
    az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "weaviate-api-key" --value "$WEAVIATE_API_KEY"
    
    log "Key Vault '$KEYVAULT_NAME' と秘密情報を設定しました"
}

# VM の作成
create_vm() {
    log "セキュアな VM を作成しています..."
    
    # SSH キーペアの生成（存在しない場合）
    if [ ! -f ~/.ssh/id_rsa ]; then
        ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
        log "新しいSSHキーペアを生成しました"
    fi
    
    az vm create \
        --resource-group "$RESOURCE_GROUP" \
        --name "$VM_NAME" \
        --image Ubuntu2204 \
        --size "$VM_SIZE" \
        --vnet-name "$VNET_NAME" \
        --subnet "$SUBNET_NAME" \
        --nsg "$NSG_NAME" \
        --storage-sku Premium_LRS \
        --os-disk-size-gb 128 \
        --authentication-type ssh \
        --ssh-key-values ~/.ssh/id_rsa.pub \
        --assign-identity
    
    # VM の IP アドレス取得
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    log "VM '$VM_NAME' を作成しました (IP: $VM_IP)"
}

# VM に Managed Identity のアクセス権限を付与
configure_vm_permissions() {
    log "VM の Managed Identity にアクセス権限を付与しています..."
    
    # VM Managed Identity の Principal ID を取得（リトライ機能付き）
    VM_PRINCIPAL_ID=""
    for i in {1..5}; do
        VM_PRINCIPAL_ID=$(az vm show --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query identity.principalId -o tsv 2>/dev/null)
        if [[ -n "$VM_PRINCIPAL_ID" && "$VM_PRINCIPAL_ID" != "null" ]]; then
            break
        fi
        log "VM Managed Identity の取得を再試行中... ($i/5)"
        sleep 15
    done
    
    if [[ -z "$VM_PRINCIPAL_ID" || "$VM_PRINCIPAL_ID" == "null" ]]; then
        log "エラー: VM Managed Identity が見つかりません"
        return 1
    fi
    
    log "VM Managed Identity ID: $VM_PRINCIPAL_ID"
    
    # Key Vault のアクセス権限（リトライ機能付き）
    log "Key Vault アクセス権限を設定中..."
    for i in {1..3}; do
        if az role assignment create \
            --assignee "$VM_PRINCIPAL_ID" \
            --role "Key Vault Secrets User" \
            --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.KeyVault/vaults/$KEYVAULT_NAME" 2>/dev/null; then
            log "Key Vault 権限の設定が完了しました"
            break
        fi
        log "Key Vault 権限設定を再試行中... ($i/3)"
        sleep 10
    done
    
    # Storage Account のアクセス権限（リトライ機能付き）
    log "Storage Account アクセス権限を設定中..."
    for i in {1..3}; do
        if az role assignment create \
            --assignee "$VM_PRINCIPAL_ID" \
            --role "Storage Blob Data Contributor" \
            --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Storage/storageAccounts/$STORAGE_ACCOUNT" 2>/dev/null; then
            log "Storage Account 権限の設定が完了しました"
            break
        fi
        log "Storage Account 権限設定を再試行中... ($i/3)"
        sleep 10
    done
    
    # 権限の反映を待つ
    log "権限の反映を待機中..."
    sleep 30
    
    log "VM の権限設定が完了しました"
}

# Log Analytics Workspace の作成
create_log_analytics() {
    log "Log Analytics Workspace を作成しています..."
    
    az monitor log-analytics workspace create \
        --resource-group "$RESOURCE_GROUP" \
        --workspace-name "$LOG_WORKSPACE" \
        --location "$LOCATION" \
        --sku PerGB2018
    
    log "Log Analytics Workspace '$LOG_WORKSPACE' を作成しました"
}

# VM のセキュリティ設定
configure_vm_security() {
    log "VM のセキュリティ設定を行っています..."
    
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    # VM への接続とセキュリティ設定
    cat > vm_setup.sh << 'EOF'
#!/bin/bash

# システムの更新
sudo apt update && sudo apt upgrade -y

# 必要なパッケージのインストール
sudo apt install -y \
    docker.io \
    docker-compose-v2 \
    nginx \
    certbot \
    python3-certbot-nginx \
    fail2ban \
    ufw \
    unattended-upgrades \
    logrotate

# Docker の設定
sudo systemctl start docker
sudo systemctl enable docker
sudo usermod -aG docker $USER

# ファイアウォールの設定
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow ssh
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw --force enable

# 自動セキュリティ更新の有効化
echo 'Unattended-Upgrade::Automatic-Reboot "false";' | sudo tee -a /etc/apt/apt.conf.d/50unattended-upgrades

# Fail2Ban の設定
sudo systemctl enable fail2ban
sudo systemctl start fail2ban

# Azure CLI のインストール
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Docker のセキュリティ設定
sudo mkdir -p /etc/docker
echo '{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  },
  "live-restore": true,
  "userland-proxy": false,
  "no-new-privileges": true
}' | sudo tee /etc/docker/daemon.json

sudo systemctl restart docker

echo "VM セキュリティ設定が完了しました"
EOF

    # スクリプトを VM に転送して実行
    scp -o StrictHostKeyChecking=no vm_setup.sh azureuser@$VM_IP:/tmp/
    ssh -o StrictHostKeyChecking=no azureuser@$VM_IP 'chmod +x /tmp/vm_setup.sh && /tmp/vm_setup.sh'
    
    log "VM のセキュリティ設定が完了しました"
}

# Dify のセキュア設定ファイルをデプロイ
deploy_dify_config() {
    log "Dify のセキュア設定をデプロイしています..."
    
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    # 設定ファイルの転送
    scp -o StrictHostKeyChecking=no \
        "$ROOT_DIR/config/docker-compose.azure-secure.yml" \
        "$ROOT_DIR/.env.secure" \
        "$ROOT_DIR/docs/security-checklist.md" \
        azureuser@$VM_IP:/home/azureuser/
    
    # デプロイメントスクリプトの作成
    cat > deploy_dify.sh << EOF
#!/bin/bash

# Azure CLI で認証
az login --identity

# 秘密情報の取得
export DB_PASSWORD=\$(az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "db-password" --query value -o tsv)
export REDIS_PASSWORD=\$(az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "redis-password" --query value -o tsv)
export SECRET_KEY=\$(az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "secret-key" --query value -o tsv)
export SANDBOX_API_KEY=\$(az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "sandbox-api-key" --query value -o tsv)
export WEAVIATE_API_KEY=\$(az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "weaviate-api-key" --query value -o tsv)

# Azure Storage の設定
export AZURE_BLOB_ACCOUNT_NAME="$STORAGE_ACCOUNT"
export AZURE_BLOB_ACCOUNT_KEY=\$(az storage account keys list --resource-group "$RESOURCE_GROUP" --account-name "$STORAGE_ACCOUNT" --query '[0].value' -o tsv)
export AZURE_BLOB_CONTAINER_NAME="dify-files"

# 必要なディレクトリの作成
mkdir -p volumes/{postgres,redis,weaviate,app,sandbox}/{data,logs}
mkdir -p logs/{nginx,dify}
mkdir -p ssl/postgres

# セキュアな権限設定
chmod 700 volumes/postgres/data
chmod 700 volumes/redis/data
chmod 700 ssl

# PostgreSQL SSL証明書の生成
openssl req -new -x509 -days 365 -nodes -text \
    -out ssl/postgres/server.crt \
    -keyout ssl/postgres/server.key \
    -subj "/CN=postgres"
chmod 600 ssl/postgres/server.key

# Redis 設定ファイルの作成
cat > redis/redis.conf << 'REDIS_EOF'
requirepass \${REDIS_PASSWORD}
appendonly yes
appendfsync everysec
save 900 1
save 300 10
save 60 10000
maxmemory-policy allkeys-lru
tcp-keepalive 300
timeout 0
tcp-backlog 511
REDIS_EOF

# Nginx 設定の作成
mkdir -p nginx
cat > nginx/nginx.conf << 'NGINX_EOF'
events {
    worker_connections 1024;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    # セキュリティヘッダー
    add_header X-Frame-Options DENY always;
    add_header X-Content-Type-Options nosniff always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;

    # ログ設定
    access_log /var/log/nginx/access.log;
    error_log /var/log/nginx/error.log;

    # レート制限
    limit_req_zone \$binary_remote_addr zone=api:10m rate=10r/m;
    limit_req_zone \$binary_remote_addr zone=general:10m rate=100r/m;

    server {
        listen 80;
        server_name _;
        return 301 https://\$server_name\$request_uri;
    }

    server {
        listen 443 ssl http2;
        server_name _;

        # SSL設定（Let's Encryptで後から更新）
        ssl_certificate /etc/ssl/certs/ssl-cert-snakeoil.pem;
        ssl_certificate_key /etc/ssl/private/ssl-cert-snakeoil.key;
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers ECDHE-RSA-AES256-GCM-SHA512:DHE-RSA-AES256-GCM-SHA512;
        ssl_prefer_server_ciphers off;

        client_max_body_size 50M;

        location /api/ {
            limit_req zone=api burst=20 nodelay;
            proxy_pass http://api:5001/;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
        }

        location / {
            limit_req zone=general burst=50 nodelay;
            proxy_pass http://web:3000/;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
        }

        location /health {
            access_log off;
            return 200 "healthy\n";
            add_header Content-Type text/plain;
        }
    }
}
NGINX_EOF

# Dify サービスの起動
docker compose -f docker-compose.azure-secure.yml up -d

echo "Dify のデプロイが完了しました！"
echo "アクセスURL: https://\$(curl -s ifconfig.me)"
EOF

    # デプロイメントスクリプトの転送と実行
    scp -o StrictHostKeyChecking=no deploy_dify.sh azureuser@$VM_IP:/home/azureuser/
    ssh -o StrictHostKeyChecking=no azureuser@$VM_IP 'chmod +x /home/azureuser/deploy_dify.sh'
    
    log "Dify のセキュア設定をデプロイしました"
}

# SSL証明書の設定
setup_ssl_certificate() {
    log "SSL証明書の設定を行っています..."
    
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    echo "ドメイン名の設定が必要です。"
    echo "1. DNSレコードで $VM_IP にドメインを設定してください"
    echo "2. 設定完了後、以下のコマンドでSSL証明書を取得してください："
    echo ""
    echo "ssh azureuser@$VM_IP"
    echo "sudo certbot --nginx -d your-domain.com"
    echo ""
    
    warn "SSL証明書の設定は手動で行ってください"
}

# セキュリティ監視の設定
setup_security_monitoring() {
    log "セキュリティ監視を設定しています..."
    
    # Security Center の有効化
    az security contact create \
        --email "security@your-domain.com" \
        --phone "+81-XX-XXXX-XXXX" \
        --alert-notifications on \
        --alerts-admins on
    
    # アラートルールの作成
    az monitor metrics alert create \
        --name "High CPU Usage" \
        --resource-group "$RESOURCE_GROUP" \
        --scopes "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Compute/virtualMachines/$VM_NAME" \
        --condition "avg Percentage CPU > 80" \
        --description "Alert when CPU usage exceeds 80%" \
        --evaluation-frequency PT1M \
        --window-size PT5M \
        --severity 2
    
    log "セキュリティ監視の設定が完了しました"
}

# バックアップの設定
setup_backup() {
    log "バックアップの設定を行っています..."
    
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    # バックアップスクリプトの作成
    cat > backup_script.sh << 'EOF'
#!/bin/bash

BACKUP_DATE=$(date +%Y%m%d_%H%M%S)
STORAGE_ACCOUNT="$1"
CONTAINER_NAME="dify-backups"

# Azure CLI で認証
az login --identity

# データベースバックアップ
docker exec -t $(docker ps --filter "name=db" --format "{{.Names}}") \
    pg_dump -U dify dify > /tmp/db_backup_$BACKUP_DATE.sql

# Redis バックアップ
docker exec -t $(docker ps --filter "name=redis" --format "{{.Names}}") \
    redis-cli --rdb /data/dump_$BACKUP_DATE.rdb

# アプリケーションファイルのバックアップ
tar -czf /tmp/app_backup_$BACKUP_DATE.tar.gz volumes/app/

# Azure Storage にアップロード
az storage blob upload \
    --account-name "$STORAGE_ACCOUNT" \
    --container-name "$CONTAINER_NAME" \
    --name "db_backup_$BACKUP_DATE.sql" \
    --file "/tmp/db_backup_$BACKUP_DATE.sql"

az storage blob upload \
    --account-name "$STORAGE_ACCOUNT" \
    --container-name "$CONTAINER_NAME" \
    --name "app_backup_$BACKUP_DATE.tar.gz" \
    --file "/tmp/app_backup_$BACKUP_DATE.tar.gz"

# ローカルファイルの削除
rm /tmp/db_backup_$BACKUP_DATE.sql
rm /tmp/app_backup_$BACKUP_DATE.tar.gz

echo "Backup completed: $BACKUP_DATE"
EOF

    # バックアップスクリプトの転送
    scp -o StrictHostKeyChecking=no backup_script.sh azureuser@$VM_IP:/home/azureuser/
    
    # Cron ジョブの設定（毎日午前2時）
    ssh -o StrictHostKeyChecking=no azureuser@$VM_IP \
        "chmod +x /home/azureuser/backup_script.sh && \
         (crontab -l 2>/dev/null; echo '0 2 * * * /home/azureuser/backup_script.sh $STORAGE_ACCOUNT') | crontab -"
    
    log "バックアップの設定が完了しました"
}

# デプロイメント情報の出力
output_deployment_info() {
    VM_IP=$(az vm show -d --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query publicIps -o tsv)
    
    echo ""
    echo "=========================================="
    echo "Dify セキュアデプロイメント完了"
    echo "=========================================="
    echo ""
    echo "リソース情報:"
    echo "  リソースグループ: $RESOURCE_GROUP"
    echo "  VM名: $VM_NAME"
    echo "  VM IP: $VM_IP"
    echo "  Storage Account: $STORAGE_ACCOUNT"
    echo "  Key Vault: $KEYVAULT_NAME"
    
    # デプロイメントの検証
    verify_deployment
}

# デプロイメントの検証
verify_deployment() {
    log "デプロイメントを検証しています..."
    
    # Key Vault の存在確認
    if ! az keyvault show --name "$KEYVAULT_NAME" --resource-group "$RESOURCE_GROUP" >/dev/null 2>&1; then
        error "Key Vault が見つかりません: $KEYVAULT_NAME"
    fi
    
    # VM の存在確認
    if ! az vm show --name "$VM_NAME" --resource-group "$RESOURCE_GROUP" >/dev/null 2>&1; then
        error "VM が見つかりません: $VM_NAME"
    fi
    
    # VM Managed Identity の確認
    VM_IDENTITY=$(az vm show --name "$VM_NAME" --resource-group "$RESOURCE_GROUP" --query identity.principalId -o tsv 2>/dev/null)
    if [[ -z "$VM_IDENTITY" || "$VM_IDENTITY" == "null" ]]; then
        error "VM Managed Identity が設定されていません"
    fi
    
    # Key Vault 権限の確認
    if ! az role assignment list --assignee "$VM_IDENTITY" --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.KeyVault/vaults/$KEYVAULT_NAME" --query "[?roleDefinitionName=='Key Vault Secrets User']" -o tsv >/dev/null 2>&1; then
        warn "Key Vault アクセス権限が正しく設定されていない可能性があります"
    fi
    
    log "✅ デプロイメントの検証が完了しました"
    echo ""
    echo "次のステップ:"
    echo "1. DNSレコードで $VM_IP にドメインを設定"
    echo "2. SSH接続: ssh azureuser@$VM_IP"
    echo "3. Difyデプロイ実行: ./deploy_dify.sh"
    echo "4. SSL証明書取得: sudo certbot --nginx -d your-domain.com"
    echo ""
    echo "セキュリティ資料:"
    echo "  - security-checklist.md: セキュリティチェックリスト"
    echo "  - .env.secure: セキュア環境設定"
    echo "  - docker-compose.azure-secure.yml: セキュアDocker設定"
    echo ""
    echo "=========================================="
}

# メイン実行フロー
main() {
    log "Dify Azure セキュアデプロイメントを開始します..."
    
    check_prerequisites
    create_resource_group
    setup_network_security
    create_storage_account
    create_key_vault
    create_vm
    configure_vm_permissions
    create_log_analytics
    configure_vm_security

    # Ensure secure environment configuration is present; create from template if missing
    if [ ! -f "$ROOT_DIR/.env.secure" ]; then
        log ".env.secure が見つからないためテンプレートから作成します..."
        cp "$ROOT_DIR/.env.secure.template" "$ROOT_DIR/.env.secure"
        warn ".env.secure を作成しました。必要に応じて編集してください。"
    fi

    deploy_dify_config
    setup_ssl_certificate
    setup_security_monitoring
    setup_backup
    output_deployment_info
    
    log "Dify Azure セキュアデプロイメントが完了しました！"
}

# スクリプト実行
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi