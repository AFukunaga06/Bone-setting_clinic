# Contributing to AzureDify

AzureDifyプロジェクトへの貢献ありがとうございます！このガイドでは、効果的に貢献するための方法を説明します。

## 🎯 貢献の種類

以下のような貢献を歓迎しています：

- 🐛 **バグ修正**: 問題の報告や修正
- ✨ **新機能**: 新しい機能の追加や改善
- 📚 **ドキュメント**: ドキュメントの改善や翻訳
- 🔒 **セキュリティ**: セキュリティの向上
- 🧪 **テスト**: テストの追加や改善
- 🎨 **UI/UX**: ユーザーエクスペリエンスの改善

## 🚀 開始方法

### 1. 環境のセットアップ

```bash
# リポジトリのフォーク後、クローン
git clone https://github.com/YOUR_USERNAME/AzureDify.git
cd AzureDify

# 開発ブランチの作成
git checkout -b feature/your-feature-name

# 依存関係のインストール（必要に応じて）
# Docker、Azure CLI、shellcheckなど
```

### 2. 開発ガイドライン

#### コーディング規約

**Shell Scripts**
```bash
#!/bin/bash
set -euo pipefail

# 関数名: snake_case
function_name() {
    local param1="$1"
    # 処理
}

# 変数名: UPPER_CASE（環境変数）、lower_case（ローカル変数）
GLOBAL_VAR="value"
local_var="value"
```

**YAML Files**
```yaml
# インデント: 2スペース
# キー名: kebab-case
name: example-workflow
on:
  push:
    branches: [main]
```

**Markdown**
```markdown
# 見出し1
## 見出し2

- リスト項目1
- リスト項目2

```bash
# コードブロックには言語を指定
echo "Hello World"
```

#### ファイル構成規約

```
AzureDify/
├── docs/           # ドキュメント（.md）
├── config/         # 設定ファイル（.yml, .json, .env）
├── scripts/        # 実行スクリプト（.sh）
└── .github/        # GitHub関連設定
```

### 3. コミット規約

#### コミットメッセージ形式

```
<type>(<scope>): <subject>

<body>

<footer>
```

**Type**
- `feat`: 新機能
- `fix`: バグ修正
- `docs`: ドキュメント
- `style`: コードスタイル
- `refactor`: リファクタリング
- `test`: テスト
- `chore`: その他

**例**
```bash
feat(deploy): add automatic SSL certificate generation

- Let's Encrypt integration for automatic certificate generation
- Certificate renewal scheduling
- Fallback to self-signed certificates

Closes #123
```

#### ブランチ命名規約

```
<type>/<short-description>

例:
- feature/azure-monitoring
- fix/deployment-script-bug
- docs/security-guide-update
- hotfix/critical-security-patch
```

## 📋 開発フロー

### 1. Issue作成・確認

新しい機能やバグ修正を始める前に：

1. [既存のIssue](https://github.com/AFukunaga06/AzureDify/issues)を確認
2. 類似のものがなければ新しいIssueを作成
3. 適切なラベルとテンプレートを使用

### 2. 開発

```bash
# 最新のmainブランチを取得
git checkout main
git pull upstream main

# 機能ブランチを作成
git checkout -b feature/your-feature

# 開発作業
# ... コーディング ...

# テスト実行
./scripts/test.sh

