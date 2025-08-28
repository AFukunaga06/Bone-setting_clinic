#!/bin/bash

# Xserver VPS + Xserverドメイン完全セットアップスクリプト

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

print_header() {
    echo -e "${BLUE}"
    echo "=================================================="
    echo "🚀 Xserver VPS + Dify HTTPS完全セットアップ"
    echo "=================================================="
    echo -e "${NC}"
}

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

show_xserver_setup_guide() {
    echo ""
    echo "=== Xserver側での事前設定 ==="
    echo ""
    echo "🌐 1. ドメイン設定（Xserverパネル）"
    echo "   - サーバー管理ツール → ドメイン設定"
    echo "   - 使用ドメイン例："
    echo "     • 無料サブドメイン: username.xsrv.jp"
    echo "     • 独自ドメイン: yourdomain.com"
    echo ""
    echo "📧 2. メールアドレス設定（Xserverパネル）"
    echo "   - メール管理 → メールアカウント設定"  
    echo "   - admin@yourdomain.com を作成推奨"
    echo ""
    echo "🔐 3. セキュリティ設定（Xserver VPS）"
    echo "   - SSH接続情報を確認"
    echo "   - IPアドレスを確認"
    echo ""
    echo "現在のサーバー情報:"
    echo "  IPアドレス: $(curl -s ifconfig.me)"
    echo "  OS: $(lsb_release -d 2>/dev/null | cut -f2 || echo 'Linux')"
    echo ""
}

check_xserver_environment() {
    print_step "Xserver VPS環境をチェックしています..."
    
    # Check if we're likely on Xserver VPS
    if [ -f "/etc/xserver-info" ] || [[ $(hostname) =~ ^sv[0-9]+ ]]; then
        print_info "Xserver VPS環境を検出しました"
    else
        print_warning "Xserver VPS環境ではない可能性があります"
    fi
    
    # Check network connectivity
    if curl -s --connect-timeout 5 google.com > /dev/null; then
        print_info "インターネット接続: OK"
    else
        print_error "インターネット接続に問題があります"
        return 1
    fi
    
    # Check available ports
    if command -v netstat >/dev/null 2>&1; then
        if netstat -tlnp | grep -E ":(80|443) " >/dev/null; then
            print_warning "ポート80または443が使用中です"
            netstat -tlnp | grep -E ":(80|443) "
        else
            print_info "必要なポート (80, 443) が利用可能です"
        fi
    fi
}

setup_firewall() {
    print_step "ファイアウォール設定..."
    
    # Install ufw if not present
    if ! command -v ufw >/dev/null 2>&1; then
        print_info "ufwをインストールしています..."
        apt-get update -qq
        apt-get install -y ufw
    fi
    
    # Configure ufw
    print_info "ファイアウォールルールを設定しています..."
    
    # Reset to defaults
    ufw --force reset
    
    # Default policies
    ufw default deny incoming
    ufw default allow outgoing
    
    # Allow SSH (be careful with this!)
    SSH_PORT=${SSH_PORT:-22}
    ufw allow $SSH_PORT/tcp comment 'SSH'
    
    # Allow HTTP and HTTPS
    ufw allow 80/tcp comment 'HTTP'
    ufw allow 443/tcp comment 'HTTPS'
    
    # Enable firewall
    ufw --force enable
    
    print_info "ファイアウォール設定完了"
    ufw status numbered
}

install_dependencies() {
    print_step "必要なソフトウェアをインストール..."
    
    # Update package list
    print_info "パッケージリストを更新しています..."
    apt-get update -qq
    
    # Install essential packages
    print_info "基本パッケージをインストール..."
    apt-get install -y \
        curl \
        wget \
        git \
        unzip \
        software-properties-common \
        apt-transport-https \
        ca-certificates \
        gnupg \
        lsb-release \
        certbot \
        python3-certbot-nginx
    
    # Install Docker if not present
    if ! command -v docker >/dev/null 2>&1; then
        print_info "Dockerをインストールしています..."
        
        # Add Docker's official GPG key
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
        
        # Set up the stable repository
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
        
        # Install Docker Engine
        apt-get update -qq
        apt-get install -y docker-ce docker-ce-cli containerd.io
        
        # Add current user to docker group
        usermod -aG docker $USER || true
        
        print_info "Dockerインストール完了"
    else
        print_info "Docker は既にインストールされています"
    fi
    
    # Install Docker Compose if not present
    if ! command -v docker-compose >/dev/null 2>&1; then
        print_info "Docker Composeをインストールしています..."
        
        # Get latest version
        DOCKER_COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
        
        # Download and install
        curl -L "https://github.com/docker/compose/releases/download/${DOCKER_COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
        chmod +x /usr/local/bin/docker-compose
        
        print_info "Docker Compose インストール完了"
    else
        print_info "Docker Compose は既にインストールされています"
    fi
}

