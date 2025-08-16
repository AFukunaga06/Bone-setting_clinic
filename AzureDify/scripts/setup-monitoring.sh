#!/bin/bash

# =====================================
# Dify セキュリティ監視システム設定スクリプト
# =====================================

set -euo pipefail

# 設定変数
RESOURCE_GROUP="dify-production-rg"
LOG_WORKSPACE="dify-logs"
APP_INSIGHTS="dify-app-insights"
VM_NAME="dify-vm"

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
    exit 1
}

# Application Insights の作成
create_application_insights() {
    log "Application Insights を作成しています..."
    
    az monitor app-insights component create \
        --app "$APP_INSIGHTS" \
        --resource-group "$RESOURCE_GROUP" \
        --location japaneast \
        --kind web \
        --application-type web
    
    log "Application Insights '$APP_INSIGHTS' を作成しました"
}

# カスタムログテーブルの作成
create_custom_log_tables() {
    log "カスタムログテーブルを作成しています..."
    
    # セキュリティイベントテーブル
    cat > security_events_table.json << 'EOF'
{
    "properties": {
        "schema": {
            "name": "SecurityEvents_CL",
            "columns": [
                {
                    "name": "TimeGenerated",
                    "type": "datetime"
                },
                {
                    "name": "EventType",
                    "type": "string"
                },
                {
                    "name": "UserId",
                    "type": "string"
                },
                {
                    "name": "IpAddress",
                    "type": "string"
                },
                {
                    "name": "UserAgent",
                    "type": "string"
                },
                {
                    "name": "Details",
                    "type": "dynamic"
                },
                {
                    "name": "Severity",
                    "type": "string"
                },
                {
                    "name": "Source",
                    "type": "string"
                }
            ]
        }
    }
}
EOF

    # API アクセスログテーブル
    cat > api_access_table.json << 'EOF'
{
    "properties": {
        "schema": {
            "name": "ApiAccess_CL",
            "columns": [
                {
                    "name": "TimeGenerated",
                    "type": "datetime"
                },
                {
                    "name": "UserId",
                    "type": "string"
                },
                {
                    "name": "Endpoint",
                    "type": "string"
                },
                {
                    "name": "Method",
                    "type": "string"
                },
                {
                    "name": "StatusCode",
                    "type": "int"
                },
                {
                    "name": "ResponseTime",
                    "type": "real"
                },
                {
                    "name": "IpAddress",
                    "type": "string"
                },
                {
                    "name": "UserAgent",
                    "type": "string"
                }
            ]
        }
    }
}
EOF

    log "カスタムログテーブルを作成しました"
}

# アラートルールの作成
create_alert_rules() {
    log "セキュリティアラートルールを作成しています..."
    
    # 高CPU使用率アラート
    az monitor metrics alert create \
        --name "HighCPUUsage" \
        --resource-group "$RESOURCE_GROUP" \
        --scopes "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Compute/virtualMachines/$VM_NAME" \
        --condition "avg Percentage CPU > 80" \
        --description "CPU使用率が80%を超えました" \
        --evaluation-frequency PT1M \
        --window-size PT5M \
        --severity 2 \
        --action-group "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/microsoft.insights/actionGroups/dify-security-alerts"
    
    # 高メモリ使用率アラート
    az monitor metrics alert create \
        --name "HighMemoryUsage" \
        --resource-group "$RESOURCE_GROUP" \
        --scopes "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Compute/virtualMachines/$VM_NAME" \
        --condition "avg Available Memory Bytes < 1073741824" \
        --description "利用可能メモリが1GB未満になりました" \
        --evaluation-frequency PT1M \
        --window-size PT5M \
        --severity 2
    
    # ディスク使用率アラート
    az monitor metrics alert create \
        --name "HighDiskUsage" \
        --resource-group "$RESOURCE_GROUP" \
        --scopes "/subscriptions/$(az account show --query id -o tsv)/resourceGroups/$RESOURCE_GROUP/providers/Microsoft.Compute/virtualMachines/$VM_NAME" \
        --condition "avg Disk Read Bytes > 104857600" \
        --description "ディスク読み取りが異常に高くなっています" \
        --evaluation-frequency PT5M \
        --window-size PT15M \
        --severity 3
    
    log "メトリクスアラートルールを作成しました"
}

