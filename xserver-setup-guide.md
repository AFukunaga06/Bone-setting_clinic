# XserverでのDify HTTPS設定ガイド

## 🔧 Xserver設定手順

### 1. ドメイン・DNS設定

#### Xserverでドメインを管理している場合
1. **Xserverパネルにログイン**
2. **ドメイン** → **DNS設定**
3. **DNSレコード追加**で以下を設定：

```
種別: A
ホスト名: @ (または空白)
内容: [VPSサーバーのIPアドレス]
優先度: (空白)
```

サブドメイン使用時：
```
種別: A  
ホスト名: www
内容: [VPSサーバーのIPアドレス]
優先度: (空白)
```

#### 他社ドメインの場合
1. **ドメイン管理会社のパネル**で以下に変更：
   - プライマリDNS: ns1.xserver.jp
   - セカンダリDNS: ns2.xserver.jp
   - ns3.xserver.jp も設定（推奨）

2. **Xserverパネル** → **ドメイン設定**
3. **ドメイン設定追加**でドメインを追加

### 2. VPS・専用サーバー設定

#### Xserver VPS使用時
```bash
# サーバーIPアドレス確認
curl ifconfig.me

# ファイアウォール設定
sudo ufw allow 22/tcp   # SSH
sudo ufw allow 80/tcp   # HTTP
sudo ufw allow 443/tcp  # HTTPS  
sudo ufw enable
```

#### 他社VPS使用時
Xserverはドメイン管理のみ、VPSは他社サービスを利用

### 3. SSL証明書取得

#### 自動設定スクリプト使用
```bash
# ドメインとメールアドレスを指定
./setup-letsencrypt-enhanced.sh yourdomain.com admin@yourdomain.com

# 例：
./setup-letsencrypt-enhanced.sh mysite.xsrv.jp contact@mysite.com
```

#### 手動設定の場合
```bash
# Certbotインストール
sudo apt update
sudo apt install certbot

# 証明書取得
sudo certbot certonly --standalone \
  -d yourdomain.com \
  --email admin@yourdomain.com \
  --agree-tos
```

### 4. Dify起動

```bash
# HTTPS版Dify起動
./start-dify-https.sh

# アクセス確認
curl -k https://yourdomain.com/health
```

## 📋 Xserverでの一般的なドメイン例

### 無料サブドメイン（Xserver契約時）
- `username.xsrv.jp`
- `username.wp.xdomain.jp`

### 独自ドメイン
- `yourdomain.com`
- `www.yourdomain.com`
- `api.yourdomain.com`

## 🔍 設定確認方法

### DNS伝播確認
```bash
# 自分のドメインの解決確認
dig yourdomain.com

# 複数のDNSサーバーで確認
nslookup yourdomain.com 8.8.8.8
nslookup yourdomain.com 1.1.1.1
```

### ポートアクセス確認
```bash
# 外部からのアクセステスト
telnet yourdomain.com 80
telnet yourdomain.com 443
```

## ⚙️ Xserver特有の注意点

### 1. **DNS伝播時間**
- Xserverでの設定変更は通常5-10分で反映
- 外部からは最大24-48時間かかる場合がある

### 2. **Xserver VPS使用時**
- セキュリティグループで80,443番ポートを開放
- ファイアウォール（ufw）の設定も必要

### 3. **サブドメイン制限**
- 無料サブドメイン（.xsrv.jp）はLet's Encrypt対応
- 一部制限がある場合は独自ドメインを推奨

### 4. **メール設定**
- Let's Encryptの通知用メールアドレス
- Xserverのメールアドレスも使用可能

## 🎯 推奨構成

### 開発・テスト環境
```
ドメイン: username.xsrv.jp
メール: admin@username.xsrv.jp  
SSL: Let's Encrypt（自動）
```

### 本番環境
```
ドメイン: yourdomain.com（独自ドメイン）
メール: admin@yourdomain.com
SSL: Let's Encrypt（自動更新）
CDN: Xserver CDN（オプション）
```

## 🚀 簡単セットアップコマンド

```bash
# Xserverドメインでの設定例
DOMAIN_NAME="mysite.xsrv.jp"
EMAIL="admin@mysite.xsrv.jp"

# 一括設定
./setup-letsencrypt-enhanced.sh $DOMAIN_NAME $EMAIL
```

## 📞 トラブルシューティング

### DNS設定が反映されない
1. Xserverパネルで設定確認
2. DNS伝播チェックツール使用
3. 48時間程度待機

### SSL証明書取得エラー
1. ドメイン解決確認（`dig domain.com`）
2. ポート80アクセス確認
3. ファイアウォール設定確認

### アクセスできない
1. Nginxログ確認（`docker logs dify-nginx`）
2. セキュリティグループ確認（VPS）
3. DNS設定再確認