create_xserver_env() {
    print_step "Xserver用環境設定ファイルを作成..."
    
    # Create optimized environment file for Xserver
    cat > /root/.env.xserver << 'EOF'
# Xserver VPS + Dify HTTPS環境設定

# ドメイン設定 (要変更)
DOMAIN_NAME=username.xsrv.jp
LETSENCRYPT_EMAIL=admin@username.xsrv.jp

# アプリケーションURL
APP_WEB_URL=https://${DOMAIN_NAME}
CONSOLE_WEB_URL=https://${DOMAIN_NAME}  
API_URL=https://${DOMAIN_NAME}
CONSOLE_API_URL=https://${DOMAIN_NAME}

# データベース設定
DB_USERNAME=postgres
DB_PASSWORD=XserverDify2024!
DB_HOST=db
DB_PORT=5432
DB_DATABASE=dify

# Redis設定
REDIS_HOST=redis
REDIS_PORT=6379
REDIS_PASSWORD=XserverDify2024!
REDIS_DB=0

# Celery設定
CELERY_BROKER_URL=redis://:XserverDify2024!@redis:6379/1
BROKER_USE_SSL=false

# ストレージ設定
STORAGE_TYPE=local
STORAGE_LOCAL_PATH=storage

# ベクトルDB設定
VECTOR_STORE=weaviate
WEAVIATE_ENDPOINT=http://weaviate:8080

# セキュリティ設定
SECRET_KEY=xserver-dify-$(date +%s)-secure-key

# OpenAI API (要設定)
OPENAI_API_KEY=your-openai-api-key-here

# ログレベル
LOG_LEVEL=INFO

# Xserver最適化設定
MAX_WORKERS=2
WORKER_CONNECTIONS=1024
EOF
    
    print_info "環境設定ファイルを作成しました: /root/.env.xserver"
    print_warning "DOMAIN_NAME と LETSENCRYPT_EMAIL を実際の値に変更してください"
}

show_next_steps() {
    echo ""
    echo "=== 🎉 基本セットアップ完了！ ==="
    echo ""
    echo "次の手順で完全セットアップを行ってください："
    echo ""
    echo "1. 📝 環境設定ファイルを編集"
    echo "   nano /root/.env.xserver"
    echo "   - DOMAIN_NAME を実際のドメインに変更"  
    echo "   - LETSENCRYPT_EMAIL を実際のメールに変更"
    echo ""
    echo "2. 🔒 SSL証明書を取得"
    echo "   source /root/.env.xserver"
    echo '   ./setup-letsencrypt-enhanced.sh $DOMAIN_NAME $LETSENCRYPT_EMAIL'
    echo ""
    echo "3. 🚀 Dify起動"
    echo "   ./start-dify-https.sh"
    echo ""
    echo "4. 🌐 アクセス確認"
    echo "   https://[あなたのドメイン]"
    echo ""
    echo "Xserverドメイン例："
    echo "  • 無料サブドメイン: username.xsrv.jp"
    echo "  • 独自ドメイン: yourdomain.com"
    echo ""
}

# Main execution
main() {
    print_header
    
    # Show initial setup guide
    show_xserver_setup_guide
    
    read -p "Xserver側の設定は完了していますか？ (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "Xserver側の設定を完了してから再実行してください"
        exit 0
    fi
    
    # Check environment
    check_xserver_environment
    
    # Setup firewall
    setup_firewall
    
    # Install dependencies
    install_dependencies
    
    # Create environment file
    create_xserver_env
    
    # Show next steps
    show_next_steps
}

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    print_error "このスクリプトはroot権限で実行してください"
    print_info "実行方法: sudo $0"
    exit 1
fi

# Run main function
main "$@"