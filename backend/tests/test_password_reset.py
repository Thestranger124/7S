from datetime import datetime, timedelta, timezone
from urllib.parse import parse_qs, urlparse
from uuid import uuid4

from pydantic import SecretStr

from backend.app.core.config import settings
from backend.app.core.security import hash_password
from backend.app.main import app
from backend.app.models import User, UserRole
from backend.app.models.password_reset import PasswordResetChallenge

PASSWORD = "OldPassword123!"
NEW_PASSWORD = "NewPassword123!"
PHONE = "+959123456789"
TEST_SECRET = "test-only-secret-key-for-reset-32chars"

def create_user(phone=None):
    email = f"reset-{uuid4().hex[:8]}@example.com"
    with app.state.testing_session_factory() as db:
        user = User(email=email, full_name="Password Reset Test", password_hash=hash_password(PASSWORD), role=UserRole.WORKER, is_active=True, phone_number=phone)
        db.add(user)
        db.commit()
        db.refresh(user)
        user_id = user.id
    return email, user_id


def test_email_password_reset_and_old_session_invalidation(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    email, _ = create_user()
    monkeypatch.setattr(settings, "password_reset_base_url", "https://example.test")
    delivered = {}

    def fake_email(recipient, reset_url):
        delivered.update(email=recipient, url=reset_url)
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_email", fake_email)

    login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": PASSWORD},
    )
    assert login.status_code == 200
    old_token = login.json()["access_token"]

    response = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": email},
    )
    assert response.status_code == 200
    assert delivered["email"] == email

    token = parse_qs(urlparse(delivered["url"]).query)["token"][0]
    reset = client.post(
        "/api/v1/auth/password/reset",
        json={"token": token, "new_password": NEW_PASSWORD},
    )
    assert reset.status_code == 200, reset.text

    old_session = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {old_token}"},
    )
    assert old_session.status_code == 401

    new_login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": NEW_PASSWORD},
    )
    assert new_login.status_code == 200

    reused = client.post(
        "/api/v1/auth/password/reset",
        json={"token": token, "new_password": "AnotherPassword123!"},
    )
    assert reused.status_code == 400


def test_phone_otp_password_reset_success(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    email, _ = create_user(phone=PHONE)
    monkeypatch.setattr(settings, "password_reset_otp_secret", SecretStr(TEST_SECRET))
    delivered = {}

    def fake_sms(phone_number, otp):
        delivered.update(phone=phone_number, otp=otp)
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_sms", fake_sms)

    response = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": PHONE},
    )
    assert response.status_code == 200
    assert delivered["otp"].isdigit()
    assert len(delivered["otp"]) == 6

    verified = client.post(
        "/api/v1/auth/password/verify-otp",
        json={"phone_number": PHONE, "otp": delivered["otp"]},
    )
    assert verified.status_code == 200, verified.text
    reset_token = verified.json()["reset_token"]

    reset = client.post(
        "/api/v1/auth/password/reset",
        json={"token": reset_token, "new_password": NEW_PASSWORD},
    )
    assert reset.status_code == 200, reset.text

    login = client.post(
        "/api/v1/auth/login",
        json={"identifier": email, "password": NEW_PASSWORD},
    )
    assert login.status_code == 200


def test_phone_otp_locks_after_five_wrong_attempts(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    create_user(phone=PHONE)
    monkeypatch.setattr(settings, "password_reset_otp_secret", SecretStr(TEST_SECRET))
    delivered = {}

    def fake_sms(phone_number, otp):
        delivered["otp"] = otp
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_sms", fake_sms)

    client.post("/api/v1/auth/password/forgot", json={"identifier": PHONE})

    for _ in range(5):
        response = client.post(
            "/api/v1/auth/password/verify-otp",
            json={"phone_number": PHONE, "otp": "000000" if delivered["otp"] != "000000" else "000001"},
        )
        assert response.status_code == 400

    locked = client.post(
        "/api/v1/auth/password/verify-otp",
        json={"phone_number": PHONE, "otp": delivered["otp"]},
    )
    assert locked.status_code == 400


def test_phone_otp_resend_is_blocked_during_cooldown(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    create_user(phone=PHONE)
    monkeypatch.setattr(settings, "password_reset_otp_secret", SecretStr(TEST_SECRET))
    delivered = []

    def fake_sms(phone_number, otp):
        delivered.append(otp)
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_sms", fake_sms)

    first = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": PHONE},
    )
    second = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": PHONE},
    )

    assert first.status_code == 200
    assert second.status_code == 200
    assert len(delivered) == 1


