# Dify セキュリティベストプラクティス実装ガイド

## 1. 認証とアクセス制御の実装

### Multi-Factor Authentication (MFA) の設定

```bash
# Azure AD での MFA 有効化
az ad user update \
  --id user@domain.com \
  --force-change-password-next-login true

# 条件付きアクセスポリシーの作成
az ad policy conditional-access create \
  --display-name "Dify MFA Policy" \
  --state enabled \
  --conditions '{
    "applications": {
      "includeApplications": ["all"]
    },
    "users": {
      "includeUsers": ["all"]
    }
  }' \
  --grant-controls '{
    "operator": "OR",
    "builtInControls": ["mfa"]
  }'
```

### Role-Based Access Control (RBAC) の実装

```python
# api/rbac/rbac_decorator.py
from functools import wraps
from flask import request, jsonify, g
from models.account import Account, TenantAccountRole

def require_role(required_roles):
    def decorator(f):
        @wraps(f)
        def decorated_function(*args, **kwargs):
            # トークンからユーザー情報を取得
            current_user = g.current_user
            if not current_user:
                return jsonify({'error': 'Unauthorized'}), 401
            
            # ユーザーのロールを確認
            user_roles = TenantAccountRole.query.filter_by(
                account_id=current_user.id
            ).all()
            
            user_role_names = [role.role for role in user_roles]
            
            # 必要なロールを持っているかチェック
            if not any(role in required_roles for role in user_role_names):
                return jsonify({'error': 'Insufficient permissions'}), 403
            
            return f(*args, **kwargs)
        return decorated_function
    return decorator

# 使用例
from rbac.rbac_decorator import require_role

@require_role(['admin', 'editor'])
def admin_endpoint():
    pass
```

### API キーの安全な管理

```python
# api/services/api_key_service.py
import secrets
import hashlib
from datetime import datetime, timedelta
from models.api_token import ApiToken

class ApiKeyService:
    @staticmethod
    def generate_api_key():
        """強力なAPIキーの生成"""
        key = secrets.token_urlsafe(32)
        return f"dify-{key}"
    
    @staticmethod
    def hash_api_key(api_key: str) -> str:
        """APIキーのハッシュ化"""
        return hashlib.sha256(api_key.encode()).hexdigest()
    
    @staticmethod
    def create_api_token(account_id: str, name: str, expires_days: int = 90):
        """期限付きAPIトークンの作成"""
        api_key = ApiKeyService.generate_api_key()
        hashed_key = ApiKeyService.hash_api_key(api_key)
        
        expires_at = datetime.utcnow() + timedelta(days=expires_days)
        
        token = ApiToken(
            account_id=account_id,
            name=name,
            token=hashed_key,
            expires_at=expires_at
        )
        
        return api_key, token
    
    @staticmethod
    def rotate_api_key(token_id: str):
        """APIキーのローテーション"""
        token = ApiToken.query.get(token_id)
        if not token:
            raise ValueError("Token not found")
        
        new_key = ApiKeyService.generate_api_key()
        token.token = ApiKeyService.hash_api_key(new_key)
        token.updated_at = datetime.utcnow()
        
        return new_key
```

## 2. 入力検証とサニタイゼーション

### 入力検証システム

