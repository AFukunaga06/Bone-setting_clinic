# Dify セキュリティ強化チェックリスト

## 1. 認証とアクセス制御

### 基本設定
- [ ] デフォルトパスワードの変更
  - PostgreSQL: `POSTGRES_PASSWORD`
  - Redis: `REDIS_PASSWORD`
  - Weaviate API Key: `WEAVIATE_AUTHENTICATION_APIKEY_ALLOWED_KEYS`
  - Sandbox API Key: `SANDBOX_API_KEY`

### 強力な認証
- [ ] SECRET_KEY の強力なキーへの変更
- [ ] API キーの定期的なローテーション
- [ ] アクセストークンの有効期限設定
  - `ACCESS_TOKEN_EXPIRE_MINUTES=60`
  - `REFRESH_TOKEN_EXPIRE_DAYS=30`

## 2. ネットワークセキュリティ

### CORS設定
- [ ] CORS設定の制限
  - `WEB_API_CORS_ALLOW_ORIGINS` を特定ドメインに制限
  - `CONSOLE_CORS_ALLOW_ORIGINS` を管理ドメインに制限

### HTTPS設定
- [ ] NGINX での HTTPS 有効化
  - `NGINX_HTTPS_ENABLED=true`
  - SSL証明書の設定
  - `NGINX_SSL_PROTOCOLS=TLSv1.2 TLSv1.3`

### SSRF保護
- [ ] SSRF Proxy の適切な設定
- [ ] 内部ネットワークへのアクセス制御

## 3. データベースセキュリティ

### PostgreSQL
- [ ] 強力なパスワード設定
- [ ] 接続数制限: `POSTGRES_MAX_CONNECTIONS`
- [ ] SSL接続の有効化
- [ ] データベースアクセスの監査ログ

### Redis
- [ ] パスワード認証の有効化
- [ ] SSL/TLS接続の設定
- [ ] 不要なコマンドの無効化

## 4. ファイルセキュリティ

### アップロード制限
- [ ] ファイルサイズ制限
  - `UPLOAD_FILE_SIZE_LIMIT=15`
  - `UPLOAD_FILE_BATCH_LIMIT=5`
  - `UPLOAD_IMAGE_FILE_SIZE_LIMIT=10`

### ストレージセキュリティ
- [ ] Azure Blob Storage でのアクセス制御
- [ ] ファイルタイプの制限
- [ ] ウイルススキャンの実装

## 5. API セキュリティ

### レート制限
- [ ] API レート制限の設定
- [ ] 並列リクエスト制限: `APP_MAX_ACTIVE_REQUESTS`
- [ ] 実行時間制限: `APP_MAX_EXECUTION_TIME`

### 入力検証
- [ ] 入力データの検証とサニタイゼーション
- [ ] SQLインジェクション対策
- [ ] XSS対策

## 6. ログとモニタリング

### ログ設定
- [ ] セキュリティイベントのログ記録
- [ ] ログレベルの適切な設定: `LOG_LEVEL=INFO`
- [ ] ログファイルのローテーション設定

### 監視
- [ ] 異常なアクセスパターンの検出
- [ ] 失敗したログイン試行の監視
- [ ] リソース使用量の監視

## 7. 暗号化

### 通信暗号化
- [ ] HTTPS の強制
- [ ] 内部通信の暗号化
- [ ] データベース接続の暗号化

### データ暗号化
- [ ] 機密データの暗号化
- [ ] 暗号化キーの適切な管理
- [ ] バックアップデータの暗号化

## 8. 運用セキュリティ

### 定期的な更新
- [ ] Dify の最新版への更新
- [ ] 依存関係のセキュリティアップデート
- [ ] OS とミドルウェアのパッチ適用

### バックアップとリカバリ
- [ ] 定期的なデータバックアップ
- [ ] バックアップの暗号化
- [ ] リカバリ手順のテスト

## 9. Azure 固有のセキュリティ

### Azure セキュリティ機能
- [ ] Azure Security Center の利用
- [ ] Azure Key Vault での秘密情報管理
- [ ] Azure Monitor でのログ収集
- [ ] Network Security Groups (NSG) の設定

### アクセス制御
- [ ] Azure Active Directory の統合
- [ ] Role-Based Access Control (RBAC) の設定
- [ ] Multi-Factor Authentication (MFA) の有効化

## 10. セキュリティテスト

### 脆弱性スキャン
- [ ] 定期的な脆弱性スキャン
- [ ] ペネトレーションテストの実施
- [ ] コードセキュリティレビュー

### セキュリティ監査
- [ ] アクセスログの定期確認
- [ ] 権限の定期見直し
- [ ] セキュリティポリシーの遵守確認