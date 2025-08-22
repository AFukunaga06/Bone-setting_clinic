# AWS セキュア Dify デプロイメントガイド

## 概要

このガイドでは、AWS環境でDifyを**最高レベルのセキュリティ**で展開する方法を説明します。HTTPS/SSL、WAF、セキュリティグループ、暗号化、監視などの包括的なセキュリティ対策を含んでいます。

## 🛡️ セキュリティ機能

### ネットワークセキュリティ
- **VPC分離**: プライベートサブネットでの データベース・Redis配置
- **セキュリティグループ**: 最小権限の原則に基づく通信制御
- **Application Load Balancer**: SSL終端とセキュリティヘッダー
- **WAF統合**: SQLインジェクション、XSS攻撃の防御

### 暗号化
- **転送時暗号化**: TLS 1.2/1.3、HTTPS強制
- **保存時暗号化**: RDS、ElastiCache、S3の暗号化
- **KMS管理**: AWS Key Management Service による鍵管理

### 認証・認可
- **IAMロール**: コンテナレベルでの権限管理
- **Secrets Manager**: 機密情報の安全な管理
- **Certificate Manager**: SSL証明書の自動管理・更新

### 監視・ログ
- **CloudWatch**: メトリクス・ログ・アラート
- **X-Ray**: 分散トレーシング
- **VPC Flow Logs**: ネットワークトラフィック監視
- **GuardDuty**: 脅威検出

## 📋 前提条件

### 必要なツール
```bash
# AWS CLI
aws --version

# Docker & Docker Compose
docker --version
docker-compose --version

# 必要な権限
# - EC2, VPC, RDS, ElastiCache 管理権限
# - IAM, Certificate Manager 権限
# - CloudWatch, S3 権限
```

### 環境変数設定
```bash
export AWS_DEFAULT_REGION=us-east-1
export DOMAIN_NAME=your-domain.com
export LETSENCRYPT_EMAIL=admin@your-domain.com
```

## 🚀 デプロイメント手順

### 1. 基本デプロイメント

```bash
# リポジトリクローン
git clone <repository-url>
cd AzureDify

# 設定ファイル準備
cp config/.env.aws-secure .env.aws-secure

# 必要な設定を編集
nano .env.aws-secure

# AWS インフラ自動構築 & デプロイ
./scripts/deploy-aws.sh --domain your-domain.com --region us-east-1
```

### 2. SSL証明書セットアップ

#### Option A: AWS Certificate Manager (推奨)
```bash
# ACM証明書を使用（推奨）
./scripts/deploy-aws.sh --domain your-domain.com --ssl-method acm

# DNS検証完了後、ALBリスナー更新
aws elbv2 modify-listener \
  --listener-arn $HTTPS_LISTENER_ARN \
  --certificates CertificateArn=$ACM_CERTIFICATE_ARN
```

#### Option B: Let's Encrypt
```bash
# Let's Encrypt証明書セットアップ
./scripts/setup-letsencrypt-aws.sh \
  --domain your-domain.com \
  --email admin@your-domain.com

# 証明書自動更新の確認
crontab -l | grep letsencrypt
```

### 3. ECSデプロイメント（オプション）

```bash
# ECSクラスター使用
./scripts/deploy-aws.sh --enable-ecs --domain your-domain.com

# ECS Service状態確認
aws ecs describe-services \
  --cluster dify-secure-cluster \
  --services dify-secure-service
```

## 📁 ファイル構成

```
AzureDify/
├── config/
│   ├── docker-compose.aws-secure.yml    # AWS用セキュア設定
│   ├── .env.aws-secure                  # AWS環境変数
│   └── seccomp-profile.json             # セキュリティプロファイル
├── nginx/
│   └── nginx-aws.conf                   # AWS用Nginx設定
├── scripts/
│   ├── deploy-aws.sh                    # AWS自動デプロイ
│   └── setup-letsencrypt-aws.sh        # SSL証明書セットアップ
├── ssl/                                 # SSL証明書格納
├── cloudwatch/                          # CloudWatch設定
└── docs/
    └── aws-deployment-secure.md         # このドキュメント
```

## 🔧 設定のカスタマイズ

### 環境変数の重要設定

```bash
# .env.aws-secure ファイル

# セキュリティ
SECRET_KEY=your-ultra-strong-secret-key-here
INIT_PASSWORD=your-secure-admin-password

# AWS Services
DB_HOST=your-rds-endpoint.cluster-xxxxx.us-east-1.rds.amazonaws.com
REDIS_HOST=your-elasticache-endpoint.cache.amazonaws.com
S3_BUCKET_NAME=your-dify-secure-bucket

# SSL/TLS
ACM_CERTIFICATE_ARN=arn:aws:acm:us-east-1:123456789012:certificate/your-cert
DOMAIN_NAME=your-domain.com

# 監視
SENTRY_DSN=https://your-sentry-dsn@sentry.io/project-id
CLOUDWATCH_LOG_GROUP=/aws/ecs/dify
```

### Nginxセキュリティ設定

