# Dify on Azure セキュリティ強化デプロイメントガイド

## 概要

このガイドでは、Azure 上で Dify を安全にデプロイするためのセキュリティベストプラクティスを説明します。

## 前提条件

- Azure サブスクリプション
- Azure CLI のインストール
- Docker と Docker Compose の知識
- SSL/TLS 証明書

## 1. Azure リソースの準備

### Resource Group の作成

```bash
az group create \
  --name dify-production-rg \
  --location japaneast
```

### Virtual Network の作成

```bash
# VNet の作成
az network vnet create \
  --resource-group dify-production-rg \
  --name dify-vnet \
  --address-prefix 10.0.0.0/16 \
  --subnet-name dify-subnet \
  --subnet-prefix 10.0.1.0/24

# NSG の作成
az network nsg create \
  --resource-group dify-production-rg \
  --name dify-nsg

# HTTPS トラフィックのみ許可
az network nsg rule create \
  --resource-group dify-production-rg \
  --nsg-name dify-nsg \
  --name allow-https \
  --protocol tcp \
  --direction inbound \
  --source-address-prefix '*' \
  --source-port-range '*' \
  --destination-address-prefix '*' \
  --destination-port-range 443 \
  --access allow \
  --priority 1000

# SSH アクセス（管理用）
az network nsg rule create \
  --resource-group dify-production-rg \
  --nsg-name dify-nsg \
  --name allow-ssh \
  --protocol tcp \
  --direction inbound \
  --source-address-prefix 'YOUR_IP_RANGE' \
  --source-port-range '*' \
  --destination-address-prefix '*' \
  --destination-port-range 22 \
  --access allow \
  --priority 1001
```

### Storage Account の作成

```bash
# Storage Account の作成
az storage account create \
  --name difysecurestorage \
  --resource-group dify-production-rg \
  --location japaneast \
  --sku Standard_LRS \
  --https-only true \
  --min-tls-version TLS1_2

# Container の作成
az storage container create \
  --name dify-files \
  --account-name difysecurestorage \
  --public-access off
```

### Key Vault の作成

```bash
# Key Vault の作成
az keyvault create \
  --name dify-keyvault \
  --resource-group dify-production-rg \
  --location japaneast \
  --enable-rbac-authorization

# 秘密情報の格納
az keyvault secret set \
  --vault-name dify-keyvault \
  --name "db-password" \
  --value "your-secure-db-password"

az keyvault secret set \
  --vault-name dify-keyvault \
  --name "redis-password" \
  --value "your-secure-redis-password"

az keyvault secret set \
  --vault-name dify-keyvault \
  --name "secret-key" \
  --value "your-very-strong-secret-key"
```

## 2. VM の作成とセキュリティ設定

### セキュアな VM の作成

```bash
# VM の作成
az vm create \
  --resource-group dify-production-rg \
  --name dify-vm \
  --image Ubuntu2204 \
  --size Standard_D4s_v3 \
  --vnet-name dify-vnet \
  --subnet dify-subnet \
  --nsg dify-nsg \
  --storage-sku Premium_LRS \
  --os-disk-size-gb 128 \
  --authentication-type ssh \
  --ssh-key-values ~/.ssh/id_rsa.pub

# Managed Identity の有効化
az vm identity assign \
  --resource-group dify-production-rg \
  --name dify-vm

# Key Vault アクセス権限の付与
VM_PRINCIPAL_ID=$(az vm show --resource-group dify-production-rg --name dify-vm --query identity.principalId -o tsv)

az role assignment create \
  --assignee $VM_PRINCIPAL_ID \
  --role "Key Vault Secrets User" \
  --scope "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/dify-production-rg/providers/Microsoft.KeyVault/vaults/dify-keyvault"
```

## 3. VM のセキュリティ強化

### SSH 接続して以下を実行：

```bash
# システムの更新
sudo apt update && sudo apt upgrade -y

# 必要なパッケージのインストール
sudo apt install -y docker.io docker-compose-v2 nginx certbot python3-certbot-nginx fail2ban ufw

# Docker サービスの開始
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

# Fail2Ban の設定
sudo systemctl enable fail2ban
sudo systemctl start fail2ban
```

