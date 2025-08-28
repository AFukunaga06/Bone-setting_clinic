#!/bin/bash

# Enhanced Let's Encrypt Setup Script for Dify HTTPS

set -e

CERT_DIR="/root/certs"
DOMAIN_NAME=""
LETSENCRYPT_EMAIL=""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

show_requirements() {
    echo ""
    echo "=== Let's Encrypt証明書取得に必要な情報 ==="
    echo ""
    echo "1. 📧 メールアドレス (必須)"
    echo "   - 証明書の期限通知や重要な連絡用"
    echo "   - 例: admin@yourdomain.com"
    echo ""
    echo "2. 🌐 ドメイン名 (必須)"
    echo "   - 公開されているドメイン名"
    echo "   - 例: yourdomain.com, www.yourdomain.com"
    echo ""
    echo "3. 🔗 DNS設定 (必須)"
    echo "   - ドメインのAレコードがこのサーバーのIPを指していること"
    echo "   - 例: yourdomain.com → $(curl -s ifconfig.me)"
    echo ""
    echo "4. 🔓 ポート80アクセス (必須)"
    echo "   - Let's Encryptの認証のためポート80が開いていること"
    echo "   - ファイアウォールでブロックされていないこと"
    echo ""
}

check_prerequisites() {
    print_info "前提条件をチェックしています..."
    
    # Check if domain is provided
    if [ -z "$DOMAIN_NAME" ]; then
        print_error "ドメイン名が指定されていません"
        return 1
    fi
    
    # Check if email is provided
    if [ -z "$LETSENCRYPT_EMAIL" ]; then
        print_error "メールアドレスが指定されていません"
        return 1
    fi
    
    # Check if domain resolves to this server
    print_info "DNS解決をチェックしています..."
    SERVER_IP=$(curl -s ifconfig.me || echo "unknown")
    DOMAIN_IP=$(dig +short "$DOMAIN_NAME" | tail -n1)
    
    if [ "$DOMAIN_IP" != "$SERVER_IP" ]; then
        print_warning "ドメイン '$DOMAIN_NAME' の解決IP ($DOMAIN_IP) がサーバーIP ($SERVER_IP) と異なります"
        print_warning "続行しますが、認証が失敗する可能性があります"
        read -p "続行しますか？ (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    else
        print_info "DNS設定OK: $DOMAIN_NAME → $SERVER_IP"
    fi
    
    # Check if port 80 is accessible
    print_info "ポート80のアクセシビリティをチェックしています..."
    if command -v netstat >/dev/null 2>&1; then
        if netstat -tlnp | grep -q ":80 "; then
            print_info "ポート80が使用中です（問題ありません）"
        fi
    fi
}

install_certbot() {
    print_info "Certbotをインストールしています..."
    
    # Update package list
    apt-get update -qq
    
    # Install certbot
    if ! command -v certbot >/dev/null 2>&1; then
        apt-get install -y certbot python3-certbot-nginx
        print_info "Certbotのインストールが完了しました"
    else
        print_info "Certbotは既にインストールされています"
    fi
}

setup_letsencrypt() {
    print_info "Let's Encrypt証明書を取得しています..."
    print_info "ドメイン: $DOMAIN_NAME"
    print_info "メール: $LETSENCRYPT_EMAIL"
    
    # Stop any existing nginx containers to free port 80
    print_info "ポート80を開放しています..."
    docker-compose -f /root/docker-compose-dify-https.yml stop nginx 2>/dev/null || true
    
    # Wait a bit for port to be released
    sleep 3
    
    # Get certificate using standalone method
    print_info "証明書を取得しています（時間がかかる場合があります）..."
    
    if certbot certonly \
        --standalone \
        --email "$LETSENCRYPT_EMAIL" \
        --agree-tos \
        --non-interactive \
        --domains "$DOMAIN_NAME" \
        --rsa-key-size 4096 \
        --must-staple; then
        
        print_info "Let's Encrypt証明書の取得に成功しました！"
        
        # Create cert directory if it doesn't exist
        mkdir -p "$CERT_DIR"
        
        # Copy certificates to our directory
        cp "/etc/letsencrypt/live/$DOMAIN_NAME/fullchain.pem" "$CERT_DIR/server.crt"
        cp "/etc/letsencrypt/live/$DOMAIN_NAME/privkey.pem" "$CERT_DIR/server.key"
        
        # Set proper permissions
        chmod 600 "$CERT_DIR/server.key"
        chmod 644 "$CERT_DIR/server.crt"
        
        print_info "証明書をコピーしました:"
        print_info "  Certificate: $CERT_DIR/server.crt"
        print_info "  Private Key: $CERT_DIR/server.key"
        
    else
        print_error "Let's Encrypt証明書の取得に失敗しました"
        print_error "以下を確認してください:"
        print_error "1. ドメインのDNS設定が正しいか"
        print_error "2. ポート80がインターネットからアクセス可能か"
        print_error "3. ファイアウォールの設定"
        return 1
    fi
}

