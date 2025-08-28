#!/bin/bash

# AI Workspace 2025 - Xserver VPS専用セットアップスクリプト

set -e

DOMAIN_NAME="ai-workspace-2025.xvps.jp"
LETSENCRYPT_EMAIL="admin@ai-workspace-2025.xvps.jp"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_header() {
    echo -e "${BLUE}"
    echo "=================================================="
    echo "🤖 AI Workspace 2025 - Dify HTTPS Setup"
    echo "    Domain: ${DOMAIN_NAME}"
    echo "=================================================="
    echo -e "${NC}"
}

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

main() {
    print_header
    
    print_info "設定内容:"
    echo "  🌐 ドメイン: ${DOMAIN_NAME}"
    echo "  📧 メール: ${LETSENCRYPT_EMAIL}"
    echo "  🔒 SSL: Let's Encrypt（自動更新）"
    echo "  🚀 プラットフォーム: Dify AI"
    echo ""
    
    read -p "この設定で続行しますか？ (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 0
    fi
    
    # Create environment file with the specific domain
    print_info "AI Workspace 2025用環境設定を作成..."
    
    cat > /root/.env.ai-workspace << EOF
# AI Workspace 2025 - Dify環境設定

# ドメイン設定
DOMAIN_NAME=${DOMAIN_NAME}
LETSENCRYPT_EMAIL=${LETSENCRYPT_EMAIL}

# アプリケーションURL
APP_WEB_URL=https://${DOMAIN_NAME}
CONSOLE_WEB_URL=https://${DOMAIN_NAME}
API_URL=https://${DOMAIN_NAME}
CONSOLE_API_URL=https://${DOMAIN_NAME}

# データベース設定
DB_USERNAME=postgres
DB_PASSWORD=AIWorkspace2025!
DB_HOST=db
DB_PORT=5432
DB_DATABASE=dify

# Redis設定
REDIS_HOST=redis
REDIS_PORT=6379
REDIS_PASSWORD=AIWorkspace2025!
REDIS_DB=0

# Celery設定
CELERY_BROKER_URL=redis://:AIWorkspace2025!@redis:6379/1
BROKER_USE_SSL=false

# ストレージ設定
STORAGE_TYPE=local
STORAGE_LOCAL_PATH=storage

# ベクトルDB設定
VECTOR_STORE=weaviate
WEAVIATE_ENDPOINT=http://weaviate:8080

# セキュリティ設定
SECRET_KEY=ai-workspace-2025-$(openssl rand -hex 16)

# OpenAI API設定（後で設定）
OPENAI_API_KEY=your-openai-api-key-here

# ログレベル
LOG_LEVEL=INFO

# AI Workspace最適化設定
MAX_WORKERS=4
WORKER_CONNECTIONS=2048
EOF
    
    print_info "環境設定ファイル作成完了: /root/.env.ai-workspace"
    
    # Update Docker Compose with the domain
    print_info "Docker Compose設定を更新..."
    
    # Update nginx config with the specific domain
    sed -i "s/server_name _;/server_name ${DOMAIN_NAME};/g" /root/nginx/dify.conf
    
    print_info "🎉 AI Workspace 2025の設定完了！"
    echo ""
    echo "次の手順:"
    echo "1. SSL証明書取得:"
    echo "   ./setup-letsencrypt-enhanced.sh ${DOMAIN_NAME} ${LETSENCRYPT_EMAIL}"
    echo ""
    echo "2. Dify起動:"
    echo "   ./start-dify-https.sh"
    echo ""
    echo "3. アクセス:"
    echo "   https://${DOMAIN_NAME}"
    echo ""
    echo "🔧 設定ファイル:"
    echo "   環境変数: /root/.env.ai-workspace"
    echo "   Nginx設定: /root/nginx/dify.conf"
    echo ""
}

main "$@"