### Azure CLI のインストールと認証

```bash
# Azure CLI のインストール
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Managed Identity で認証
az login --identity
```

## 4. SSL 証明書の設定

### Let's Encrypt の使用

```bash
# Certbot で証明書取得
sudo certbot --nginx -d your-domain.com

# 自動更新の設定
sudo crontab -e
# 以下を追加
0 12 * * * /usr/bin/certbot renew --quiet
```

## 5. Dify のセキュアデプロイ

### 環境変数の設定

```bash
# Key Vault から秘密情報を取得するスクリプト
cat > /home/azureuser/get-secrets.sh << 'EOF'
#!/bin/bash
export DB_PASSWORD=$(az keyvault secret show --vault-name dify-keyvault --name db-password --query value -o tsv)
export REDIS_PASSWORD=$(az keyvault secret show --vault-name dify-keyvault --name redis-password --query value -o tsv)
export SECRET_KEY=$(az keyvault secret show --vault-name dify-keyvault --name secret-key --query value -o tsv)
export AZURE_BLOB_ACCOUNT_KEY=$(az storage account keys list --resource-group dify-production-rg --account-name difysecurestorage --query '[0].value' -o tsv)
EOF

chmod +x /home/azureuser/get-secrets.sh
```

### セキュアな docker-compose.yml の作成

```yaml
# /home/azureuser/docker-compose.secure.yml
version: '3.8'

services:
  api:
    image: langgenius/dify-api:1.7.0
    restart: unless-stopped
    environment:
      MODE: api
      SECRET_KEY: ${SECRET_KEY}
      DB_PASSWORD: ${DB_PASSWORD}
      REDIS_PASSWORD: ${REDIS_PASSWORD}
      STORAGE_TYPE: azure_blob
      AZURE_BLOB_ACCOUNT_NAME: difysecurestorage
      AZURE_BLOB_ACCOUNT_KEY: ${AZURE_BLOB_ACCOUNT_KEY}
      AZURE_BLOB_CONTAINER_NAME: dify-files
      WEB_API_CORS_ALLOW_ORIGINS: https://your-domain.com
      CONSOLE_CORS_ALLOW_ORIGINS: https://your-domain.com
      LOG_LEVEL: WARNING
      ENABLE_REQUEST_LOGGING: true
    depends_on:
      - db
      - redis
    volumes:
      - ./volumes/app/storage:/app/api/storage
    networks:
      - dify_network

  db:
    image: postgres:15-alpine
    restart: unless-stopped
    environment:
      POSTGRES_USER: dify
      POSTGRES_PASSWORD: ${DB_PASSWORD}
      POSTGRES_DB: dify
    volumes:
      - ./volumes/db/data:/var/lib/postgresql/data
    networks:
      - dify_network

  redis:
    image: redis:7-alpine
    restart: unless-stopped
    command: redis-server --requirepass ${REDIS_PASSWORD} --appendonly yes
    volumes:
      - ./volumes/redis/data:/data
    networks:
      - dify_network

  nginx:
    image: nginx:alpine
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./nginx.conf:/etc/nginx/nginx.conf
      - /etc/letsencrypt:/etc/letsencrypt
    depends_on:
      - api
    networks:
      - dify_network

networks:
  dify_network:
    driver: bridge
    internal: false

volumes:
  db_data:
  redis_data:
  app_storage:
```

### セキュアな Nginx 設定

```nginx
# /home/azureuser/nginx.conf
events {
    worker_connections 1024;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    # セキュリティヘッダー
    add_header X-Frame-Options DENY;
    add_header X-Content-Type-Options nosniff;
    add_header X-XSS-Protection "1; mode=block";
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline';";

    # ログ設定
    access_log /var/log/nginx/access.log;
    error_log /var/log/nginx/error.log;

    # レート制限
    limit_req_zone $binary_remote_addr zone=api:10m rate=10r/m;
    limit_req_zone $binary_remote_addr zone=general:10m rate=100r/m;

    server {
        listen 80;
        server_name your-domain.com;
        return 301 https://$server_name$request_uri;
    }

    server {
        listen 443 ssl http2;
        server_name your-domain.com;

        ssl_certificate /etc/letsencrypt/live/your-domain.com/fullchain.pem;
        ssl_certificate_key /etc/letsencrypt/live/your-domain.com/privkey.pem;
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers ECDHE-RSA-AES256-GCM-SHA512:DHE-RSA-AES256-GCM-SHA512;
        ssl_prefer_server_ciphers off;

        client_max_body_size 50M;

        location /api/ {
            limit_req zone=api burst=20 nodelay;
            proxy_pass http://api:5001/;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
        }

        location / {
            limit_req zone=general burst=50 nodelay;
            proxy_pass http://web:3000/;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
        }
    }
}
```