setup_auto_renewal() {
    print_info "自動更新を設定しています..."
    
    # Create renewal script
    cat > /root/renew-certs.sh << 'EOF'
#!/bin/bash

# Stop nginx container
docker-compose -f /root/docker-compose-dify-https.yml stop nginx

# Renew certificates
certbot renew --quiet

# Copy renewed certificates
if [ -f "/etc/letsencrypt/live/DOMAIN_NAME/fullchain.pem" ]; then
    cp "/etc/letsencrypt/live/DOMAIN_NAME/fullchain.pem" "/root/certs/server.crt"
    cp "/etc/letsencrypt/live/DOMAIN_NAME/privkey.pem" "/root/certs/server.key"
    chmod 600 "/root/certs/server.key"
    chmod 644 "/root/certs/server.crt"
fi

# Start nginx container
docker-compose -f /root/docker-compose-dify-https.yml start nginx
EOF
    
    # Replace DOMAIN_NAME placeholder
    sed -i "s/DOMAIN_NAME/$DOMAIN_NAME/g" /root/renew-certs.sh
    chmod +x /root/renew-certs.sh
    
    # Add to crontab (renew twice daily)
    (crontab -l 2>/dev/null || true; echo "0 */12 * * * /root/renew-certs.sh >> /var/log/letsencrypt-renew.log 2>&1") | crontab -
    
    print_info "自動更新スクリプトを作成しました: /root/renew-certs.sh"
    print_info "Crontabに自動更新ジョブを追加しました（12時間ごと）"
}

update_nginx_config() {
    print_info "Nginx設定をLet's Encrypt用に更新しています..."
    
    # Update nginx config to use the domain name
    sed -i "s/server_name _;/server_name $DOMAIN_NAME;/g" /root/nginx/dify.conf
    
    print_info "Nginx設定を更新しました"
}

# Main script
main() {
    echo "🔒 Let's Encrypt証明書セットアップスクリプト"
    echo "============================================"
    
    # Parse command line arguments
    if [ "$#" -lt 2 ]; then
        show_requirements
        echo "使用方法: $0 <ドメイン名> <メールアドレス>"
        echo "例: $0 yourdomain.com admin@yourdomain.com"
        exit 1
    fi
    
    DOMAIN_NAME="$1"
    LETSENCRYPT_EMAIL="$2"
    
    # Check prerequisites
    if ! check_prerequisites; then
        exit 1
    fi
    
    # Install certbot
    install_certbot
    
    # Setup Let's Encrypt
    if setup_letsencrypt; then
        # Setup auto renewal
        setup_auto_renewal
        
        # Update nginx config
        update_nginx_config
        
        print_info ""
        print_info "🎉 Let's Encrypt証明書のセットアップが完了しました！"
        print_info ""
        print_info "次の手順:"
        print_info "1. Difyを起動: ./start-dify-https.sh"
        print_info "2. アクセス: https://$DOMAIN_NAME"
        print_info "3. 証明書は自動的に更新されます"
        print_info ""
        print_info "証明書の有効期限: 90日"
        print_info "自動更新: 有効（12時間ごとにチェック）"
        print_info ""
        
    else
        print_error "セットアップに失敗しました"
        exit 1
    fi
}

# Run main function
main "$@"