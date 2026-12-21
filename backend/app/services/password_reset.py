import hashlib
import hmac
import secrets

from backend.app.core.config import settings


def generate_reset_token() -> str:
    return secrets.token_urlsafe(32)


def hash_reset_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def generate_phone_otp() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def hash_phone_otp(otp: str) -> str:
    secret = settings.password_reset_otp_secret
    if secret is None:
        raise RuntimeError("Phone password reset is not configured")
    secret_value = secret.get_secret_value()
    if len(secret_value) < 32:
        raise RuntimeError("Password reset OTP secret must be at least 32 characters")
    key = secret_value.encode("utf-8")
    return hmac.new(key, otp.encode("utf-8"), hashlib.sha256).hexdigest()


def verify_phone_otp(otp: str, expected_digest: str) -> bool:
    try:
        actual_digest = hash_phone_otp(otp)
    except RuntimeError:
        return False
    return hmac.compare_digest(actual_digest, expected_digest)