## 6. デプロイメントスクリプト

```bash
# /home/azureuser/deploy.sh
#!/bin/bash

set -e

echo "Loading secrets from Azure Key Vault..."
source ./get-secrets.sh

echo "Creating necessary directories..."
mkdir -p volumes/{db,redis,app}/data

echo "Setting secure permissions..."
chmod 700 volumes/db/data
chmod 700 volumes/redis/data

echo "Starting Dify services..."
docker compose -f docker-compose.secure.yml up -d

echo "Waiting for services to start..."
sleep 30

echo "Checking service health..."
docker compose -f docker-compose.secure.yml ps

echo "Deployment completed successfully!"
echo "Access your Dify instance at: https://your-domain.com"
```

## 7. モニタリングとログ

### Azure Monitor との連携

```bash
# Log Analytics Workspace の作成
az monitor log-analytics workspace create \
  --resource-group dify-production-rg \
  --workspace-name dify-logs

# Container Insights の有効化
az vm extension set \
  --resource-group dify-production-rg \
  --vm-name dify-vm \
  --name OmsAgentForLinux \
  --publisher Microsoft.EnterpriseCloud.Monitoring
```

### セキュリティ監視

```bash
# Security Center の有効化
az security contact create \
  --email your-email@domain.com \
  --phone "your-phone-number" \
  --alert-notifications on \
  --alerts-admins on
```

## 8. バックアップ戦略

### 自動バックアップスクリプト

```bash
# /home/azureuser/backup.sh
#!/bin/bash

BACKUP_DATE=$(date +%Y%m%d_%H%M%S)
STORAGE_ACCOUNT="difysecurestorage"
CONTAINER_NAME="backups"

# データベースバックアップ
docker exec dify_db_1 pg_dump -U dify dify > db_backup_$BACKUP_DATE.sql

# Redis バックアップ
docker exec dify_redis_1 redis-cli --rdb /data/dump_$BACKUP_DATE.rdb

# ファイルをAzure Storageにアップロード
az storage blob upload \
  --account-name $STORAGE_ACCOUNT \
  --container-name $CONTAINER_NAME \
  --name "db_backup_$BACKUP_DATE.sql" \
  --file "db_backup_$BACKUP_DATE.sql"

# ローカルファイルの削除
rm db_backup_$BACKUP_DATE.sql

echo "Backup completed: $BACKUP_DATE"
```

## 9. セキュリティチェックリスト

- [ ] SSL/TLS 証明書の設定
- [ ] ファイアウォールの適切な設定
- [ ] Key Vault での秘密情報管理
- [ ] Managed Identity の使用
- [ ] ログ監視の設定
- [ ] 定期的なバックアップ
- [ ] セキュリティ更新の自動化
- [ ] アクセスログの監視
- [ ] DDoS 保護の有効化
- [ ] WAF の設定（Application Gateway 使用時）

## 10. トラブルシューティング

### ログの確認

```bash
# Docker ログの確認
docker compose -f docker-compose.secure.yml logs api

# Nginx ログの確認
sudo tail -f /var/log/nginx/error.log

# システムログの確認
sudo journalctl -u docker
```

### セキュリティテスト

```bash
# SSL 設定のテスト
openssl s_client -connect your-domain.com:443

# ポートスキャン
nmap -sS your-domain.com
```

## まとめ

このガイドに従うことで、Azure 上で Dify を安全にデプロイできます。定期的なセキュリティ監査と更新を忘れずに実施してください。