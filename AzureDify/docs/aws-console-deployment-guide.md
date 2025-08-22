# AWS マネジメントコンソール Dify デプロイメントガイド

## 🖥️ コンソールを使った完全ガイド

このガイドでは、**AWS マネジメントコンソール**を使用してDifyを安全にデプロイする方法を説明します。

## 📋 事前準備

### ✅ 必要なもの
- AWS アカウント（管理者権限）
- ドメイン名（例：dify.example.com）
- メールアドレス（アラート通知用）

### 🔑 必要な権限
```
AmazonEC2FullAccess
AmazonRDSFullAccess
AmazonECSFullAccess
AmazonS3FullAccess
AWSCertificateManagerFullAccess
CloudWatchFullAccess
```

## 🚀 デプロイメント方法

### **方法1: CloudFormation（推奨）**

#### ステップ1: CloudFormationテンプレート使用
1. **AWSコンソール** → **CloudFormation** → **スタックを作成**
2. **テンプレートファイルをアップロード**: `aws-console/cloudformation-template.yaml`
3. **パラメータ設定**:
   ```
   ProjectName: dify-secure
   DomainName: your-domain.com
   DBPassword: [強力なパスワード]
   RedisPassword: [強力なパスワード]
   SecretKey: [32文字以上のランダム文字列]
   ```

#### ステップ2: スタック作成実行
1. **設定を確認** → **スタックを作成**
2. **作成完了まで待機**（15-20分）
3. **出力タブ**でエンドポイント情報を確認

### **方法2: 手動設定（詳細制御）**

#### 🌐 **1. VPC・ネットワーク設定**

##### VPC作成
```
AWS Console → VPC → VPCを作成
┌─────────────────────────┐
│ 名前: dify-secure-vpc   │
│ CIDR: 10.0.0.0/16      │
│ DNS解決: 有効           │
│ DNSホスト名: 有効       │
└─────────────────────────┘
```

##### サブネット作成
```
パブリックサブネット1
├── 名前: dify-public-subnet-1
├── CIDR: 10.0.1.0/24
└── AZ: us-east-1a

パブリックサブネット2
├── 名前: dify-public-subnet-2
├── CIDR: 10.0.2.0/24
└── AZ: us-east-1b

プライベートサブネット1
├── 名前: dify-private-subnet-1
├── CIDR: 10.0.10.0/24
└── AZ: us-east-1a

プライベートサブネット2
├── 名前: dify-private-subnet-2
├── CIDR: 10.0.11.0/24
└── AZ: us-east-1b
```

##### インターネットゲートウェイ
```
VPC → インターネットゲートウェイ → 作成
├── 名前: dify-igw
└── VPCにアタッチ: dify-secure-vpc
```

##### ルートテーブル設定
```
パブリックルートテーブル
├── 名前: dify-public-rt
├── ルート追加: 0.0.0.0/0 → dify-igw
└── サブネット関連付け: パブリックサブネット1,2
```

#### 🔒 **2. セキュリティグループ設定**

##### ALB用セキュリティグループ
```
EC2 → セキュリティグループ → セキュリティグループを作成
┌─────────────────────────────┐
│ 名前: dify-alb-sg           │
│ 説明: ALB用セキュリティグループ │
│ VPC: dify-secure-vpc        │
│                             │
│ インバウンドルール:          │
│ HTTP (80) ← 0.0.0.0/0      │
│ HTTPS (443) ← 0.0.0.0/0    │
└─────────────────────────────┘
```

##### アプリケーション用セキュリティグループ
```
┌─────────────────────────────┐
│ 名前: dify-app-sg           │
│ 説明: アプリ用セキュリティグループ │
│ VPC: dify-secure-vpc        │
│                             │
│ インバウンドルール:          │
│ カスタムTCP (3000) ← dify-alb-sg │
│ カスタムTCP (5001) ← dify-alb-sg │
└─────────────────────────────┘
```

##### データベース用セキュリティグループ
```
┌─────────────────────────────┐
│ 名前: dify-db-sg            │
│ 説明: DB用セキュリティグループ  │
│ VPC: dify-secure-vpc        │
│                             │
│ インバウンドルール:          │
│ PostgreSQL (5432) ← dify-app-sg │
│ Redis (6379) ← dify-app-sg  │
└─────────────────────────────┘
```

#### 💾 **3. データベース設定**