# ログ分析クエリの作成
create_log_queries() {
    log "ログ分析クエリを作成しています..."
    
    # 保存されたクエリ用のフォルダ作成
    mkdir -p log_queries
    
    # 失敗したログイン試行の検知
    cat > log_queries/failed_logins.kql << 'EOF'
// 失敗したログイン試行（過去1時間）
SecurityEvents_CL
| where TimeGenerated > ago(1h)
| where EventType == "login_failure"
| summarize FailedAttempts = count() by IpAddress, UserId
| where FailedAttempts >= 5
| order by FailedAttempts desc
EOF

    # 異常なAPIアクセスパターン
    cat > log_queries/unusual_api_access.kql << 'EOF'
// 異常なAPIアクセスパターン（過去24時間）
ApiAccess_CL
| where TimeGenerated > ago(24h)
| summarize 
    RequestCount = count(),
    UniqueEndpoints = dcount(Endpoint),
    AvgResponseTime = avg(ResponseTime),
    ErrorRate = countif(StatusCode >= 400) * 100.0 / count()
    by UserId, IpAddress
| where RequestCount > 1000 or ErrorRate > 10.0 or AvgResponseTime > 5000
| order by RequestCount desc
EOF

    # セキュリティイベントサマリー
    cat > log_queries/security_summary.kql << 'EOF'
// セキュリティイベントサマリー（過去24時間）
SecurityEvents_CL
| where TimeGenerated > ago(24h)
| summarize EventCount = count() by EventType, Severity
| order by EventCount desc
EOF

    # 地理的異常検知
    cat > log_queries/geo_anomaly.kql << 'EOF'
// 地理的異常アクセス検知
ApiAccess_CL
| where TimeGenerated > ago(6h)
| extend Country = geo_info_from_ip_address(IpAddress).country
| summarize Countries = make_set(Country) by UserId
| where array_length(Countries) > 1
| project UserId, SuspiciousCountries = Countries
EOF

    # SQLインジェクション試行検知
    cat > log_queries/sql_injection_attempts.kql << 'EOF'
// SQLインジェクション試行の検知
ApiAccess_CL
| where TimeGenerated > ago(24h)
| where Endpoint contains "'" or Endpoint contains "--" or Endpoint contains "union" or Endpoint contains "select"
| project TimeGenerated, UserId, IpAddress, Endpoint, UserAgent
| order by TimeGenerated desc
EOF

    log "ログ分析クエリを作成しました"
}

