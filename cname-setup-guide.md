# AWS Dify デプロイメント - CNAMEレコード設定ガイド

## 前提条件

デプロイメントスクリプト実行後、以下の情報が取得できます：

```bash
# デプロイメント実行
./scripts/deploy-aws.sh --domain your-domain.com

# ALB DNS名を確認
aws elbv2 describe-load-balancers --query 'LoadBalancers[].DNSName' --output text
```

## 必要なCNAMEレコード

### 1. メインドメイン
```
タイプ: CNAME
名前: your-domain.com
値: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
TTL: 300
```

### 2. APIサブドメイン  
```
タイプ: CNAME
名前: api.your-domain.com
値: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
TTL: 300
```

### 3. 管理コンソールサブドメイン
```
タイプ: CNAME
名前: admin.your-domain.com
値: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
TTL: 300
```

## DNS設定手順

### Route 53を使用する場合：

```bash
# 1. ホストゾーン取得
HOSTED_ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name your-domain.com --query 'HostedZones[0].Id' --output text)

# 2. ALB DNS名取得
ALB_DNS=$(aws elbv2 describe-load-balancers --names dify-secure-alb --query 'LoadBalancers[0].DNSName' --output text)

# 3. CNAMEレコード作成
cat > dns-records.json << EOF
{
  "Comment": "Dify ALB DNS records",
  "Changes": [
    {
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "your-domain.com",
        "Type": "CNAME",
        "TTL": 300,
        "ResourceRecords": [{"Value": "$ALB_DNS"}]
      }
    },
    {
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "api.your-domain.com",
        "Type": "CNAME",
        "TTL": 300,
        "ResourceRecords": [{"Value": "$ALB_DNS"}]
      }
    },
    {
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "admin.your-domain.com",
        "Type": "CNAME",
        "TTL": 300,
        "ResourceRecords": [{"Value": "$ALB_DNS"}]
      }
    }
  ]
}
EOF

# 4. レコード適用
aws route53 change-resource-record-sets --hosted-zone-id $HOSTED_ZONE_ID --change-batch file://dns-records.json
```

### 外部DNSプロバイダーを使用する場合：

#### Cloudflare
```
名前: your-domain.com
タイプ: CNAME
内容: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
プロキシ状態: DNSのみ（グレークラウド）
TTL: Auto
```

#### Google Domains / Cloud DNS
```
DNS名: your-domain.com
タイプ: CNAME
データ: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
TTL: 300
```

#### GoDaddy
```
タイプ: CNAME
名前: @ (ルートドメインの場合)
値: your-alb-xxxxxxxx.us-east-1.elb.amazonaws.com
TTL: 600秒
```

## SSL証明書検証用CNAMEレコード

ACM証明書のDNS検証の場合、追加のCNAMEレコードが必要です：

```bash
# 証明書検証レコード確認
aws acm describe-certificate --certificate-arn $ACM_CERTIFICATE_ARN \
  --query 'Certificate.DomainValidationOptions[].ResourceRecord'
```

出力例：
```json
[
  {
    "Name": "_amazonses.your-domain.com",
    "Type": "CNAME", 
    "Value": "_amazonses.abcdef123456.acm-validations.aws."
  }
]
```

このCNAMEレコードをDNSに追加してください。

## 設定確認

### 1. DNS伝播確認
```bash
# CNAMEレコード確認
dig your-domain.com CNAME
dig api.your-domain.com CNAME
dig admin.your-domain.com CNAME

# または
nslookup your-domain.com
nslookup api.your-domain.com
nslookup admin.your-domain.com
```

### 2. SSL証明書検証確認
```bash
# 証明書ステータス確認
aws acm describe-certificate --certificate-arn $ACM_CERTIFICATE_ARN \
  --query 'Certificate.Status' --output text
```

### 3. アクセス確認
```bash
# HTTPSアクセステスト
curl -I https://your-domain.com
curl -I https://api.your-domain.com
curl -I https://admin.your-domain.com
```

## トラブルシューティング

### DNS伝播が遅い場合
- TTLを300秒以下に設定
- DNS伝播は最大48時間かかる場合があります
- オンラインDNSチェッカーで確認：https://whatsmydns.net/

### SSL証明書が発行されない場合
- DNS検証用CNAMEレコードが正しく設定されているか確認
- 証明書リクエストから24時間以内にDNS検証を完了させる

### ルートドメインでCNAMEが設定できない場合
- 一部のDNSプロバイダーではルートドメインにCNAMEを設定できません
- その場合は、Aレコードを使用してALBのIPアドレスを指定
- ただし、ALBのIPアドレスは変更される可能性があるため、Route 53のAliasレコード使用を推奨

### Route 53 Aliasレコード（推奨）
```bash
# Aliasレコード作成（推奨）
cat > alias-records.json << EOF
{
  "Comment": "Dify ALB Alias records",  
  "Changes": [
    {
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "your-domain.com",
        "Type": "A",
        "AliasTarget": {
          "DNSName": "$ALB_DNS",
          "EvaluateTargetHealth": true,
          "HostedZoneId": "Z35SXDOTRQ7X7K"
        }
      }
    }
  ]
}
EOF
```

## 完了確認

すべての設定が完了したら：
1. DNS伝播完了（dig/nslookupで確認）
2. SSL証明書発行完了（ACMで確認）
3. HTTPS アクセス成功
4. Dify アプリケーション正常動作

これらを確認してからサービス公開してください。