```python
# api/validators/input_validator.py
import re
from typing import Any, Dict, List
from marshmallow import Schema, fields, validate, ValidationError

class SecureInputValidator:
    @staticmethod
    def validate_sql_injection(value: str) -> bool:
        """SQLインジェクション攻撃のチェック"""
        dangerous_patterns = [
            r"(\b(SELECT|INSERT|UPDATE|DELETE|DROP|CREATE|ALTER)\b)",
            r"(--|/\*|\*/|;)",
            r"(\b(UNION|OR|AND)\b.*\b(SELECT)\b)",
            r"(\b(exec|execute|sp_)\b)"
        ]
        
        for pattern in dangerous_patterns:
            if re.search(pattern, value, re.IGNORECASE):
                return False
        return True
    
    @staticmethod
    def validate_xss(value: str) -> bool:
        """XSS攻撃のチェック"""
        dangerous_patterns = [
            r"<script[^>]*>.*?</script>",
            r"javascript:",
            r"on\w+\s*=",
            r"<iframe[^>]*>.*?</iframe>",
            r"<object[^>]*>.*?</object>"
        ]
        
        for pattern in dangerous_patterns:
            if re.search(pattern, value, re.IGNORECASE):
                return False
        return True
    
    @staticmethod
    def sanitize_input(value: str) -> str:
        """入力のサニタイゼーション"""
        # HTMLエンティティのエスケープ
        value = value.replace("&", "&amp;")
        value = value.replace("<", "&lt;")
        value = value.replace(">", "&gt;")
        value = value.replace('"', "&quot;")
        value = value.replace("'", "&#x27;")
        
        return value

class AppCreateSchema(Schema):
    name = fields.Str(
        required=True,
        validate=[
            validate.Length(min=1, max=255),
            lambda x: SecureInputValidator.validate_sql_injection(x),
            lambda x: SecureInputValidator.validate_xss(x)
        ]
    )
    description = fields.Str(
        validate=[
            validate.Length(max=2048),
            lambda x: SecureInputValidator.validate_xss(x)
        ]
    )
```

### ファイルアップロードセキュリティ

```python
# api/services/file_security_service.py
import magic
import hashlib
from pathlib import Path
from typing import List, Tuple

class FileSecurityService:
    ALLOWED_MIME_TYPES = {
        'image/jpeg', 'image/png', 'image/gif', 'image/webp',
        'application/pdf', 'text/plain', 'text/csv',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    }
    
    MAX_FILE_SIZE = 10 * 1024 * 1024  # 10MB
    
    @staticmethod
    def validate_file(file_content: bytes, filename: str) -> Tuple[bool, str]:
        """ファイルの安全性検証"""
        # ファイルサイズチェック
        if len(file_content) > FileSecurityService.MAX_FILE_SIZE:
            return False, "File size exceeds limit"
        
        # MIMEタイプチェック
        mime_type = magic.from_buffer(file_content, mime=True)
        if mime_type not in FileSecurityService.ALLOWED_MIME_TYPES:
            return False, f"File type {mime_type} not allowed"
        
        # ファイル拡張子とMIMEタイプの整合性チェック
        extension = Path(filename).suffix.lower()
        if not FileSecurityService._validate_extension_mime(extension, mime_type):
            return False, "File extension and MIME type mismatch"
        
        # マルウェアスキャン（仮想実装）
        if FileSecurityService._scan_malware(file_content):
            return False, "Malware detected"
        
        return True, "File is safe"
    
    @staticmethod
    def _validate_extension_mime(extension: str, mime_type: str) -> bool:
        """拡張子とMIMEタイプの整合性チェック"""
        valid_combinations = {
            '.jpg': 'image/jpeg',
            '.jpeg': 'image/jpeg',
            '.png': 'image/png',
            '.gif': 'image/gif',
            '.pdf': 'application/pdf',
            '.txt': 'text/plain',
            '.csv': 'text/csv'
        }
        
        return valid_combinations.get(extension) == mime_type
    
    @staticmethod
    def _scan_malware(file_content: bytes) -> bool:
        """マルウェアスキャン（実装例）"""
        # 実際の実装ではClamAVなどを使用
        suspicious_patterns = [
            b'<?php',
            b'<script',
            b'eval(',
            b'exec(',
            b'system('
        ]
        
        for pattern in suspicious_patterns:
            if pattern in file_content:
                return True
        
        return False
    
    @staticmethod
    def generate_secure_filename(original_filename: str) -> str:
        """安全なファイル名の生成"""
        # ハッシュベースの安全なファイル名
        hash_object = hashlib.sha256(original_filename.encode())
        hex_dig = hash_object.hexdigest()[:16]
        
        extension = Path(original_filename).suffix
        return f"{hex_dig}{extension}"
```

## 3. セキュリティ監視とログ

### セキュリティイベントログ