def test_phone_otp_resend_invalidates_previous_code(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    create_user(phone=PHONE)
    monkeypatch.setattr(settings, "password_reset_otp_secret", SecretStr(TEST_SECRET))
    delivered = []

    def fake_sms(phone_number, otp):
        delivered.append(otp)
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_sms", fake_sms)

    client.post("/api/v1/auth/password/forgot", json={"identifier": PHONE})
    old_otp = delivered[0]

    with app.state.testing_session_factory() as db:
        challenge = db.query(PasswordResetChallenge).filter_by(
            channel="phone"
        ).order_by(PasswordResetChallenge.created_at.desc()).first()
        challenge.created_at = datetime.now(timezone.utc) - timedelta(seconds=61)
        db.commit()

    client.post("/api/v1/auth/password/forgot", json={"identifier": PHONE})
    assert len(delivered) == 2

    old_code = client.post(
        "/api/v1/auth/password/verify-otp",
        json={"phone_number": PHONE, "otp": old_otp},
    )
    assert old_code.status_code == 400

    new_code = client.post(
        "/api/v1/auth/password/verify-otp",
        json={"phone_number": PHONE, "otp": delivered[1]},
    )
    assert new_code.status_code == 200, new_code.text


def test_expired_email_reset_token_is_rejected(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    email, _ = create_user()
    monkeypatch.setattr(
        settings, "password_reset_base_url", "https://example.com"
    )
    delivered = {}

    def fake_email(address, reset_url):
        delivered["url"] = reset_url
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_email", fake_email)

    response = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": email},
    )
    assert response.status_code == 200

    token = parse_qs(urlparse(delivered["url"]).query)["token"][0]

    with app.state.testing_session_factory() as db:
        challenge = db.query(PasswordResetChallenge).filter_by(
            channel="email"
        ).order_by(PasswordResetChallenge.created_at.desc()).first()
        challenge.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        db.commit()

    reset_response = client.post(
        "/api/v1/auth/password/reset",
        json={"token": token, "new_password": NEW_PASSWORD},
    )
    assert reset_response.status_code == 400


def test_email_resend_cooldown_and_old_token_invalidation(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    email, _ = create_user()
    monkeypatch.setattr(
        settings, "password_reset_base_url", "https://example.com"
    )
    delivered = []

    def fake_email(address, reset_url):
        delivered.append(reset_url)
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_email", fake_email)

    first = client.post(
        "/api/v1/auth/password/forgot", json={"identifier": email}
    )
    second = client.post(
        "/api/v1/auth/password/forgot", json={"identifier": email}
    )
    assert first.status_code == 200
    assert second.status_code == 200
    assert len(delivered) == 1

    old_token = parse_qs(urlparse(delivered[0]).query)["token"][0]

    with app.state.testing_session_factory() as db:
        challenge = db.query(PasswordResetChallenge).filter_by(
            channel="email"
        ).order_by(PasswordResetChallenge.created_at.desc()).first()
        challenge.created_at = datetime.now(timezone.utc) - timedelta(seconds=61)
        db.commit()

    third = client.post(
        "/api/v1/auth/password/forgot", json={"identifier": email}
    )
    assert third.status_code == 200
    assert len(delivered) == 2

    old_response = client.post(
        "/api/v1/auth/password/reset",
        json={"token": old_token, "new_password": NEW_PASSWORD},
    )
    assert old_response.status_code == 400

    new_token = parse_qs(urlparse(delivered[1]).query)["token"][0]
    new_response = client.post(
        "/api/v1/auth/password/reset",
        json={"token": new_token, "new_password": NEW_PASSWORD},
    )
    assert new_response.status_code == 200, new_response.text



def test_inactive_account_does_not_receive_email_reset(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    email, user_id = create_user()
    monkeypatch.setattr(
        settings, "password_reset_base_url", "https://example.test"
    )
    delivered = []

    def fake_email(recipient, reset_url):
        delivered.append((recipient, reset_url))
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_email", fake_email)

    with app.state.testing_session_factory() as db:
        user = db.get(User, user_id)
        user.is_active = False
        db.commit()

    response = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": email},
    )

    assert response.status_code == 200
    assert delivered == []

    with app.state.testing_session_factory() as db:
        challenges = db.query(PasswordResetChallenge).filter_by(
            user_id=user_id, channel="email"
        ).all()
        assert challenges == []


def test_inactive_account_does_not_receive_phone_reset_otp(client, monkeypatch):
    from backend.app.api import password_reset as reset_api

    _, user_id = create_user(phone=PHONE)
    monkeypatch.setattr(
        settings, "password_reset_otp_secret", SecretStr(TEST_SECRET)
    )
    delivered = []

    def fake_sms(phone_number, otp):
        delivered.append((phone_number, otp))
        return type("DeliveryResult", (), {"sent": True, "reason": "test"})()

    monkeypatch.setattr(reset_api, "send_password_reset_sms", fake_sms)

    with app.state.testing_session_factory() as db:
        user = db.get(User, user_id)
        user.is_active = False
        db.commit()

    response = client.post(
        "/api/v1/auth/password/forgot",
        json={"identifier": PHONE},
    )

    assert response.status_code == 200
    assert delivered == []

    with app.state.testing_session_factory() as db:
        challenges = db.query(PasswordResetChallenge).filter_by(
            user_id=user_id, channel="phone"
        ).all()
        assert challenges == []