# ダッシュボードの作成
create_security_dashboard() {
    log "セキュリティダッシュボードを作成しています..."
    
    cat > security_dashboard.json << 'EOF'
{
    "lenses": {
        "0": {
            "order": 0,
            "parts": {
                "0": {
                    "position": {
                        "x": 0,
                        "y": 0,
                        "colSpan": 6,
                        "rowSpan": 4
                    },
                    "metadata": {
                        "inputs": [
                            {
                                "name": "resourceTypeMode",
                                "isOptional": true
                            },
                            {
                                "name": "ComponentId",
                                "value": {
                                    "SubscriptionId": "",
                                    "ResourceGroup": "dify-production-rg",
                                    "Name": "dify-logs"
                                },
                                "isOptional": true
                            },
                            {
                                "name": "Query",
                                "value": "SecurityEvents_CL\n| where TimeGenerated > ago(24h)\n| summarize EventCount = count() by EventType\n| render piechart",
                                "isOptional": true
                            }
                        ],
                        "type": "Extension/Microsoft_OperationsManagementSuite_Workspace/PartType/LogsDashboardPart",
                        "settings": {
                            "content": {
                                "Query": "SecurityEvents_CL\n| where TimeGenerated > ago(24h)\n| summarize EventCount = count() by EventType\n| render piechart",
                                "PartTitle": "セキュリティイベント分布"
                            }
                        }
                    }
                },
                "1": {
                    "position": {
                        "x": 6,
                        "y": 0,
                        "colSpan": 6,
                        "rowSpan": 4
                    },
                    "metadata": {
                        "inputs": [
                            {
                                "name": "Query",
                                "value": "ApiAccess_CL\n| where TimeGenerated > ago(24h)\n| summarize RequestCount = count() by bin(TimeGenerated, 1h)\n| render timechart",
                                "isOptional": true
                            }
                        ],
                        "type": "Extension/Microsoft_OperationsManagementSuite_Workspace/PartType/LogsDashboardPart",
                        "settings": {
                            "content": {
                                "PartTitle": "API リクエスト数推移"
                            }
                        }
                    }
                }
            }
        }
    },
    "metadata": {
        "model": {
            "timeRange": {
                "value": {
                    "relative": {
                        "duration": 24,
                        "timeUnit": 1
                    }
                },
                "type": "MsPortalFx.Composition.Configuration.ValueTypes.TimeRange"
            }
        }
    }
}
EOF

    log "セキュリティダッシュボードを作成しました"
}

# Fluent Bit ログエージェントの設定
setup_log_agent() {
    log "Fluent Bit ログエージェントを設定しています..."
    
    cat > fluent-bit-config.conf << 'EOF'
[SERVICE]
    Flush         1
    Log_Level     info
    Daemon        off
    Parsers_File  parsers.conf

[INPUT]
    Name              tail
    Path              /var/log/dify/security.log
    Tag               security
    Parser            json

[INPUT]
    Name              tail
    Path              /var/log/dify/api.log
    Tag               api
    Parser            json

[INPUT]
    Name              tail
    Path              /var/log/nginx/access.log
    Tag               nginx
    Parser            nginx

[OUTPUT]
    Name              azure
    Match             *
    Customer_ID       ${LOG_ANALYTICS_WORKSPACE_ID}
    Shared_Key        ${LOG_ANALYTICS_PRIMARY_KEY}
    Log_Type          DifyLogs
    Time_Key          @timestamp
EOF

    cat > parsers.conf << 'EOF'
[PARSER]
    Name        json
    Format      json
    Time_Key    timestamp
    Time_Format %Y-%m-%dT%H:%M:%S.%L

[PARSER]
    Name        nginx
    Format      regex
    Regex       ^(?<remote>[^ ]*) (?<host>[^ ]*) (?<user>[^ ]*) \[(?<time>[^\]]*)\] "(?<method>\S+)(?: +(?<path>[^\"]*?)(?: +\S*)?)?" (?<code>[^ ]*) (?<size>[^ ]*)(?: "(?<referer>[^\"]*)" "(?<agent>[^\"]*)")?$
    Time_Key    time
    Time_Format %d/%b/%Y:%H:%M:%S %z
EOF

    log "Fluent Bit 設定ファイルを作成しました"
}