```python
# api/security/security_logger.py
import json
import logging
from datetime import datetime
from typing import Dict, Any
from enum import Enum

class SecurityEventType(Enum):
    LOGIN_SUCCESS = "login_success"
    LOGIN_FAILURE = "login_failure"
    PERMISSION_DENIED = "permission_denied"
    SUSPICIOUS_ACTIVITY = "suspicious_activity"
    DATA_ACCESS = "data_access"
    API_ABUSE = "api_abuse"

class SecurityLogger:
    def __init__(self):
        self.logger = logging.getLogger('security')
        handler = logging.FileHandler('/app/logs/security.log')
        formatter = logging.Formatter('%(asctime)s - %(levelname)s - %(message)s')
        handler.setFormatter(formatter)
        self.logger.addHandler(handler)
        self.logger.setLevel(logging.INFO)
    
    def log_security_event(
        self,
        event_type: SecurityEventType,
        user_id: str = None,
        ip_address: str = None,
        user_agent: str = None,
        details: Dict[str, Any] = None
    ):
        """セキュリティイベントのログ記録"""
        event_data = {
            'timestamp': datetime.utcnow().isoformat(),
            'event_type': event_type.value,
            'user_id': user_id,
            'ip_address': ip_address,
            'user_agent': user_agent,
            'details': details or {}
        }
        
        self.logger.info(json.dumps(event_data))
    
    def log_login_attempt(self, email: str, success: bool, ip_address: str, user_agent: str):
        """ログイン試行のログ"""
        event_type = SecurityEventType.LOGIN_SUCCESS if success else SecurityEventType.LOGIN_FAILURE
        self.log_security_event(
            event_type,
            user_id=email,
            ip_address=ip_address,
            user_agent=user_agent,
            details={'email': email}
        )
    
    def log_api_access(self, user_id: str, endpoint: str, method: str, status_code: int):
        """API アクセスのログ"""
        self.log_security_event(
            SecurityEventType.DATA_ACCESS,
            user_id=user_id,
            details={
                'endpoint': endpoint,
                'method': method,
                'status_code': status_code
            }
        )
```

### レート制限の実装

```python
# api/middleware/rate_limiter.py
import time
from typing import Dict, Tuple
from flask import request, jsonify
import redis

class RateLimiter:
    def __init__(self, redis_client: redis.Redis):
        self.redis = redis_client
    
    def is_allowed(
        self,
        identifier: str,
        limit: int,
        window: int,
        burst_limit: int = None
    ) -> Tuple[bool, Dict]:
        """レート制限チェック"""
        now = time.time()
        key = f"rate_limit:{identifier}"
        
        # 現在の時刻ウィンドウ
        window_start = int(now // window) * window
        
        # Redis パイプラインで原子性を保証
        pipe = self.redis.pipeline()
        pipe.zremrangebyscore(key, 0, now - window)
        pipe.zcard(key)
        pipe.zadd(key, {str(now): now})
        pipe.expire(key, window)
        
        results = pipe.execute()
        request_count = results[1]
        
        # バースト制限のチェック
        if burst_limit and request_count > burst_limit:
            return False, {
                'allowed': False,
                'reason': 'Burst limit exceeded',
                'retry_after': window
            }
        
        # 通常の制限チェック
        if request_count >= limit:
            return False, {
                'allowed': False,
                'reason': 'Rate limit exceeded',
                'retry_after': window
            }
        
        return True, {
            'allowed': True,
            'remaining': limit - request_count - 1
        }

def rate_limit_decorator(limit: int, window: int, per: str = 'ip'):
    """レート制限デコレータ"""
    def decorator(f):
        def decorated_function(*args, **kwargs):
            rate_limiter = RateLimiter(redis_client)
            
            # 識別子の決定
            if per == 'ip':
                identifier = request.remote_addr
            elif per == 'user':
                identifier = getattr(g, 'current_user_id', request.remote_addr)
            else:
                identifier = request.remote_addr
            
            allowed, info = rate_limiter.is_allowed(identifier, limit, window)
            
            if not allowed:
                return jsonify({
                    'error': 'Rate limit exceeded',
                    'retry_after': info.get('retry_after')
                }), 429
            
            return f(*args, **kwargs)
        return decorated_function
    return decorator
```

## 4. データ暗号化

### データベース暗号化