##### RDS PostgreSQL作成
```
RDS → データベース → データベースを作成
┌─────────────────────────────┐
│ エンジンタイプ: PostgreSQL   │
│ バージョン: 15.4            │
│ テンプレート: 本番          │
│ DBインスタンス識別子:        │
│   dify-secure-db           │
│ マスターユーザー名:          │
│   dify_admin               │
│ マスターパスワード:          │
│   [強力なパスワード]         │
│                            │
│ DBインスタンスクラス:        │
│   db.t3.micro              │
│ ストレージタイプ: gp2       │
│ 割り当てストレージ: 20GB    │
│                            │
│ VPC: dify-secure-vpc       │
│ サブネットグループ: 新規作成 │
│ セキュリティグループ:       │
│   dify-db-sg               │
│                            │
│ 暗号化: 有効               │
│ バックアップ保持: 7日      │
│ 削除保護: 有効             │
└─────────────────────────────┘
```

##### ElastiCache Redis作成
```
ElastiCache → Redisクラスター → 作成
┌─────────────────────────────┐
│ クラスターモード: 無効       │
│ 名前: dify-secure-redis     │
│ ノードタイプ: cache.t3.micro │
│ レプリカ数: 0              │
│                            │
│ サブネットグループ: 新規作成 │
│ VPC: dify-secure-vpc       │
│ セキュリティグループ:       │
│   dify-db-sg               │
│                            │
│ 転送時の暗号化: 有効        │
│ 保存時の暗号化: 有効        │
│ 認証トークン: [パスワード]  │
└─────────────────────────────┘
```

#### 🗂️ **4. S3ストレージ設定**

```
S3 → バケットを作成
┌─────────────────────────────┐
│ バケット名:                 │
│   dify-files-[アカウントID]  │
│ リージョン: us-east-1       │
│                            │
│ パブリックアクセス設定:      │
│   すべてブロック (推奨)      │
│                            │
│ バケットバージョニング: 有効 │
│ サーバー側暗号化: 有効      │
│ 暗号化タイプ: SSE-S3       │
└─────────────────────────────┘
```

#### 🔐 **5. SSL証明書設定**

```
Certificate Manager → 証明書をリクエスト
┌─────────────────────────────┐
│ 証明書タイプ: パブリック     │
│ ドメイン名:                 │
│   your-domain.com          │
│   *.your-domain.com        │
│                            │
│ 検証方法: DNS検証           │
│ キーアルゴリズム: RSA-2048  │
└─────────────────────────────┘
```

**DNS検証手順:**
1. Certificate Managerで**DNS検証レコード**を確認
2. ドメインのDNS設定に**CNAMEレコード**を追加
3. 検証完了まで待機（通常5-15分）

#### ⚖️ **6. Application Load Balancer設定**

```
EC2 → ロードバランサー → Application Load Balancer作成
┌─────────────────────────────┐
│ 名前: dify-secure-alb       │
│ スキーム: インターネット向け │
│ IPアドレスタイプ: IPv4      │
│                            │
│ VPC: dify-secure-vpc       │
│ サブネット:                │
│   dify-public-subnet-1     │
│   dify-public-subnet-2     │
│                            │
│ セキュリティグループ:       │
│   dify-alb-sg              │
└─────────────────────────────┘
```

**ターゲットグループ作成:**
```
Web用ターゲットグループ
├── 名前: dify-web-tg
├── プロトコル: HTTP
├── ポート: 3000
├── ターゲットタイプ: IP
└── ヘルスチェック: /

API用ターゲットグループ  
├── 名前: dify-api-tg
├── プロトコル: HTTP
├── ポート: 5001
├── ターゲットタイプ: IP
└── ヘルスチェック: /health
```

**リスナー設定:**
```
HTTPリスナー (ポート80)
└── アクション: HTTPS(443)にリダイレクト

HTTPSリスナー (ポート443)
├── SSL証明書: 作成した証明書
└── デフォルトアクション: dify-web-tgに転送
```

#### 🐳 **7. ECS設定**

##### ECSクラスター作成
```
ECS → クラスター → クラスターを作成
┌─────────────────────────────┐
│ クラスター名: dify-cluster   │
│ インフラストラクチャ: Fargate │
│ モニタリング:               │
│   Container Insights有効    │
└─────────────────────────────┘
```

##### タスク定義作成
```
ECS → タスク定義 → 新しいタスク定義を作成
```

**基本設定:**
```
┌─────────────────────────────┐
│ ファミリー: dify-secure-task │
│ 起動タイプ: Fargate         │
│ OS: Linux                   │
│ CPU: 1024                   │
│ メモリ: 2048                │
│                            │
│ タスクロール: dify-task-role │
│ 実行ロール:                 │
│   ecsTaskExecutionRole     │
└─────────────────────────────┘
```

**コンテナ定義（JSON使用）:**
作成済みの `aws-console/ecs-task-definition.json` をコピー&ペーストで使用

##### ECSサービス作成
```
ECS → クラスター → dify-cluster → サービス → 作成
┌─────────────────────────────┐
│ 起動タイプ: Fargate         │
│ タスク定義: dify-secure-task │
│ サービス名: dify-service    │
│ タスク数: 1                 │
│                            │
│ VPC: dify-secure-vpc       │
│ サブネット:                │
│   dify-public-subnet-1     │
│   dify-public-subnet-2     │
│ セキュリティグループ:       │
│   dify-app-sg              │
│                            │
│ パブリックIP: 有効          │
│ ロードバランサー:           │
│   Application Load Balancer │
│   dify-secure-alb          │
└─────────────────────────────┘
```

#### 🔍 **8. 監視設定**

##### CloudWatchアラーム
```
CloudWatch → アラーム → アラームを作成

CPU使用率アラーム
├── メトリクス: AWS/ECS > CPUUtilization
├── 閾値: 80%
├── 期間: 5分
└── アクション: SNS通知

メモリ使用率アラーム
├── メトリクス: AWS/ECS > MemoryUtilization  
├── 閾値: 85%
├── 期間: 5分
└── アクション: SNS通知
```

## 🔧 **デプロイ後の設定**

### **1. DNS設定**
```
ドメインレジストラで以下のレコードを設定:

A Record
├── your-domain.com → [ALBのIPアドレス]
├── api.your-domain.com → [ALBのIPアドレス]
└── admin.your-domain.com → [ALBのIPアドレス]

またはCNAME Record  
├── your-domain.com → [ALBのDNS名]
├── api.your-domain.com → [ALBのDNS名]
└── admin.your-domain.com → [ALBのDNS名]
```

### **2. アプリケーション初期設定**
1. **Difyアクセス**: `https://your-domain.com`
2. **初期管理者アカウント作成**
3. **API設定確認**: `https://api.your-domain.com/health`

### **3. セキュリティ設定**

#### WAF設定
```
WAF & Shield → Web ACLs → ウェブACLを作成
┌─────────────────────────────┐
│ 名前: dify-waf              │
│ リソースタイプ: Regional    │
│ リージョン: us-east-1       │
│                            │
│ 関連付けAWSリソース:        │
│   dify-secure-alb          │
│                            │
│ ルール:                    │
│   AWS管理ルール             │
│   - Core rule set          │
│   - Known bad inputs       │
│   - SQL injection          │
└─────────────────────────────┘
```

#### GuardDuty有効化
```
GuardDuty → 使用開始
├── 脅威検出: 有効
├── VPCフローログ: 有効
├── DNS ログ: 有効
└── S3保護: 有効
```

## 📊 **動作確認手順**

### **1. サービス状態確認**
```
✅ ECS → サービス → RUNNING状態
✅ RDS → 利用可能状態  
✅ ElastiCache → 利用可能状態
✅ ALB → アクティブ状態
✅ SSL証明書 → 発行済み状態
```

### **2. 接続テスト**
```bash
# HTTP → HTTPS リダイレクト確認
curl -I http://your-domain.com
# 期待結果: 301 Redirect

# HTTPS接続確認
curl -I https://your-domain.com
# 期待結果: 200 OK

# API接続確認
curl https://api.your-domain.com/health
# 期待結果: {"status": "ok"}
```

### **3. ログ確認**
```
CloudWatch → ロググループ
├── /ecs/dify-api
├── /ecs/dify-worker
└── /ecs/dify-web
```

## 🚨 **トラブルシューティング**

### **よくある問題**

#### ECSタスクが起動しない
```
原因候補:
✓ セキュリティグループ設定
✓ IAMロール権限
✓ Secrets Manager設定
✓ 環境変数設定

解決方法:
1. CloudWatch Logs確認
2. セキュリティグループ確認
3. IAM権限確認
```

#### SSL証明書の検証が失敗
```
原因候補:
✓ DNS設定ミス
✓ CNAME レコード設定

解決方法:
1. DNS伝播確認 (dig コマンド)
2. Certificate Manager 再検証
```

#### データベース接続エラー
```
原因候補:
✓ セキュリティグループ設定
✓ 接続文字列エラー
✓ パスワード設定ミス

解決方法:
1. セキュリティグループ確認
2. Secrets Manager 確認
3. RDS エンドポイント確認
```

## 💰 **コスト最適化**

### **推奨インスタンスサイズ**
```
開発環境:
├── RDS: db.t3.micro
├── ElastiCache: cache.t3.micro
├── ECS: 0.25 vCPU / 0.5GB RAM
└── 月額約 $50-80

本番環境:
├── RDS: db.t3.small
├── ElastiCache: cache.t3.small  
├── ECS: 1 vCPU / 2GB RAM
└── 月額約 $150-250
```

### **コスト削減のヒント**
- Reserved Instances使用（最大75%割引）
- スポットインスタンス活用（開発環境）
- 不要なログの保持期間短縮
- CloudWatch メトリクス最適化

---

**AWS マネジメントコンソールを使用すれば、視覚的で分かりやすくDifyをデプロイできます！**