# セキュリティ監視スクリプトの作成
create_monitoring_scripts() {
    log "セキュリティ監視スクリプトを作成しています..."
    
    # リアルタイム脅威検知スクリプト
    cat > threat_detection.py << 'EOF'
#!/usr/bin/env python3
import json
import time
import requests
from datetime import datetime, timedelta
import redis
import smtplib
from email.mime.text import MIMEText
from email.mime.multipart import MIMEMultipart

class ThreatDetector:
    def __init__(self):
        self.redis_client = redis.Redis(host='localhost', port=6379, db=1)
        self.log_analytics_endpoint = "YOUR_LOG_ANALYTICS_ENDPOINT"
        self.alert_email = "security@your-domain.com"
    
    def check_brute_force_attacks(self):
        """ブルートフォース攻撃の検知"""
        query = """
        SecurityEvents_CL
        | where TimeGenerated > ago(10m)
        | where EventType == "login_failure"
        | summarize FailedAttempts = count() by IpAddress
        | where FailedAttempts >= 10
        """
        
        results = self.execute_log_query(query)
        if results:
            for result in results:
                self.send_alert(
                    "Brute Force Attack Detected",
                    f"IP {result['IpAddress']} has {result['FailedAttempts']} failed login attempts"
                )
    
    def check_data_exfiltration(self):
        """データ持ち出しの検知"""
        query = """
        ApiAccess_CL
        | where TimeGenerated > ago(5m)
        | where StatusCode == 200
        | summarize DataTransfer = sum(ResponseSize) by UserId
        | where DataTransfer > 100000000  // 100MB
        """
        
        results = self.execute_log_query(query)
        if results:
            for result in results:
                self.send_alert(
                    "Potential Data Exfiltration",
                    f"User {result['UserId']} downloaded {result['DataTransfer']} bytes"
                )
    
    def check_unusual_access_patterns(self):
        """異常なアクセスパターンの検知"""
        query = """
        ApiAccess_CL
        | where TimeGenerated > ago(1h)
        | extend Hour = format_datetime(TimeGenerated, 'HH')
        | where Hour in ('00', '01', '02', '03', '04', '05')  // 深夜アクセス
        | summarize RequestCount = count() by UserId
        | where RequestCount > 50
        """
        
        results = self.execute_log_query(query)
        if results:
            for result in results:
                self.send_alert(
                    "Unusual Access Pattern",
                    f"User {result['UserId']} made {result['RequestCount']} requests during night hours"
                )
    
    def execute_log_query(self, query):
        """Log Analytics クエリの実行"""
        # 実装は環境に応じて調整
        return []
    
    def send_alert(self, subject, message):
        """アラート送信"""
        print(f"ALERT: {subject} - {message}")
        # メール送信やSlack通知の実装
    
    def run(self):
        """監視の実行"""
        while True:
            try:
                self.check_brute_force_attacks()
                self.check_data_exfiltration()
                self.check_unusual_access_patterns()
                time.sleep(60)  # 1分間隔
            except Exception as e:
                print(f"Error in threat detection: {e}")
                time.sleep(60)

if __name__ == "__main__":
    detector = ThreatDetector()
    detector.run()
EOF

    # システムヘルスチェックスクリプト
    cat > health_check.py << 'EOF'
#!/usr/bin/env python3
import docker
import psutil
import requests
import json
from datetime import datetime

class HealthChecker:
    def __init__(self):
        self.docker_client = docker.from_env()
        self.alerts = []
    
    def check_docker_containers(self):
        """Dockerコンテナのヘルスチェック"""
        required_containers = ['dify-api', 'dify-web', 'dify-db', 'dify-redis']
        
        for container_name in required_containers:
            try:
                container = self.docker_client.containers.get(container_name)
                if container.status != 'running':
                    self.alerts.append(f"Container {container_name} is not running")
            except docker.errors.NotFound:
                self.alerts.append(f"Container {container_name} not found")
    
    def check_system_resources(self):
        """システムリソースのチェック"""
        cpu_percent = psutil.cpu_percent(interval=1)
        memory = psutil.virtual_memory()
        disk = psutil.disk_usage('/')
        
        if cpu_percent > 80:
            self.alerts.append(f"High CPU usage: {cpu_percent}%")
        
        if memory.percent > 85:
            self.alerts.append(f"High memory usage: {memory.percent}%")
        
        if disk.percent > 90:
            self.alerts.append(f"High disk usage: {disk.percent}%")
    
    def check_application_endpoints(self):
        """アプリケーションエンドポイントのチェック"""
        endpoints = [
            'http://localhost/health',
            'http://localhost/api/health'
        ]
        
        for endpoint in endpoints:
            try:
                response = requests.get(endpoint, timeout=5)
                if response.status_code != 200:
                    self.alerts.append(f"Endpoint {endpoint} returned {response.status_code}")
            except requests.RequestException as e:
                self.alerts.append(f"Endpoint {endpoint} is unreachable: {e}")
    
    def send_alerts(self):
        """アラートの送信"""
        if self.alerts:
            alert_data = {
                'timestamp': datetime.utcnow().isoformat(),
                'alerts': self.alerts
            }
            print(json.dumps(alert_data, indent=2))
            # ここでLog Analyticsやメール通知を実装
    
    def run(self):
        """ヘルスチェックの実行"""
        self.check_docker_containers()
        self.check_system_resources()
        self.check_application_endpoints()
        self.send_alerts()

if __name__ == "__main__":
    checker = HealthChecker()
    checker.run()
EOF

    chmod +x threat_detection.py health_check.py
    log "セキュリティ監視スクリプトを作成しました"
}

