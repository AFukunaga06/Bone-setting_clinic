# 🚀 AI Workspace 2025 - クイックアクセスガイド

## 現在の状況

- ✅ HTTPS Dify環境: 構築完了
- ✅ ローカルアクセス: 利用可能
- ⚠️ 外部アクセス: セキュリティ設定要

## 📋 今すぐできること

### 1. ローカル確認（サーバー上で実行）
```bash
# ヘルスチェック
curl -k https://localhost/health

# ブラウザアクセス（サーバーにGUIがある場合）
firefox https://localhost &
```

### 2. 外部アクセス設定

#### Xserver VPS セキュリティグループ設定
```
1. Xserverパネル → VPS管理
2. セキュリティグループ → インバウンドルール
3. 追加設定:
   - プロトコル: TCP
   - ポート: 80
   - ソース: 0.0.0.0/0
   
   - プロトコル: TCP  
   - ポート: 443
   - ソース: 0.0.0.0/0
```

#### システムファイアウォール設定
```bash
# UFWを有効化してポートを開放
sudo ufw enable
sudo ufw allow 22/tcp   # SSH
sudo ufw allow 80/tcp   # HTTP
sudo ufw allow 443/tcp  # HTTPS
sudo ufw status
```

## 🌐 アクセス方法

### 設定完了後のアクセス
```
🔒 外部HTTPS: https://219.104.132.116
🔒 ローカル: https://localhost
```

### DNS設定後（将来）
```
🔒 ドメイン: https://ai-workspace-2025.xvps.jp
```

## 🎯 推奨手順

1. **今すぐ**: ローカルでDifyセットアップ開始
2. **並行作業**: Xserverパネルでセキュリティ設定
3. **完了後**: 外部からのアクセステスト

```bash
# Step 1: ローカル動作確認
curl -k https://localhost/health

# Step 2: セキュリティ設定後の外部確認  
curl -k https://219.104.132.116/health
```

どちらから始めますか？