```python
# api/encryption/database_encryption.py
from cryptography.fernet import Fernet
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
import base64
import os

class DatabaseEncryption:
    def __init__(self, password: str):
        self.password = password.encode()
        self.salt = os.urandom(16)
        self.key = self._derive_key()
        self.cipher = Fernet(self.key)
    
    def _derive_key(self) -> bytes:
        """パスワードから暗号化キーを導出"""
        kdf = PBKDF2HMAC(
            algorithm=hashes.SHA256(),
            length=32,
            salt=self.salt,
            iterations=100000,
        )
        key = base64.urlsafe_b64encode(kdf.derive(self.password))
        return key
    
    def encrypt(self, data: str) -> str:
        """データの暗号化"""
        encrypted_data = self.cipher.encrypt(data.encode())
        # ソルトと暗号化データを結合
        return base64.urlsafe_b64encode(self.salt + encrypted_data).decode()
    
    def decrypt(self, encrypted_data: str) -> str:
        """データの復号化"""
        data = base64.urlsafe_b64decode(encrypted_data.encode())
        salt = data[:16]
        encrypted = data[16:]
        
        # キーを再導出
        kdf = PBKDF2HMAC(
            algorithm=hashes.SHA256(),
            length=32,
            salt=salt,
            iterations=100000,
        )
        key = base64.urlsafe_b64encode(kdf.derive(self.password))
        cipher = Fernet(key)
        
        decrypted_data = cipher.decrypt(encrypted)
        return decrypted_data.decode()

# モデルでの使用例
from sqlalchemy_utils import EncryptedType
from sqlalchemy_utils.types.encrypted.encrypted_type import AesEngine

class SecureDocument(db.Model):
    id = db.Column(db.String(255), primary_key=True)
    content = db.Column(EncryptedType(db.Text, os.getenv('DB_ENCRYPTION_KEY'), AesEngine, 'pkcs5'))
    created_at = db.Column(db.DateTime, default=datetime.utcnow)
```

## 5. セキュリティテスト自動化

### セキュリティテストスイート

```python
# tests/security/test_security.py
import pytest
import requests
from unittest.mock import patch

class TestSecurityFeatures:
    def test_sql_injection_protection(self, client):
        """SQLインジェクション攻撃のテスト"""
        malicious_payloads = [
            "'; DROP TABLE users; --",
            "1' OR '1'='1",
            "UNION SELECT * FROM users",
            "admin'/*",
            "' OR 1=1#"
        ]
        
        for payload in malicious_payloads:
            response = client.post('/api/apps', json={
                'name': payload,
                'description': 'test'
            })
            assert response.status_code != 200 or 'error' in response.json
    
    def test_xss_protection(self, client):
        """XSS攻撃のテスト"""
        xss_payloads = [
            "<script>alert('XSS')</script>",
            "javascript:alert('XSS')",
            "<img src=x onerror=alert('XSS')>",
            "<iframe src='javascript:alert(\"XSS\")'></iframe>"
        ]
        
        for payload in xss_payloads:
            response = client.post('/api/apps', json={
                'name': payload,
                'description': 'test'
            })
            # XSSペイロードが適切にエスケープされているかチェック
            if response.status_code == 200:
                assert payload not in response.text
    
    def test_rate_limiting(self, client):
        """レート制限のテスト"""
        # 大量のリクエストを送信
        responses = []
        for i in range(150):
            response = client.get('/api/apps')
            responses.append(response.status_code)
        
        # 一部のリクエストが429で返されることを確認
        assert 429 in responses
    
    def test_authentication_required(self, client):
        """認証が必要なエンドポイントのテスト"""
        protected_endpoints = [
            '/api/apps',
            '/api/datasets',
            '/api/conversations'
        ]
        
        for endpoint in protected_endpoints:
            response = client.get(endpoint)
            assert response.status_code == 401
    
    def test_file_upload_security(self, client):
        """ファイルアップロードセキュリティのテスト"""
        # 悪意のあるファイルタイプ
        malicious_files = [
            ('test.php', b'<?php system($_GET["cmd"]); ?>'),
            ('test.exe', b'MZ\x90\x00'),
            ('test.js', b'eval(document.cookie)')
        ]
        
        for filename, content in malicious_files:
            response = client.post('/api/files/upload', files={
                'file': (filename, content)
            })
            assert response.status_code != 200
```

### 脆弱性スキャン自動化

