# 🤖 AI Workspace 2025 ユーザーガイド

## 🎯 概要

**AI Workspace 2025**は、XserverVPS上でHTTPS対応のDify AIプラットフォームです。
OpenAI GPTモデルを活用したAIアプリケーションの構築・運用が可能です。

## 🌐 アクセス情報

### 現在の環境（開発モード）
```
🔒 HTTPS URL: https://localhost
📧 証明書: 自己署名（開発用）
🌍 外部IP: https://219.104.132.116
```

### 本番環境移行後
```
🔒 HTTPS URL: https://ai-workspace-2025.xvps.jp
📧 証明書: Let's Encrypt（本番用）
🔄 自動更新: 有効
```

## 🚀 初回アクセス手順

### 1. ブラウザでアクセス
```
https://localhost
```

### 2. SSL証明書警告の対処
- ブラウザで「詳細設定」をクリック
- 「安全でないサイトに移動」または「localhost に進む」をクリック
- これは開発用自己署名証明書のため安全です

### 3. Dify初期セットアップ
1. **初回アクセス時の画面**
   - 管理者アカウント作成
   - 組織名設定
   - 初期設定完了

2. **OpenAI API設定**
   - 設定 → モデルプロバイダー
   - OpenAI選択 → APIキー入力
   - 接続テスト実行

## 📱 主要機能とアクセス方法

### 🎨 アプリケーション開発
```
URL: https://localhost/apps
機能: 
- チャットボット作成
- ワークフロー設計  
- AI エージェント構築
- API公開
```

### 💾 データセット管理
```
URL: https://localhost/datasets
機能:
- ナレッジベース構築
- ドキュメントアップロード
- ベクター化処理
- 検索設定
```

### 🔧 設定・管理
```
URL: https://localhost/console
機能:
- モデル設定
- API管理
- ユーザー管理
- 使用量監視
```

### 📊 API利用
```
Base URL: https://localhost/v1/
認証: Bearer Token
利用可能:
- Chat Completions API
- Embeddings API
- Custom App API
```

## ⚙️ システム管理

### 🔍 システム状態確認
```bash
# ヘルスチェック
curl -k https://localhost/health

# 詳細テスト実行
./access-test.sh

# コンテナ状態確認
docker-compose -f docker-compose-dify-https.yml ps
```

### 📝 ログ確認
```bash
# 全サービスログ
docker-compose -f docker-compose-dify-https.yml logs -f

# 特定サービスログ
docker-compose -f docker-compose-dify-https.yml logs api
docker-compose -f docker-compose-dify-https.yml logs web
docker-compose -f docker-compose-dify-https.yml logs nginx
```

### 🔄 サービス管理
```bash
# サービス停止
docker-compose -f docker-compose-dify-https.yml down

# サービス再起動
./start-dify-https.sh

# 特定サービス再起動
docker-compose -f docker-compose-dify-https.yml restart api
```

## 🔒 セキュリティ設定

### 現在のセキュリティ機能
- ✅ HTTPS強制リダイレクト
- ✅ セキュリティヘッダー（HSTS, CSP等）
- ✅ ファイアウォール設定
- ✅ SSRF保護プロキシ
- ✅ データベース認証

### パスワード設定
```
データベース: AIWorkspace2025!
Redis: AIWorkspace2025!
Secret Key: ai-workspace-2025-[random]
```

## 🌍 本番環境への移行

### 1. DNS設定（Xserverパネル）
```
ドメイン: ai-workspace-2025.xvps.jp
Aレコード: 219.104.132.116
TTL: 3600
```

### 2. SSL証明書取得
```bash
# Let's Encrypt証明書取得
./setup-letsencrypt-enhanced.sh ai-workspace-2025.xvps.jp admin@ai-workspace-2025.xvps.jp
```

### 3. 本番設定適用
```bash
# 環境変数更新
nano /root/.env.ai-workspace

# ドメイン関連設定変更
APP_WEB_URL=https://ai-workspace-2025.xvps.jp
CONSOLE_WEB_URL=https://ai-workspace-2025.xvps.jp

# サービス再起動
./start-dify-https.sh
```

## 📈 パフォーマンス最適化

### リソース使用量目安
```
推奨スペック: 4CPU, 8GB RAM, 50GB SSD
最小スペック: 2CPU, 4GB RAM, 20GB SSD
```

### 監視項目
- CPU使用率 < 80%
- メモリ使用率 < 85%
- ディスク使用量 < 90%
- レスポンス時間 < 2秒

## 🆘 トラブルシューティング

### よくある問題と解決方法

#### 1. アクセスできない
```bash
# ファイアウォール確認
sudo ufw status

# ポート開放
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# サービス状態確認
./access-test.sh
```

#### 2. SSL証明書エラー
```bash
# 証明書再生成
./setup-ssl.sh self-signed

# サービス再起動
./start-dify-https.sh
```

#### 3. データベース接続エラー
```bash
# データベース状態確認
docker-compose -f docker-compose-dify-https.yml logs db

# データベース再起動
docker-compose -f docker-compose-dify-https.yml restart db
```

#### 4. API応答がない
```bash
# API服務確認
docker-compose -f docker-compose-dify-https.yml logs api

# API再起動
docker-compose -f docker-compose-dify-https.yml restart api worker
```

## 📞 サポート情報

### 設定ファイル場所
```
環境設定: /root/.env.ai-workspace
Nginx設定: /root/nginx/dify.conf
Docker Compose: /root/docker-compose-dify-https.yml
SSL証明書: /root/certs/
```

### 管理スクリプト
```
起動: ./start-dify-https.sh
SSL設定: ./setup-ssl.sh
Let's Encrypt: ./setup-letsencrypt-enhanced.sh
テスト: ./access-test.sh
```

### 緊急時の対応
```bash
# 全サービス停止
docker-compose -f docker-compose-dify-https.yml down

# システム再起動
sudo reboot

# 復旧後の起動
./start-dify-https.sh
```

## 🎉 使い始めの推奨手順

1. **初期設定完了確認**
   - https://localhost にアクセス
   - 管理者アカウント作成

2. **OpenAI API設定**
   - モデルプロバイダー設定
   - 接続テスト実行

3. **最初のアプリ作成**
   - チャットボットテンプレート使用
   - 動作確認

4. **本番移行準備**
   - DNS設定
   - Let's Encrypt証明書取得

---

**AI Workspace 2025**で最先端のAI開発を始めましょう！🚀