# リント実行
shellcheck scripts/*.sh
yamllint config/*.yml
```

### 3. テスト

#### 必須テスト

1. **構文チェック**
   ```bash
   # Shell scripts
   shellcheck scripts/*.sh
   
   # YAML files
   yamllint config/*.yml
   
   # Docker Compose
   docker-compose -f config/docker-compose.azure.yml config
   ```

2. **セキュリティチェック**
   ```bash
   # Security scan
   ./.github/workflows/security-scan.yml
   ```

3. **統合テスト**
   ```bash
   # Deploy test (dry-run)
   bash -n scripts/deploy-azure.sh
   ```

### 4. Pull Request

#### PR作成前チェックリスト

- [ ] コードが動作することを確認
- [ ] テストが通ることを確認
- [ ] ドキュメントを更新（必要に応じて）
- [ ] セキュリティへの影響を考慮
- [ ] Breaking changeがないか確認

#### PR作成

1. **明確なタイトル**
   ```
   feat(monitoring): add real-time threat detection
   ```

2. **詳細な説明**
   ```markdown
   ## 変更の概要
   リアルタイム脅威検知機能を追加しました。
   
   ## 変更内容
   - 新しい監視スクリプトの追加
   - アラート設定の強化
   - ダッシュボードの改善
   
   ## テスト方法
   1. `./scripts/setup-monitoring.sh` を実行
   2. テスト脅威を生成
   3. アラートが正常に発火することを確認
   
   ## 関連Issue
   Closes #123
   ```

3. **適切なラベル付け**
   - `enhancement`
   - `security`
   - `documentation`
   - など

## 🔒 セキュリティガイドライン

### セキュリティに関する貢献

1. **機密情報の取り扱い**
   - パスワード、APIキーを含めない
   - `.env.example` ファイルでテンプレートを提供
   - Azure Key Vault の使用を推奨

2. **セキュリティレビュー**
   - セキュリティに関わる変更は必ずレビューを受ける
   - OWASP Top 10 を考慮
   - CIS Benchmarks に準拠

3. **脆弱性報告**
   - 重大な脆弱性は security@your-domain.com に直接報告
   - GitHub Issues は一般的な改善提案のみ

## 📚 ドキュメント

### ドキュメント更新ガイドライン

1. **技術文書**
   - 手順は明確で再現可能にする
   - コードサンプルを含める
   - エラーハンドリングを説明

2. **翻訳**
   - 日本語と英語の両方をサポート
   - 技術用語の統一
   - 文化的な配慮

3. **README更新**
   - 新機能は README に反映
   - スクリーンショットの更新
   - バージョン情報の更新

## 🧪 テストガイドライン

### テスト戦略

1. **単体テスト**
   - Shell script の構文チェック
   - 設定ファイルの妥当性確認

2. **統合テスト**
   - デプロイメントのエンドツーエンドテスト
   - Azure リソースの作成確認

3. **セキュリティテスト**
   - 脆弱性スキャン
   - ペネトレーションテスト

## 📊 パフォーマンス

### パフォーマンス考慮事項

1. **リソース効率**
   - Azure コストの最適化
   - 不要なリソースの削除

2. **実行時間**
   - デプロイメント時間の短縮
   - スクリプトの最適化

## 🎉 コミュニティ

### コミュニケーション

- **GitHub Discussions**: 一般的な議論
- **Issues**: バグ報告、機能要求
- **Pull Requests**: コードレビュー
- **Email**: セキュリティ関連

### 行動規範

1. **尊重**: すべての参加者を尊重する
2. **建設的**: 建設的なフィードバックを提供する
3. **協力的**: チームワークを重視する
4. **学習姿勢**: 学習と成長を重視する

## 🏆 貢献者の認識

### クレジット

- 重要な貢献者は README のContributors セクションに記載
- リリースノートでの言及
- 年次貢献者賞の検討

### バッジ

貢献の種類に応じてバッジを付与：
- 🥇 Major Contributor
- 🔒 Security Expert  
- 📚 Documentation Master
- 🐛 Bug Hunter

## 📝 リリースプロセス

### バージョニング

Semantic Versioning (SemVer) を使用：
- `MAJOR.MINOR.PATCH`
- `1.0.0`, `1.1.0`, `1.1.1`

### リリース手順

1. 機能凍結
2. テスト実行
3. ドキュメント更新
4. タグ作成
5. リリースノート作成

## ❓ よくある質問

### Q: 初心者でも貢献できますか？
A: はい！ドキュメントの改善、翻訳、バグ報告など、様々な方法で貢献できます。

### Q: Azure の知識が必要ですか？
A: 基本的な知識があると良いですが、学習しながら貢献することも可能です。

### Q: どのくらいの時間が必要ですか？
A: 小さな改善は数時間、大きな機能は数週間程度です。

---

## 📞 連絡先

- **一般的な質問**: [GitHub Discussions](https://github.com/AFukunaga06/AzureDify/discussions)
- **技術的な質問**: [GitHub Issues](https://github.com/AFukunaga06/AzureDify/issues)
- **セキュリティ**: security@your-domain.com

---

**ありがとうございます！あなたの貢献がAzureDifyをより良いプロジェクトにします。🚀**