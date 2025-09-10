# 🤖 ABC整体院 FAQボット - コールドスタート方式

元データがない状態でも動作し、徐々に学習していくFAQボットシステムです。

## 📋 特徴

- **①プロフィール→自動FAQ生成**: 店舗情報から基本的なFAQを自動作成
- **②不明質問収集**: 答えられない質問を記録・蓄積
- **③週次レビュー**: 1週間分の質問を見て追加入力

## 🚀 クイックスタート

```bash
# 1. 初期セットアップ
./start_faq.sh init

# 2. Web版起動（推奨）
./start_faq.sh web
# → ブラウザで http://localhost:5000 にアクセス

# または コマンドライン版
./start_faq.sh bot
```

## 📱 利用方法

### Web版（推奨）
- ブラウザでチャット形式
- きれいなUI
- スマホ対応

### コマンドライン版
```bash
# 単発質問
./start_faq.sh ask "営業時間は？"

# 不明質問を記録
./start_faq.sh collect "マッサージは何分ですか？"

# 統計表示
./start_faq.sh stats
```

## 🔄 運用フロー

1. **初期**: プロフィール情報から基本FAQ生成
2. **日常**: 不明質問が自動で蓄積される
3. **週次**: `./start_faq.sh review` で質問レビュー→FAQ追加
4. **継続**: FAQが徐々に充実していく

## 📂 ファイル構成

```
├── data/
│   ├── profile.yml          # 店舗プロフィール
│   ├── basic_faq.json       # 自動生成された基本FAQ
│   ├── custom_faq.json      # 手動追加したFAQ
│   └── unknown_questions.jsonl # 収集された不明質問
├── templates/
│   └── index.html           # Web版UI
├── faq_bot.py              # FAQボット本体
├── web_faq.py              # Webサーバー
├── generate_faq.py         # FAQ自動生成
├── collect_questions.py    # 質問収集
├── weekly_review.py        # 週次レビュー
└── start_faq.sh           # 起動スクリプト
```

## ⚙️ カスタマイズ

### 店舗情報の変更
`data/profile.yml` を編集後：
```bash
./start_faq.sh init  # FAQ再生成
```

### FAQ手動追加
```bash
./start_faq.sh review  # インタラクティブに追加
```

## 🔧 必要なもの

- Python 3.6+
- Flask, PyYAML (自動インストールされます)

## 📊 統計・管理

```bash
./start_faq.sh stats    # 統計情報
./start_faq.sh list     # 全FAQ一覧
./start_faq.sh review   # 週次レビュー
```

---

💡 **コールドスタート**: データがゼロでも即座に稼働開始！
🔄 **自己改善**: 使うほど賢くなる学習型FAQ
📱 **マルチ対応**: Web・コマンドライン両対応