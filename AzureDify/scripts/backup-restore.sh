#!/bin/bash

# =====================================
# AzureDify バックアップ・復旧スクリプト
# =====================================

set -euo pipefail

# 設定変数
RESOURCE_GROUP="dify-production-rg"
STORAGE_ACCOUNT=""
BACKUP_CONTAINER="dify-backups"
VM_NAME="dify-vm"

# 色付きログ出力
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

info() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO: $1${NC}"
}

# 使用方法の表示
show_usage() {
    echo "使用方法: $0 [backup|restore|list] [オプション]"
    echo ""
    echo "コマンド:"
    echo "  backup              フルバックアップの実行"
    echo "  restore <date>      指定日のバックアップから復旧"
    echo "  list                バックアップ一覧の表示"
    echo "  schedule            自動バックアップのスケジュール設定"
    echo ""
    echo "オプション:"
    echo "  -h, --help          このヘルプを表示"
    echo "  -v, --verbose       詳細出力"
    echo ""
    echo "例:"
    echo "  $0 backup"
    echo "  $0 restore 20240115"
    echo "  $0 list"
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
    
    if ! command -v docker &> /dev/null; then
        error "Docker がインストールされていません"
    fi
    
    # Storage Account の取得
    if [ -z "$STORAGE_ACCOUNT" ]; then
        STORAGE_ACCOUNT=$(az storage account list --resource-group "$RESOURCE_GROUP" --query "[?contains(name, 'dify')].name" -o tsv | head -1)
        if [ -z "$STORAGE_ACCOUNT" ]; then
            error "Storage Account が見つかりません"
        fi
    fi
    
    log "前提条件チェック完了 (Storage Account: $STORAGE_ACCOUNT)"
}

# フルバックアップの実行
perform_backup() {
    local backup_date=$(date +%Y%m%d_%H%M%S)
    local backup_dir="/tmp/dify_backup_$backup_date"
    
    log "フルバックアップを開始します (ID: $backup_date)"
    
    # バックアップディレクトリの作成
    mkdir -p "$backup_dir"
    
    # 1. データベースバックアップ
    log "データベースのバックアップ中..."
    if docker ps --filter "name=db" --format "{{.Names}}" | grep -q "db"; then
        docker exec $(docker ps --filter "name=db" --format "{{.Names}}") \
            pg_dump -U dify dify > "$backup_dir/database_$backup_date.sql"
        
        # 圧縮
        gzip "$backup_dir/database_$backup_date.sql"
        log "データベースバックアップ完了"
    else
        warn "データベースコンテナが見つかりません"
    fi
    
    # 2. Redisバックアップ
    log "Redisのバックアップ中..."
    if docker ps --filter "name=redis" --format "{{.Names}}" | grep -q "redis"; then
        docker exec $(docker ps --filter "name=redis" --format "{{.Names}}") \
            redis-cli BGSAVE
        
        # バックアップファイルの待機
        sleep 5
        
        docker cp $(docker ps --filter "name=redis" --format "{{.Names}}"):/data/dump.rdb \
            "$backup_dir/redis_$backup_date.rdb"
        
        log "Redisバックアップ完了"
    else
        warn "Redisコンテナが見つかりません"
    fi
    
    # 3. アプリケーションファイルのバックアップ
    log "アプリケーションファイルのバックアップ中..."
    if [ -d "volumes" ]; then
        tar -czf "$backup_dir/volumes_$backup_date.tar.gz" volumes/
        log "アプリケーションファイルバックアップ完了"
    else
        warn "volumes ディレクトリが見つかりません"
    fi
    
    # 4. 設定ファイルのバックアップ
    log "設定ファイルのバックアップ中..."
    config_files=(
        "docker-compose.azure.yml"
        ".env.secure"
        "nginx/nginx.conf"
    )
    
    mkdir -p "$backup_dir/config"
    for file in "${config_files[@]}"; do
        if [ -f "$file" ]; then
            cp "$file" "$backup_dir/config/"
        fi
    done
    
    # 5. システム情報の保存
    log "システム情報の保存中..."
    {
        echo "=== Backup Information ==="
        echo "Date: $(date)"
        echo "Hostname: $(hostname)"
        echo "OS: $(lsb_release -d | cut -f2)"
        echo "Docker Version: $(docker --version)"
        echo ""
        echo "=== Running Containers ==="
        docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
        echo ""
        echo "=== System Resources ==="
        df -h
        free -h
    } > "$backup_dir/system_info_$backup_date.txt"
    
    # 6. Azure Storage へのアップロード
    log "Azure Storage へのアップロード中..."
    
    # バックアップの圧縮
    tar -czf "/tmp/dify_full_backup_$backup_date.tar.gz" -C "/tmp" "dify_backup_$backup_date"
    
    # Azure Storage にアップロード
    az storage blob upload \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --name "dify_full_backup_$backup_date.tar.gz" \
        --file "/tmp/dify_full_backup_$backup_date.tar.gz" \
        --overwrite
    
    # チェックサムの計算と保存
    local checksum=$(sha256sum "/tmp/dify_full_backup_$backup_date.tar.gz" | cut -d' ' -f1)
    echo "$checksum" | az storage blob upload \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --name "dify_full_backup_$backup_date.sha256" \
        --overwrite
    
    # 一時ファイルの削除
    rm -rf "$backup_dir"
    rm -f "/tmp/dify_full_backup_$backup_date.tar.gz"
    
    log "フルバックアップが完了しました (ID: $backup_date)"
    info "バックアップサイズ: $(az storage blob show --account-name "$STORAGE_ACCOUNT" --container-name "$BACKUP_CONTAINER" --name "dify_full_backup_$backup_date.tar.gz" --query properties.contentLength -o tsv | numfmt --to=iec)"
    info "チェックサム: $checksum"
}

