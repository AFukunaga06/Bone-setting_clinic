#!/bin/bash

# AI Workspace 2025 - Production Migration Script
# XserverVPS + ai-workspace-2025.xvps.jp 本番環境移行

set -e

DOMAIN_NAME="ai-workspace-2025.xvps.jp"
LETSENCRYPT_EMAIL="admin@ai-workspace-2025.xvps.jp"
CURRENT_IP=$(curl -s ifconfig.me)

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_header() {
    echo -e "${BLUE}"
    echo "=================================================="
    echo "🌟 AI Workspace 2025 - Production Migration"
    echo "    From: Development (self-signed)"
    echo "    To:   Production (Let's Encrypt)"
    echo "=================================================="
    echo -e "${NC}"
}

print_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

print_info() {
    echo -e "${YELLOW}ℹ️  $1${NC}"
}

check_dns_resolution() {
    print_step "DNS解決確認中..."
    
    print_info "現在のサーバーIP: $CURRENT_IP"
    print_info "対象ドメイン: $DOMAIN_NAME"
    
    # Check domain resolution
    RESOLVED_IP=$(dig +short "$DOMAIN_NAME" | tail -n1 2>/dev/null || echo "unresolved")
    
    if [ "$RESOLVED_IP" = "$CURRENT_IP" ]; then
        print_success "DNS設定正常: $DOMAIN_NAME → $CURRENT_IP"
        return 0
    else
        print_error "DNS設定エラー: $DOMAIN_NAME → $RESOLVED_IP (Expected: $CURRENT_IP)"
        echo ""
        print_warning "Xserverパネルで以下の設定を確認してください："
        echo "  1. サーバー管理ツール → ドメイン設定"
        echo "  2. DNS設定 → DNSレコード設定"
        echo "  3. Aレコード: $DOMAIN_NAME → $CURRENT_IP"
        echo ""
        read -p "DNS設定を修正しましたか？ (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            print_info "DNS伝播を待機中（最大5分）..."
            for i in {1..30}; do
                sleep 10
                NEW_RESOLVED=$(dig +short "$DOMAIN_NAME" | tail -n1 2>/dev/null || echo "unresolved")
                if [ "$NEW_RESOLVED" = "$CURRENT_IP" ]; then
                    print_success "DNS設定確認完了！"
                    return 0
                fi
                echo -n "."
            done
            echo ""
            print_warning "DNS伝播が完了していない可能性があります"
            print_info "続行しますが、SSL証明書取得が失敗する場合があります"
        fi
        return 1
    fi
}

backup_current_config() {
    print_step "現在の設定をバックアップ中..."
    
    BACKUP_DIR="/root/backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    
    # Backup important files
    cp -r /root/certs "$BACKUP_DIR/" 2>/dev/null || true
    cp /root/nginx/dify.conf "$BACKUP_DIR/" 2>/dev/null || true
    cp /root/.env.ai-workspace "$BACKUP_DIR/" 2>/dev/null || true
    cp /root/docker-compose-dify-https.yml "$BACKUP_DIR/" 2>/dev/null || true
    
    print_success "バックアップ完了: $BACKUP_DIR"
}

update_production_config() {
    print_step "本番環境設定を更新中..."
    
    # Update environment variables for production
    cat > /root/.env.ai-workspace.prod << EOF
# AI Workspace 2025 - Production Configuration

# ドメイン設定（本番）
DOMAIN_NAME=${DOMAIN_NAME}
LETSENCRYPT_EMAIL=${LETSENCRYPT_EMAIL}

# アプリケーションURL（本番）
APP_WEB_URL=https://${DOMAIN_NAME}
CONSOLE_WEB_URL=https://${DOMAIN_NAME}
API_URL=https://${DOMAIN_NAME}
CONSOLE_API_URL=https://${DOMAIN_NAME}

# データベース設定
DB_USERNAME=postgres
DB_PASSWORD=AIWorkspace2025Prod!
DB_HOST=db
DB_PORT=5432
DB_DATABASE=dify

# Redis設定
REDIS_HOST=redis
REDIS_PORT=6379
REDIS_PASSWORD=AIWorkspace2025Prod!
REDIS_DB=0

# Celery設定
CELERY_BROKER_URL=redis://:AIWorkspace2025Prod!@redis:6379/1
BROKER_USE_SSL=false

# ストレージ設定
STORAGE_TYPE=local
STORAGE_LOCAL_PATH=storage

# ベクトルDB設定
VECTOR_STORE=weaviate
WEAVIATE_ENDPOINT=http://weaviate:8080

# セキュリティ設定（本番）
SECRET_KEY=ai-workspace-2025-production-$(openssl rand -hex 32)

# OpenAI API設定
OPENAI_API_KEY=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

# ログレベル（本番）
LOG_LEVEL=WARNING

# 本番最適化設定
MAX_WORKERS=4
WORKER_CONNECTIONS=2048
WORKER_TIMEOUT=300
EOF
    
    # Replace current config
    mv /root/.env.ai-workspace.prod /root/.env.ai-workspace
    
    print_success "本番環境設定完了"
}