# Grafanaダッシュボードの設定
setup_grafana_dashboard() {
    log "Grafana ダッシュボードを設定しています..."
    
    cat > dify-security-dashboard.json << 'EOF'
{
  "dashboard": {
    "id": null,
    "title": "Dify Security Dashboard",
    "tags": ["security", "dify"],
    "timezone": "browser",
    "panels": [
      {
        "id": 1,
        "title": "Login Attempts",
        "type": "stat",
        "targets": [
          {
            "expr": "sum(rate(dify_login_attempts_total[5m]))",
            "legendFormat": "Login Rate"
          }
        ],
        "gridPos": {"h": 4, "w": 6, "x": 0, "y": 0}
      },
      {
        "id": 2,
        "title": "Failed Login Attempts",
        "type": "stat",
        "targets": [
          {
            "expr": "sum(rate(dify_failed_login_attempts_total[5m]))",
            "legendFormat": "Failed Login Rate"
          }
        ],
        "gridPos": {"h": 4, "w": 6, "x": 6, "y": 0}
      },
      {
        "id": 3,
        "title": "API Request Rate",
        "type": "graph",
        "targets": [
          {
            "expr": "sum(rate(dify_api_requests_total[5m])) by (endpoint)",
            "legendFormat": "{{endpoint}}"
          }
        ],
        "gridPos": {"h": 8, "w": 12, "x": 0, "y": 4}
      },
      {
        "id": 4,
        "title": "Security Events",
        "type": "table",
        "targets": [
          {
            "expr": "dify_security_events_total",
            "legendFormat": "{{event_type}}"
          }
        ],
        "gridPos": {"h": 8, "w": 12, "x": 12, "y": 4}
      }
    ],
    "time": {
      "from": "now-1h",
      "to": "now"
    },
    "refresh": "5s"
  }
}
EOF

    log "Grafana ダッシュボード設定を作成しました"
}

# メイン実行フロー
main() {
    log "セキュリティ監視システムの設定を開始します..."
    
    create_application_insights
    create_custom_log_tables
    create_alert_rules
    create_log_queries
    create_security_dashboard
    setup_log_agent
    create_monitoring_scripts
    setup_grafana_dashboard
    
    log "セキュリティ監視システムの設定が完了しました！"
    
    echo ""
    echo "=========================================="
    echo "セキュリティ監視システム設定完了"
    echo "=========================================="
    echo ""
    echo "作成されたファイル:"
    echo "  - fluent-bit-config.conf: ログエージェント設定"
    echo "  - log_queries/: KQLクエリ集"
    echo "  - threat_detection.py: リアルタイム脅威検知"
    echo "  - health_check.py: システムヘルスチェック"
    echo "  - dify-security-dashboard.json: Grafanaダッシュボード"
    echo ""
    echo "次のステップ:"
    echo "1. Log Analytics WorkspaceのIDとキーを設定"
    echo "2. threat_detection.pyをバックグラウンドで実行"
    echo "3. health_check.pyをCronジョブに設定"
    echo "4. Grafanaダッシュボードをインポート"
    echo ""
    echo "=========================================="
}

# スクリプト実行
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi