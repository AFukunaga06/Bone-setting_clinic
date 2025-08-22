# AWS リージョン互換性ガイド

## 🌍 Dify AWS デプロイメント - リージョン対応状況

### ✅ **推奨リージョン（全機能利用可能）**

```bash
# 北米
us-east-1      # バージニア北部（最も完全）
us-west-2      # オレゴン
us-west-1      # 北カリフォルニア

# ヨーロッパ  
eu-west-1      # アイルランド
eu-central-1   # フランクフルト
eu-north-1     # ストックホルム

# アジア太平洋
ap-northeast-1 # 東京
ap-southeast-1 # シンガポール
ap-southeast-2 # シドニー
ap-south-1     # ムンバイ
```

### ⚠️ **制限があるリージョン**

```bash
# 新しいリージョン（一部機能制限）
ap-southeast-3 # ジャカルタ - GuardDuty未対応
me-central-1   # UAE - 一部AI服務未対応  
af-south-1     # ケープタウン - Certificate Manager制限
eu-south-1     # ミラノ - 一部監視機能制限
```

### ❌ **利用不可リージョン**

```bash
# 中国本土（特別ライセンス必要）
cn-north-1     # 北京
cn-northwest-1 # 寧夏

# 政府専用
us-gov-east-1  # 政府東部
us-gov-west-1  # 政府西部
```

## 🔧 **サービス別対応状況**

### **コア機能**
| サービス | 全リージョン | 制限あり | 備考 |
|---------|-------------|----------|------|
| EC2 | ✅ | - | 全リージョン対応 |
| ECS | ✅ | - | 全リージョン対応 |
| RDS PostgreSQL | ✅ | - | 全リージョン対応 |
| ElastiCache Redis | ✅ | - | 全リージョン対応 |
| S3 | ✅ | - | 全リージョン対応 |
| VPC | ✅ | - | 全リージョン対応 |

### **セキュリティ機能**
| サービス | 対応リージョン | 未対応 | 備考 |
|---------|---------------|--------|------|
| Certificate Manager | ほぼ全域 | 中国 | SSL証明書管理 |
| WAF v2 | ほぼ全域 | 一部新リージョン | Web防火墙 |
| GuardDuty | 主要リージョン | ap-southeast-3等 | 脅威検出 |
| Config | ほぼ全域 | 政府リージョン除く | 設定監視 |
| CloudTrail | ✅ | - | API監査ログ |

### **監視・ログ**
| サービス | 対応リージョン | 制限 | 代替案 |
|---------|---------------|------|--------|
| CloudWatch | ✅ | - | 全リージョン対応 |
| X-Ray | 主要リージョン | 一部新リージョン | アプリケーション監視 |
| CloudWatch Logs | ✅ | - | ログ集約 |

### **AI・機械学習**
| サービス | 対応リージョン | 制限 | 影響 |
|---------|---------------|------|------|
| Bedrock | 限定リージョン | 多数 | Difyの一部AI機能 |
| SageMaker | 主要リージョン | 新リージョン | カスタムモデル |
| Comprehend | 限定リージョン | 多数 | 自然言語処理 |

## 🔍 **リージョン選択の指針**

### **1. 距離・レイテンシ重視**
```bash
# 日本向け
ap-northeast-1  # 東京（推奨）

# 東南アジア向け  
ap-southeast-1  # シンガポール（推奨）

# 中国向け（特別対応必要）
ap-northeast-1  # 東京経由
```

### **2. コスト重視**
```bash
# 最安価
us-east-1      # バージニア北部

# 中程度
us-west-2      # オレゴン
eu-west-1      # アイルランド
```

### **3. コンプライアンス重視**
```bash
# EU GDPR対応
eu-west-1      # アイルランド
eu-central-1   # ドイツ

# 日本の法規制対応  
ap-northeast-1 # 東京
```

## 🚀 **リージョン別デプロイメント方法**

### **標準リージョン**
```bash
./scripts/deploy-aws.sh --region us-east-1 --domain your-domain.com
```

### **制限リージョン対応**
```bash
# GuardDuty無効でデプロイ
./scripts/aws-security-hardening.sh --skip-guardduty --region ap-southeast-3

# WAF無効でデプロイ  
./scripts/aws-security-hardening.sh --skip-waf --region af-south-1
```

### **中国リージョン特別対応**
```bash
# 中国向けは特別設定が必要
export AWS_REGION=cn-north-1
export USE_CHINA_MIRRORS=true
./scripts/deploy-aws-china.sh --region cn-north-1
```

## ⚡ **パフォーマンス比較**

### **レイテンシ（東京からの応答時間）**
```bash
ap-northeast-1  # 5-15ms   (東京)
ap-southeast-1  # 60-80ms  (シンガポール)  
us-west-2       # 120-150ms (オレゴン)
us-east-1       # 150-180ms (バージニア)
eu-west-1       # 200-250ms (アイルランド)
```

### **コスト比較（基準：us-east-1 = 1.0）**
```bash
us-east-1       # 1.0x (基準)
us-west-2       # 1.0x
eu-west-1       # 1.1x
ap-northeast-1  # 1.15x (東京)
ap-southeast-1  # 1.1x
ap-south-1      # 1.0x (ムンバイ)
```

## 🔧 **制限回避方法**

### **1. 機能代替**
```bash
# GuardDuty未対応 → CloudTrail + Lambda
# WAF未対応 → Nginx rate limiting
# X-Ray未対応 → Jaeger tracing
```

### **2. 複数リージョン活用**
```bash
# メインアプリ：制限リージョン
# 監視・ログ：対応リージョン
# SSL証明書：グローバル
```

### **3. サードパーティ代替**
```bash
# AWS GuardDuty → Datadog Security
# AWS X-Ray → New Relic APM  
# AWS WAF → Cloudflare Security
```

## 📋 **デプロイ前チェックリスト**

### **必須確認項目**
```bash
✅ 対象リージョンでECS利用可能か？
✅ RDS PostgreSQL 15+対応か？  
✅ Certificate Manager利用可能か？
✅ 必要なAZが2つ以上あるか？
✅ 法規制・コンプライアンス要件満たすか？
```

### **オプション確認項目**  
```bash
⚠️ GuardDuty対応か？
⚠️ WAF v2対応か？
⚠️ X-Ray対応か？
⚠️ Bedrock等AI服務対応か？
⚠️ 想定コスト範囲内か？
```

## 🛠️ **自動リージョン検証スクリプト**

```bash
#!/bin/bash
# リージョン互換性チェック
./scripts/check-region-compatibility.sh --region ap-southeast-3

# 出力例：
# ✅ EC2: Available
# ✅ RDS: Available  
# ⚠️ GuardDuty: Not Available
# ✅ Certificate Manager: Available
# ❌ Bedrock: Not Available
```

---

**推奨**: 本番環境では **us-east-1**, **ap-northeast-1**, **eu-west-1** のいずれかを選択することを強く推奨します。