obtain_ssl_certificate() {
    print_step "Let's Encrypt SSL証明書を取得中..."
    
    # Stop nginx to free port 80
    print_info "Nginxコンテナを停止（ポート80解放）"
    docker-compose -f /root/docker-compose-dify-https.yml stop nginx 2>/dev/null || true
    
    # Get Let's Encrypt certificate
    if ./setup-letsencrypt-enhanced.sh "$DOMAIN_NAME" "$LETSENCRYPT_EMAIL"; then
        print_success "SSL証明書取得完了"
        
        # Verify certificate
        if [ -f "/root/certs/server.crt" ] && [ -f "/root/certs/server.key" ]; then
            cert_info=$(openssl x509 -in /root/certs/server.crt -noout -subject -dates 2>/dev/null || echo "Certificate info unavailable")
            print_info "証明書情報: $cert_info"
            return 0
        else
            print_error "SSL証明書ファイルが見つかりません"
            return 1
        fi
    else
        print_error "SSL証明書取得に失敗しました"
        return 1
    fi
}

restart_production_services() {
    print_step "本番サービスを再起動中..."
    
    # Start all services
    if ./start-dify-https.sh; then
        print_success "全サービス再起動完了"
        
        # Wait for services to be ready
        print_info "サービス起動待機中..."
        sleep 15
        
        # Test production access
        if curl -s -o /dev/null -w "%{http_code}" "https://${DOMAIN_NAME}/health" | grep -q "200"; then
            print_success "本番環境アクセス確認完了"
            return 0
        else
            print_warning "アクセステストで問題が発生しました"
            return 1
        fi
    else
        print_error "サービス起動に失敗しました"
        return 1
    fi
}

setup_monitoring() {
    print_step "本番監視設定を追加中..."
    
    # Create production monitoring script
    cat > /root/production-monitor.sh << 'EOF'
#!/bin/bash

# AI Workspace 2025 - Production Monitoring

DOMAIN="ai-workspace-2025.xvps.jp"
LOG_FILE="/var/log/ai-workspace-monitor.log"

# Check service health
check_health() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    
    # Check HTTPS
    if curl -s -f "https://${DOMAIN}/health" >/dev/null; then
        echo "$timestamp [OK] HTTPS service healthy" >> "$LOG_FILE"
        return 0
    else
        echo "$timestamp [ERROR] HTTPS service down" >> "$LOG_FILE"
        # Restart services
        cd /root && ./start-dify-https.sh
        return 1
    fi
}

# Check SSL certificate expiry
check_ssl_expiry() {
    local expiry_date=$(openssl x509 -in /root/certs/server.crt -noout -enddate 2>/dev/null | cut -d= -f2)
    local expiry_epoch=$(date -d "$expiry_date" +%s 2>/dev/null || echo "0")
    local current_epoch=$(date +%s)
    local days_left=$(( (expiry_epoch - current_epoch) / 86400 ))
    
    if [ "$days_left" -lt 30 ]; then
        echo "$(date '+%Y-%m-%d %H:%M:%S') [WARNING] SSL certificate expires in $days_left days" >> "$LOG_FILE"
    fi
}

# Run checks
check_health
check_ssl_expiry
EOF
    
    chmod +x /root/production-monitor.sh
    
    # Add to crontab (check every 5 minutes)
    (crontab -l 2>/dev/null || true; echo "*/5 * * * * /root/production-monitor.sh") | crontab -
    
    print_success "本番監視設定完了（5分間隔）"
}

main() {
    print_header
    
    print_info "本番環境への移行を開始します"
    print_info "ドメイン: $DOMAIN_NAME"
    print_info "サーバーIP: $CURRENT_IP"
    echo ""
    
    read -p "続行しますか？ (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "移行をキャンセルしました"
        exit 0
    fi
    
    # Step 1: Check DNS
    if ! check_dns_resolution; then
        print_error "DNS設定が正しくありません。Xserverパネルで設定を確認してください。"
        exit 1
    fi
    
    # Step 2: Backup
    backup_current_config
    
    # Step 3: Update config
    update_production_config
    
    # Step 4: Get SSL certificate
    if ! obtain_ssl_certificate; then
        print_error "SSL証明書取得に失敗しました"
        exit 1
    fi
    
    # Step 5: Restart services
    if ! restart_production_services; then
        print_error "サービス再起動で問題が発生しました"
        exit 1
    fi
    
    # Step 6: Setup monitoring
    setup_monitoring
    
    # Success summary
    echo ""
    print_success "🎉 本番環境への移行が完了しました！"
    echo ""
    print_info "アクセス情報："
    print_info "  🌐 Web Interface: https://${DOMAIN_NAME}"
    print_info "  🔌 API Endpoint: https://${DOMAIN_NAME}/v1/"
    print_info "  💻 Console: https://${DOMAIN_NAME}/console/"
    print_info "  ❤️  Health Check: https://${DOMAIN_NAME}/health"
    echo ""
    print_info "SSL証明書："
    print_info "  📜 発行元: Let's Encrypt"
    print_info "  🔄 自動更新: 有効（12時間間隔）"
    print_info "  📊 監視: 有効（5分間隔）"
    echo ""
    print_info "管理コマンド："
    print_info "  テスト実行: ./access-test.sh"
    print_info "  ログ確認: tail -f /var/log/ai-workspace-monitor.log"
    print_info "  サービス再起動: ./start-dify-https.sh"
    echo ""
}

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    print_error "このスクリプトはroot権限で実行してください"
    print_info "実行方法: sudo $0"
    exit 1
fi

main "$@"