# バックアップからの復旧
perform_restore() {
    local backup_date="$1"
    local backup_file="dify_full_backup_${backup_date}.tar.gz"
    local restore_dir="/tmp/dify_restore_$(date +%Y%m%d_%H%M%S)"
    
    if [ -z "$backup_date" ]; then
        error "復旧するバックアップ日時を指定してください (例: 20240115_143000)"
    fi
    
    log "バックアップからの復旧を開始します (ID: $backup_date)"
    
    # バックアップファイルの存在確認
    if ! az storage blob exists \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --name "$backup_file" \
        --query exists -o tsv | grep -q "true"; then
        error "指定されたバックアップファイルが見つかりません: $backup_file"
    fi
    
    # 現在のサービス停止確認
    read -p "現在のDifyサービスを停止しますか？ [y/N]: " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        log "Difyサービスを停止中..."
        docker-compose -f config/docker-compose.azure.yml down || warn "サービス停止でエラーが発生しました"
    fi
    
    # バックアップファイルのダウンロード
    log "バックアップファイルをダウンロード中..."
    mkdir -p "$restore_dir"
    
    az storage blob download \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --name "$backup_file" \
        --file "$restore_dir/$backup_file"
    
    # チェックサムの検証
    log "ファイル整合性を検証中..."
    if az storage blob exists \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --name "dify_full_backup_${backup_date}.sha256" \
        --query exists -o tsv | grep -q "true"; then
        
        az storage blob download \
            --account-name "$STORAGE_ACCOUNT" \
            --container-name "$BACKUP_CONTAINER" \
            --name "dify_full_backup_${backup_date}.sha256" \
            --file "$restore_dir/checksum.txt"
        
        local expected_checksum=$(cat "$restore_dir/checksum.txt")
        local actual_checksum=$(sha256sum "$restore_dir/$backup_file" | cut -d' ' -f1)
        
        if [ "$expected_checksum" != "$actual_checksum" ]; then
            error "チェックサムが一致しません。ファイルが破損している可能性があります"
        fi
        
        log "ファイル整合性確認完了"
    else
        warn "チェックサムファイルが見つかりません。整合性検証をスキップします"
    fi
    
    # バックアップの展開
    log "バックアップファイルを展開中..."
    tar -xzf "$restore_dir/$backup_file" -C "$restore_dir"
    
    local extracted_dir="$restore_dir/dify_backup_$backup_date"
    if [ ! -d "$extracted_dir" ]; then
        error "バックアップファイルの展開に失敗しました"
    fi
    
    # データベースの復旧
    log "データベースを復旧中..."
    if [ -f "$extracted_dir/database_${backup_date}.sql.gz" ]; then
        # データベースコンテナの起動（必要時）
        if ! docker ps --filter "name=db" --format "{{.Names}}" | grep -q "db"; then
            log "データベースコンテナを起動中..."
            docker-compose -f config/docker-compose.azure.yml up -d db
            sleep 30
        fi
        
        # データベースの復旧
        gunzip -c "$extracted_dir/database_${backup_date}.sql.gz" | \
            docker exec -i $(docker ps --filter "name=db" --format "{{.Names}}") \
            psql -U dify dify
        
        log "データベース復旧完了"
    else
        warn "データベースバックアップファイルが見つかりません"
    fi
    
    # Redisの復旧
    log "Redisを復旧中..."
    if [ -f "$extracted_dir/redis_${backup_date}.rdb" ]; then
        # Redisコンテナの停止
        docker-compose -f config/docker-compose.azure.yml stop redis || true
        
        # バックアップファイルの配置
        docker cp "$extracted_dir/redis_${backup_date}.rdb" \
            $(docker ps -a --filter "name=redis" --format "{{.Names}}"):/data/dump.rdb
        
        # Redisコンテナの再起動
        docker-compose -f config/docker-compose.azure.yml start redis
        sleep 10
        
        log "Redis復旧完了"
    else
        warn "Redisバックアップファイルが見つかりません"
    fi
    
    # アプリケーションファイルの復旧
    log "アプリケーションファイルを復旧中..."
    if [ -f "$extracted_dir/volumes_${backup_date}.tar.gz" ]; then
        # 現在のvolumesディレクトリのバックアップ
        if [ -d "volumes" ]; then
            mv volumes "volumes.backup.$(date +%Y%m%d_%H%M%S)"
        fi
        
        # バックアップからの復旧
        tar -xzf "$extracted_dir/volumes_${backup_date}.tar.gz"
        
        log "アプリケーションファイル復旧完了"
    else
        warn "アプリケーションファイルバックアップが見つかりません"
    fi
    
    # 設定ファイルの復旧
    log "設定ファイルを復旧中..."
    if [ -d "$extracted_dir/config" ]; then
        for file in "$extracted_dir/config"/*; do
            if [ -f "$file" ]; then
                local filename=$(basename "$file")
                if [ -f "$filename" ]; then
                    cp "$filename" "$filename.backup.$(date +%Y%m%d_%H%M%S)"
                fi
                cp "$file" "./$(dirname "$filename")/"
            fi
        done
        
        log "設定ファイル復旧完了"
    fi
    
    # サービスの再起動
    log "Difyサービスを再起動中..."
    docker-compose -f config/docker-compose.azure.yml up -d
    
    # サービスの健全性確認
    log "サービスの健全性を確認中..."
    sleep 30
    
    for i in {1..10}; do
        if curl -f -s http://localhost/health > /dev/null 2>&1; then
            log "サービスが正常に起動しました"
            break
        fi
        
        if [ $i -eq 10 ]; then
            error "サービスの起動確認に失敗しました"
        fi
        
        sleep 10
    done
    
    # 一時ファイルの削除
    rm -rf "$restore_dir"
    
    log "復旧が完了しました (ID: $backup_date)"
    info "復旧後の確認:"
    info "  - Webアプリケーション: http://localhost"
    info "  - ログ確認: docker-compose -f config/docker-compose.azure.yml logs"
}

# バックアップ一覧の表示
list_backups() {
    log "バックアップ一覧を取得中..."
    
    echo ""
    echo "利用可能なバックアップ:"
    echo "========================"
    
    az storage blob list \
        --account-name "$STORAGE_ACCOUNT" \
        --container-name "$BACKUP_CONTAINER" \
        --query "[?contains(name, 'dify_full_backup_') && contains(name, '.tar.gz')].{Name:name, Size:properties.contentLength, Modified:properties.lastModified}" \
        --output table
    
    echo ""
    info "復旧するには: $0 restore <backup_date>"
    info "例: $0 restore 20240115_143000"
}

# 自動バックアップのスケジュール設定
schedule_backup() {
    log "自動バックアップのスケジュール設定中..."
    
    # Cronジョブの設定
    local cron_job="0 2 * * * cd $(pwd) && ./scripts/backup-restore.sh backup >> /var/log/dify-backup.log 2>&1"
    
    # 既存のcronジョブの確認
    if crontab -l 2>/dev/null | grep -q "backup-restore.sh backup"; then
        warn "自動バックアップは既に設定されています"
        return
    fi
    
    # cronジョブの追加
    (crontab -l 2>/dev/null; echo "$cron_job") | crontab -
    
    # ログローテーションの設定
    sudo tee /etc/logrotate.d/dify-backup > /dev/null << EOF
/var/log/dify-backup.log {
    daily
    rotate 30
    compress
    delaycompress
    missingok
    notifempty
    create 644 $(whoami) $(whoami)
}
EOF
    
    log "自動バックアップが設定されました"
    info "スケジュール: 毎日午前2時"
    info "ログファイル: /var/log/dify-backup.log"
    info "確認コマンド: crontab -l"
}

# メイン処理
main() {
    case "${1:-}" in
        backup)
            check_prerequisites
            perform_backup
            ;;
        restore)
            check_prerequisites
            perform_restore "${2:-}"
            ;;
        list)
            check_prerequisites
            list_backups
            ;;
        schedule)
            check_prerequisites
            schedule_backup
            ;;
        -h|--help)
            show_usage
            ;;
        *)
            echo "エラー: 無効なコマンドです"
            echo ""
            show_usage
            exit 1
            ;;
    esac
}

# スクリプト実行
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi