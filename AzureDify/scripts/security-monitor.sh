#!/bin/bash

# ===========================================
# Dify セキュリティ監視スクリプト
# ===========================================

set -euo pipefail

# 設定
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="/var/log/dify-security"
ALERT_EMAIL="${ALERT_EMAIL:-security@your-domain.com}"
THRESHOLD_FAILED_LOGINS=5
THRESHOLD_SUSPICIOUS_REQUESTS=10
CHECK_INTERVAL=300  # 5分

# 色付きログ出力
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
}

alert() {
    local message="$1"
    local priority="${2:-HIGH}"
    
    error "$message"
    
    # Slackアラート送信（設定されている場合）
    if [[ -n "${SLACK_WEBHOOK_URL:-}" ]]; then
        curl -X POST -H 'Content-type: application/json' \
            --data "{\"text\":\"🚨 DIFY SECURITY ALERT [$priority]: $message\"}" \
            "${SLACK_WEBHOOK_URL}" || true
    fi
    
    # メールアラート送信
    if command -v mail &> /dev/null; then
        echo "Security Alert: $message" | mail -s "Dify Security Alert [$priority]" "$ALERT_EMAIL" || true
    fi
    
    # ログ記録
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] ALERT [$priority]: $message" >> "$LOG_DIR/security-alerts.log"
}

# ログディレクトリの作成
setup_logging() {
    sudo mkdir -p "$LOG_DIR"
    sudo chown $(whoami):$(whoami) "$LOG_DIR"
}

# Docker コンテナのセキュリティ状態チェック
check_container_security() {
    log "Docker コンテナセキュリティ状態をチェック中..."
    
    # 実行中のコンテナ一覧
    local containers=$(docker ps --format "table {{.Names}}\t{{.Status}}")
    
    # 権限昇格チェック
    local privileged_containers=$(docker ps --filter "status=running" --format "{{.Names}}" | xargs -I {} docker inspect {} | jq -r '.[] | select(.HostConfig.Privileged == true) | .Name' | sed 's|/||')
    
    if [[ -n "$privileged_containers" ]]; then
        alert "特権コンテナが検出されました: $privileged_containers" "HIGH"
    fi
    
    # ルートユーザーで実行されているコンテナのチェック
    local root_containers=$(docker ps --format "{{.Names}}" | xargs -I {} sh -c 'docker exec {} whoami 2>/dev/null | grep -q root && echo {}' || true)
    
    if [[ -n "$root_containers" ]]; then
        warn "ルートユーザーで実行中のコンテナ: $root_containers"
    fi
    
    # コンテナの異常な再起動チェック
    local restarted_containers=$(docker ps --filter "status=running" --format "{{.Names}}\t{{.Status}}" | grep -E "(Restarting|Exited|Dead)")
    
    if [[ -n "$restarted_containers" ]]; then
        alert "異常なコンテナ状態を検出: $restarted_containers" "MEDIUM"
    fi
}

# ログ解析による脅威検知
analyze_security_logs() {
    log "セキュリティログを解析中..."
    
    local nginx_log="/var/log/nginx/access.log"
    local security_log="/var/log/nginx/security.log"
    local current_time=$(date +%s)
    local five_minutes_ago=$((current_time - 300))
    
    if [[ -f "$nginx_log" ]]; then
        # 過去5分間の失敗したログイン試行
        local failed_logins=$(awk -v start="$five_minutes_ago" '
            {
                # ログの時間を解析してUnixタイムスタンプに変換
                gsub(/\[/, "", $4); gsub(/\]/, "", $4);
                cmd = "date -d \"" $4 "\" +%s";
                cmd | getline log_time; close(cmd);
                
                if (log_time >= start && /401|403/ && /(login|auth)/) {
                    print $1;
                }
            }
        ' "$nginx_log" | sort | uniq -c | sort -nr)
        
        while read count ip; do
            if [[ $count -gt $THRESHOLD_FAILED_LOGINS ]]; then
                alert "IP $ip から $count 回の失敗したログイン試行を検出" "HIGH"
                
                # IPを一時的にブロック
                sudo iptables -A INPUT -s "$ip" -j DROP 2>/dev/null || true
                echo "$ip" >> "$LOG_DIR/blocked-ips.log"
            fi
        done <<< "$failed_logins"
        
        # SQLインジェクション攻撃の検出
        local sql_attacks=$(grep -i -E "(union.*select|insert.*into|drop.*table|update.*set)" "$nginx_log" | tail -n 100)
        if [[ -n "$sql_attacks" ]]; then
            alert "SQLインジェクション攻撃を検出" "CRITICAL"
        fi
        
        # XSS攻撃の検出
        local xss_attacks=$(grep -i -E "(<script|javascript:|<iframe|<object)" "$nginx_log" | tail -n 100)
        if [[ -n "$xss_attacks" ]]; then
            alert "XSS攻撃を検出" "HIGH"
        fi
        
        # ディレクトリトラバーサル攻撃の検出
        local traversal_attacks=$(grep -E "(\.\.\/|\.\.\\\\|%2e%2e)" "$nginx_log" | tail -n 100)
        if [[ -n "$traversal_attacks" ]]; then
            alert "ディレクトリトラバーサル攻撃を検出" "HIGH"
        fi
        
        # 異常な大量リクエスト
        local high_volume_ips=$(awk -v start="$five_minutes_ago" '
            {
                gsub(/\[/, "", $4); gsub(/\]/, "", $4);
                cmd = "date -d \"" $4 "\" +%s";
                cmd | getline log_time; close(cmd);
                
                if (log_time >= start) {
                    print $1;
                }
            }
        ' "$nginx_log" | sort | uniq -c | sort -nr | head -5)
        
        while read count ip; do
            if [[ $count -gt 1000 ]]; then
                alert "IP $ip から過去5分間に $count リクエストを検出（DDoS可能性）" "CRITICAL"
            fi
        done <<< "$high_volume_ips"
    fi
}

# システムリソース監視
monitor_system_resources() {
    log "システムリソースを監視中..."
    
    # CPU使用率チェック
    local cpu_usage=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d'%' -f1)
    if (( $(echo "$cpu_usage > 90" | bc -l) )); then
        alert "CPU使用率が高い: ${cpu_usage}%" "MEDIUM"
    fi
    
    # メモリ使用率チェック
    local mem_usage=$(free | grep Mem | awk '{printf "%.1f", $3/$2 * 100.0}')
    if (( $(echo "$mem_usage > 90" | bc -l) )); then
        alert "メモリ使用率が高い: ${mem_usage}%" "MEDIUM"
    fi
    
    # ディスク使用率チェック
    while read filesystem size used avail percent mountpoint; do
        if [[ "$percent" =~ ^[0-9]+% ]]; then
            local usage_num=${percent%?}
            if [[ $usage_num -gt 90 ]]; then
                alert "ディスク使用率が高い: $mountpoint ($percent)" "MEDIUM"
            fi
        fi
    done < <(df -h | grep -E '^/dev/')
}

# ネットワーク接続監視
monitor_network_connections() {
    log "ネットワーク接続を監視中..."
    
    # 異常な外部接続チェック
    local suspicious_connections=$(netstat -tupln | grep ESTABLISHED | grep -v -E '(127.0.0.1|::1|localhost)')
    
    if [[ -n "$suspicious_connections" ]]; then
        warn "外部接続を検出:\n$suspicious_connections"
    fi
    
    # 未承認のポート開放チェック
    local open_ports=$(netstat -tulpn | grep LISTEN | grep -v -E '(22|80|443|5432|6379|3000|5001|8080)')
    
    if [[ -n "$open_ports" ]]; then
        warn "未承認のポートが開放されている可能性:\n$open_ports"
    fi
}

# Docker イメージの脆弱性スキャン
scan_docker_vulnerabilities() {
    log "Docker イメージの脆弱性をスキャン中..."
    
    if command -v trivy &> /dev/null; then
        local images=("langgenius/dify-api:1.7.0" "langgenius/dify-web:1.7.0" "postgres:15-alpine" "redis:7-alpine")
        
        for image in "${images[@]}"; do
            local scan_result=$(trivy image --exit-code 1 --severity HIGH,CRITICAL "$image" 2>&1 || true)
            
            if [[ $? -ne 0 ]]; then
                alert "脆弱性を検出: $image" "HIGH"
                echo "$scan_result" >> "$LOG_DIR/vulnerability-scan.log"
            fi
        done
    else
        warn "Trivy がインストールされていません。脆弱性スキャンをスキップします。"
    fi
}

# 設定ファイルの整合性チェック
check_config_integrity() {
    log "設定ファイルの整合性をチェック中..."
    
    local config_files=(
        "/etc/nginx/nginx.conf"
        "docker-compose.yml"
        ".env"
    )
    
    for config_file in "${config_files[@]}"; do
        if [[ -f "$config_file" ]]; then
            # ファイルの変更時刻をチェック
            local mod_time=$(stat -c %Y "$config_file")
            local current_time=$(date +%s)
            local age=$((current_time - mod_time))
            
            # 過去1時間以内に変更された場合はアラート
            if [[ $age -lt 3600 ]]; then
                alert "設定ファイルが最近変更されました: $config_file" "MEDIUM"
            fi
        fi
    done
}

# SSL証明書の有効期限チェック
check_ssl_certificates() {
    log "SSL証明書の有効期限をチェック中..."
    
    local cert_file="/etc/letsencrypt/live/your-domain.com/fullchain.pem"
    
    if [[ -f "$cert_file" ]]; then
        local expiry_date=$(openssl x509 -enddate -noout -in "$cert_file" | cut -d= -f2)
        local expiry_timestamp=$(date -d "$expiry_date" +%s)
        local current_timestamp=$(date +%s)
        local days_until_expiry=$(( (expiry_timestamp - current_timestamp) / 86400 ))
        
        if [[ $days_until_expiry -lt 30 ]]; then
            alert "SSL証明書の有効期限が近づいています: $days_until_expiry 日" "HIGH"
        elif [[ $days_until_expiry -lt 7 ]]; then
            alert "SSL証明書の有効期限が間近です: $days_until_expiry 日" "CRITICAL"
        fi
    fi
}

# セキュリティレポートの生成
generate_security_report() {
    local report_file="$LOG_DIR/security-report-$(date +%Y%m%d-%H%M%S).json"
    
    log "セキュリティレポートを生成中: $report_file"
    
    cat > "$report_file" << EOF
{
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "hostname": "$(hostname)",
  "system_info": {
    "uptime": "$(uptime)",
    "kernel": "$(uname -r)",
    "distribution": "$(lsb_release -d -s 2>/dev/null || echo 'Unknown')"
  },
  "docker_status": {
    "running_containers": $(docker ps --format json | jq -s length),
    "total_containers": $(docker ps -a --format json | jq -s length),
    "images": $(docker images --format json | jq -s length)
  },
  "network_status": {
    "listening_ports": $(netstat -tulpn | grep LISTEN | wc -l),
    "established_connections": $(netstat -tupln | grep ESTABLISHED | wc -l)
  },
  "security_metrics": {
    "blocked_ips": $(wc -l < "$LOG_DIR/blocked-ips.log" 2>/dev/null || echo 0),
    "security_alerts": $(wc -l < "$LOG_DIR/security-alerts.log" 2>/dev/null || echo 0)
  }
}
EOF

    log "セキュリティレポートが生成されました: $report_file"
}

# メイン監視ループ
main_monitor_loop() {
    log "Dify セキュリティ監視を開始します..."
    
    setup_logging
    
    while true; do
        log "=== セキュリティチェックサイクル開始 ==="
        
        check_container_security
        analyze_security_logs
        monitor_system_resources
        monitor_network_connections
        scan_docker_vulnerabilities
        check_config_integrity
        check_ssl_certificates
        generate_security_report
        
        log "=== セキュリティチェックサイクル完了 ==="
        log "次のチェックまで ${CHECK_INTERVAL} 秒待機..."
        
        sleep "$CHECK_INTERVAL"
    done
}

# ワンタイムチェック実行
run_security_check() {
    log "セキュリティチェックを実行中..."
    
    setup_logging
    check_container_security
    analyze_security_logs
    monitor_system_resources
    monitor_network_connections
    scan_docker_vulnerabilities
    check_config_integrity
    check_ssl_certificates
    generate_security_report
    
    log "セキュリティチェック完了"
}

# 使用方法の表示
show_usage() {
    echo "使用方法: $0 [OPTIONS]"
    echo ""
    echo "オプション:"
    echo "  --monitor    継続的な監視を開始"
    echo "  --check      ワンタイムセキュリティチェックを実行"
    echo "  --help       このヘルプを表示"
    echo ""
    echo "環境変数:"
    echo "  ALERT_EMAIL       アラート送信先メールアドレス"
    echo "  SLACK_WEBHOOK_URL Slackアラート用Webhook URL"
}

# メイン実行部
case "${1:-}" in
    --monitor)
        main_monitor_loop
        ;;
    --check)
        run_security_check
        ;;
    --help)
        show_usage
        ;;
    *)
        show_usage
        exit 1
        ;;
esac