```bash
# scripts/security-scan.sh
#!/bin/bash

echo "Starting security scan..."

# Docker イメージの脆弱性スキャン
echo "Scanning Docker images..."
trivy image --exit-code 1 --severity HIGH,CRITICAL langgenius/dify-api:1.7.0
trivy image --exit-code 1 --severity HIGH,CRITICAL langgenius/dify-web:1.7.0

# 依存関係の脆弱性チェック
echo "Checking Python dependencies..."
cd api && safety check

echo "Checking Node.js dependencies..."
cd web && npm audit --audit-level high

# OWASP ZAP による動的スキャン
echo "Running OWASP ZAP scan..."
docker run -v $(pwd):/zap/wrk/:rw \
  -t owasp/zap2docker-stable zap-baseline.py \
  -t https://your-domain.com \
  -g gen.conf \
  -r zap_report.html

echo "Security scan completed!"
```

## 6. インシデント対応

### セキュリティインシデント検知

```python
# api/security/incident_detector.py
from typing import List, Dict
from datetime import datetime, timedelta
import json

class SecurityIncidentDetector:
    def __init__(self, redis_client, notification_service):
        self.redis = redis_client
        self.notification = notification_service
    
    def detect_brute_force(self, ip_address: str, threshold: int = 10) -> bool:
        """ブルートフォース攻撃の検知"""
        key = f"failed_logins:{ip_address}"
        failed_count = self.redis.get(key)
        
        if failed_count and int(failed_count) >= threshold:
            self._trigger_incident({
                'type': 'brute_force_attack',
                'ip_address': ip_address,
                'failed_attempts': int(failed_count),
                'timestamp': datetime.utcnow().isoformat()
            })
            return True
        
        return False
    
    def detect_data_exfiltration(self, user_id: str, data_volume: int) -> bool:
        """データ持ち出しの検知"""
        # 1時間以内の大量データアクセスを検知
        threshold = 100 * 1024 * 1024  # 100MB
        
        if data_volume > threshold:
            self._trigger_incident({
                'type': 'data_exfiltration',
                'user_id': user_id,
                'data_volume': data_volume,
                'timestamp': datetime.utcnow().isoformat()
            })
            return True
        
        return False
    
    def detect_unusual_access_pattern(self, user_id: str, ip_address: str) -> bool:
        """異常なアクセスパターンの検知"""
        # 地理的に離れた場所からの同時アクセス
        recent_ips_key = f"recent_ips:{user_id}"
        recent_ips = self.redis.smembers(recent_ips_key)
        
        # 実際の実装では地理的位置の計算が必要
        if len(recent_ips) > 1:
            self._trigger_incident({
                'type': 'unusual_access_pattern',
                'user_id': user_id,
                'ip_addresses': list(recent_ips),
                'timestamp': datetime.utcnow().isoformat()
            })
            return True
        
        return False
    
    def _trigger_incident(self, incident_data: Dict):
        """インシデントの記録と通知"""
        # インシデントをログに記録
        incident_id = f"incident_{datetime.utcnow().strftime('%Y%m%d_%H%M%S')}"
        self.redis.setex(
            f"incident:{incident_id}",
            3600 * 24 * 7,  # 7日間保持
            json.dumps(incident_data)
        )
        
        # 関係者への通知
        self.notification.send_security_alert(incident_data)
```

<function_calls>
<invoke name="TodoWrite">
<parameter name="todos">[{"id": "1", "content": "Dify\u306e\u30bb\u30ad\u30e5\u30ea\u30c6\u30a3\u8a2d\u5b9a\u306e\u5f37\u5316\uff08\u8a8d\u8a3c\u3001API \u30ad\u30fc\u7ba1\u7406\u3001\u30a2\u30af\u30bb\u30b9\u5236\u5fa1\uff09", "status": "completed"}, {"id": "2", "content": "Azure\u74b0\u5883\u3067\u306eDify\u30c7\u30d7\u30ed\u30a4\u30e1\u30f3\u30c8\u8a2d\u5b9a", "status": "completed"}, {"id": "3", "content": "\u30bb\u30ad\u30e5\u30ea\u30c6\u30a3\u30d9\u30b9\u30c8\u30d7\u30e9\u30af\u30c6\u30a3\u30b9\u306e\u5b9f\u88c5", "status": "completed"}]