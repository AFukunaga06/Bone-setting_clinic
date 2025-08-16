# Dify セキュリティインシデント対応手順書

## 目次
1. [インシデント分類](#インシデント分類)
2. [初期対応手順](#初期対応手順)
3. [インシデント別対応](#インシデント別対応)
4. [復旧手順](#復旧手順)
5. [事後対応](#事後対応)
6. [連絡先・エスカレーション](#連絡先エスカレーション)

## インシデント分類

### 重要度レベル
- **Critical (P1)**: サービス停止、データ漏洩、システム侵害
- **High (P2)**: 機能制限、セキュリティ脅威
- **Medium (P3)**: パフォーマンス問題、軽微な脆弱性
- **Low (P4)**: 一般的な問題、改善提案

### インシデントカテゴリー
1. **不正アクセス**: ブルートフォース攻撃、権限昇格
2. **データ侵害**: 情報漏洩、不正データアクセス
3. **サービス妨害**: DDoS攻撃、リソース枯渇
4. **マルウェア**: ウイルス感染、バックドア
5. **設定ミス**: 権限設定エラー、暗号化無効
6. **システム障害**: ハードウェア故障、ソフトウェア不具合

## 初期対応手順

### Phase 1: 検知・確認 (0-15分)
1. **アラート受信**
   ```bash
   # 監視システムからのアラート確認
   tail -f /var/log/dify/security.log
   
   # システム状態確認
   docker ps
   systemctl status nginx
   ```

2. **インシデント確認**
   ```bash
   # ログ分析
   journalctl -u docker --since "1 hour ago" | grep -i error
   
   # プロセス確認
   ps aux | grep -E "(nginx|docker|python)"
   
   # ネットワーク接続確認
   netstat -tulpn | grep LISTEN
   ```

3. **初期評価**
   - 影響範囲の特定
   - 重要度の判定
   - エスカレーション要否の判断

### Phase 2: 封じ込め (15-30分)
1. **即座の脅威遮断**
   ```bash
   # 疑わしいIPアドレスのブロック
   sudo ufw deny from SUSPICIOUS_IP
   
   # 問題のあるコンテナの停止
   docker stop CONTAINER_NAME
   
   # 不正アカウントの無効化
   # (アプリケーション内での対応)
   ```

2. **証拠保全**
   ```bash
   # システム状態のスナップショット
   ps aux > /tmp/incident_ps_$(date +%Y%m%d_%H%M%S).txt
   netstat -tulpn > /tmp/incident_netstat_$(date +%Y%m%d_%H%M%S).txt
   
   # ログの保存
   cp /var/log/dify/security.log /tmp/incident_security_$(date +%Y%m%d_%H%M%S).log
   
   # メモリダンプ（必要時）
   # gcore -o /tmp/incident_dump PID
   ```

### Phase 3: 分析・調査 (30分-2時間)
1. **詳細分析**
   ```bash
   # ログ分析クエリ実行
   python3 /home/azureuser/threat_detection.py --analyze
   
   # ファイル整合性チェック
   find /app -name "*.py" -exec sha256sum {} \; > /tmp/file_hashes.txt
   ```

2. **影響範囲調査**
   - アクセスされたデータの特定
   - 影響を受けたユーザーの特定
   - システムの改ざん有無の確認

## インシデント別対応

### 1. ブルートフォース攻撃

#### 検知サイン
- 短時間での大量ログイン失敗
- 特定IPからの連続アクセス
- 辞書攻撃パターンの検出

#### 対応手順
```bash
# 1. 攻撃元IPの特定
grep "login_failure" /var/log/dify/security.log | \
  grep $(date +%Y-%m-%d) | \
  cut -d'"' -f4 | sort | uniq -c | sort -nr

# 2. IPアドレスのブロック
for ip in $(cat suspicious_ips.txt); do
  sudo ufw deny from $ip
done

# 3. レート制限の強化
# nginx設定の更新（rate limit を厳格化）

# 4. アカウントロックアウトの実装
# アプリケーション側での対応
```

### 2. データ漏洩インシデント

#### 検知サイン
- 大量データのダウンロード
- 異常なAPIアクセスパターン
- 権限外のデータアクセス

#### 対応手順
```bash
# 1. 即座のアクセス遮断
docker exec -it dify-api python -c "
from models.account import Account
user = Account.query.filter_by(email='suspicious@email.com').first()
if user:
    user.status = 'disabled'
    db.session.commit()
"

# 2. データアクセスログの分析
grep "data_access" /var/log/dify/security.log | \
  grep $(date +%Y-%m-%d) | \
  jq '.details.endpoint' | sort | uniq -c

# 3. 影響データの特定
# データベースクエリでアクセス履歴を確認

# 4. 関係者への通知
# 影響を受けた可能性のあるユーザーへの連絡
```

### 3. DDoS攻撃

#### 検知サイン
- 異常なトラフィック増加
- レスポンス時間の大幅な悪化
- リソース使用率の急激な上昇

#### 対応手順
```bash
# 1. トラフィック分析
sudo netstat -ntu | awk '{print $5}' | cut -d: -f1 | sort | uniq -c | sort -nr | head -20

# 2. 緊急レート制限の適用
sudo nginx -s reload  # 事前に設定した緊急制限設定を適用

# 3. Azure DDoS Protection の確認
az network ddos-protection show --resource-group dify-production-rg

# 4. CDN/WAFの有効化
# Azure Front Door や Cloudflare の設定

# 5. リソースのスケールアップ（一時的）
az vm resize --resource-group dify-production-rg --name dify-vm --size Standard_D8s_v3
```

### 4. マルウェア感染

#### 検知サイン
- 未知のプロセスの実行
- 異常なネットワーク接続
- ファイルの不正な変更

#### 対応手順
```bash
# 1. 感染システムの隔離
# ネットワークからの隔離（必要時）
sudo ufw deny out on eth0

# 2. マルウェアスキャン
sudo clamscan -r /app --log=/tmp/malware_scan.log

# 3. 不正ファイルの除去
# 検出されたファイルの隔離・除去

# 4. システムの完全性チェック
sudo rkhunter --check --report-warnings-only

# 5. 復旧とパッチ適用
# クリーンなバックアップからの復旧
```

## 復旧手順

### 1. システム復旧
```bash
# バックアップからの復旧
restore_from_backup.sh $(date -d "1 day ago" +%Y%m%d)

# サービスの段階的復旧
docker-compose -f docker-compose.azure-secure.yml down
docker-compose -f docker-compose.azure-secure.yml up -d db redis
sleep 30
docker-compose -f docker-compose.azure-secure.yml up -d api worker
sleep 30
docker-compose -f docker-compose.azure-secure.yml up -d web nginx
```

### 2. データ整合性確認
```bash
# データベースの整合性チェック
docker exec -it dify-db psql -U dify -d dify -c "
SELECT table_name, 
       pg_size_pretty(pg_total_relation_size(table_name)) as size
FROM information_schema.tables 
WHERE table_schema = 'public';"

# アプリケーションデータの検証
python3 data_integrity_check.py
```

### 3. セキュリティ強化
```bash
# パスワードの一括リセット
python3 password_reset_all.py

# API キーのローテーション
python3 api_key_rotation.py

# SSL証明書の更新
sudo certbot renew

# セキュリティ設定の再確認
python3 security_audit.py
```

## 事後対応

### 1. インシデントレポート作成
```markdown
# インシデント報告書

## 基本情報
- インシデントID: INC-YYYYMMDD-001
- 発生日時: YYYY-MM-DD HH:MM:SS
- 検知日時: YYYY-MM-DD HH:MM:SS
- 重要度: Critical/High/Medium/Low
- カテゴリー: 不正アクセス/データ侵害/他

## インシデント概要
- 何が起こったか
- 影響範囲
- 原因

## 対応履歴
- 実施した対応
- 対応時刻
- 対応者

## 根本原因分析
- 直接原因
- 根本原因
- 再発防止策

## 改善提案
- セキュリティ対策の強化
- 監視の改善
- 手順の見直し
```

### 2. 再発防止策の実装
- セキュリティ設定の見直し
- 監視ルールの強化
- 従業員教育の実施
- システムの脆弱性対策

### 3. 法的対応（データ漏洩時）
- 個人情報保護委員会への報告
- 影響を受けたユーザーへの通知
- 法務部門との連携

## 連絡先・エスカレーション

### 緊急連絡先
- **セキュリティ責任者**: security-manager@your-domain.com
- **システム管理者**: sysadmin@your-domain.com
- **経営陣**: ceo@your-domain.com
- **法務部門**: legal@your-domain.com

### エスカレーション基準
1. **P1 (Critical)**: 即座に経営陣に報告
2. **P2 (High)**: 2時間以内にセキュリティ責任者に報告
3. **P3 (Medium)**: 24時間以内に報告
4. **P4 (Low)**: 週次レポートで報告

### 外部機関連絡先
- **JPCERT/CC**: https://www.jpcert.or.jp/
- **IPA**: https://www.ipa.go.jp/
- **警察庁サイバー犯罪対策**: https://www.npa.go.jp/cyber/

## 定期的な訓練

### インシデント対応訓練
- 月1回のシミュレーション訓練
- 年1回の大規模演習
- 新入社員向けの教育プログラム

### 訓練シナリオ例
1. **ランサムウェア攻撃シミュレーション**
2. **内部不正アクセス対応**
3. **大規模DDoS攻撃対応**
4. **データベース侵害対応**

---

**注意**: この手順書は定期的に見直し、最新の脅威に対応するよう更新してください。