主要なセキュリティヘッダー:
```nginx
# nginx-aws.conf の重要設定

# セキュリティヘッダー
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload";
add_header X-Frame-Options DENY;
add_header X-Content-Type-Options nosniff;
add_header Content-Security-Policy "default-src 'self'";

# Rate Limiting
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
limit_req_zone $binary_remote_addr zone=login:10m rate=1r/s;
```

## 📊 監視とアラート

### CloudWatch メトリクス監視

```bash
# CPU使用率アラート
aws cloudwatch put-metric-alarm \
  --alarm-name "DifyHighCPU" \
  --alarm-description "Dify High CPU Usage" \
  --metric-name CPUUtilization \
  --namespace AWS/ECS \
  --statistic Average \
  --period 300 \
  --threshold 80 \
  --comparison-operator GreaterThanThreshold \
  --alarm-actions "arn:aws:sns:us-east-1:123456789012:dify-alerts"

# メモリ使用率アラート
aws cloudwatch put-metric-alarm \
  --alarm-name "DifyHighMemory" \
  --alarm-description "Dify High Memory Usage" \
  --metric-name MemoryUtilization \
  --namespace AWS/ECS \
  --statistic Average \
  --period 300 \
  --threshold 85 \
  --comparison-operator GreaterThanThreshold
```

### ログ監視設定

```bash
# CloudWatch Logs Insights クエリ例

# エラーログ検索
fields @timestamp, @message
| filter @message like /ERROR/
| sort @timestamp desc
| limit 100

# API レスポンス時間監視
fields @timestamp, request_time
| filter request_time > 5
| sort @timestamp desc
```

## 🛡️ セキュリティベストプラクティス

### 1. ネットワークセキュリティ
- すべてのWebトラフィックをHTTPS化
- データベース・Redisはプライベートサブネットに配置
- セキュリティグループで最小限の通信のみ許可
- VPCエンドポイント使用でインターネット経由の通信を削減

### 2. アクセス制御
- IAMロールで最小権限の原則を適用
- MFA有効化によるAWSコンソールアクセス
- API キーの定期ローテーション
- 管理者コンソールへのIP制限

### 3. データ保護
- 転送時・保存時の暗号化
- データベースの自動バックアップ
- S3バージョニング有効化
- ログの長期保存設定

### 4. 監視・対応
- CloudTrail APIログ記録
- GuardDuty脅威検出
- Config コンプライアンス監視
- インシデント対応プラン策定

## 🔍 トラブルシューティング

### よくある問題と解決方法

#### SSL証明書の問題
```bash
# 証明書の確認
openssl x509 -in /path/to/cert.pem -text -noout

# Let's Encrypt証明書の手動更新
certbot renew --force-renewal

# ACM証明書の検証状況確認
aws acm describe-certificate --certificate-arn $ACM_CERT_ARN
```

#### データベース接続エラー
```bash
# RDS接続テスト
psql -h $DB_HOST -U $DB_USERNAME -d $DB_DATABASE

# セキュリティグループ確認
aws ec2 describe-security-groups --group-ids $DB_SECURITY_GROUP
```

#### ログ確認
```bash
# Docker コンテナログ
docker logs dify_api_1

# CloudWatch ログ
aws logs tail /aws/ecs/dify --follow

# Nginx アクセスログ
tail -f logs/nginx/access.log
```

## 📈 パフォーマンス最適化

### 1. データベース最適化
```sql
-- PostgreSQL パフォーマンス設定
ALTER SYSTEM SET shared_buffers = '512MB';
ALTER SYSTEM SET effective_cache_size = '4GB';
ALTER SYSTEM SET work_mem = '16MB';
```

### 2. Redis最適化
```bash
# Redis設定
maxmemory 1gb
maxmemory-policy allkeys-lru
tcp-keepalive 60
```

### 3. Nginx最適化
```nginx
# worker プロセス数最適化
worker_processes auto;
worker_connections 1024;

# ファイル送信最適化
sendfile on;
tcp_nopush on;
tcp_nodelay on;
```

## 💰 コスト最適化

### リソースサイジング推奨
- **RDS**: db.t3.micro（開発） → db.r5.large（本番）
- **ElastiCache**: cache.t3.micro（開発） → cache.r5.large（本番）
- **ECS**: t3.small（API/Web） → c5.large（高トラフィック）

### 監視項目
- CloudWatch での使用量監視
- Reserved Instance の検討
- スポットインスタンス活用（開発環境）

## 🆘 サポート

### ログ収集方法
```bash
# デバッグ用ログ収集スクリプト
./scripts/collect-debug-logs.sh

# AWS サポート向けログパッケージ作成
tar -czf dify-aws-logs-$(date +%Y%m%d).tar.gz logs/
```

### 緊急連絡先
- AWS Support: AWSコンソール内
- Dify Community: https://github.com/langgenius/dify
- セキュリティ問題: security@your-domain.com

---

**注意**: このガイドは本番環境での使用を想定しています。設定を変更する前に必ずテスト環境で検証してください。