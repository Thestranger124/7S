import pytest

from backend.app.core.security import hash_password
from backend.app.main import app
from backend.app.models import User, UserRole


PASSWORD = "PhoneLoginTest123!"
PHONE = "+959123456789"


def create_phone_user(email: str, phone: str = PHONE) -> None:
    factory = app.state.testing_session_factory
    with factory() as db:
        db.add(
            User(
                email=email,
                full_name="Phone Login Test",
                password_hash=hash_password(PASSWORD),
                role=UserRole.WORKER,
                is_active=True,
                phone_number=phone,
            )
        )
        db.commit()


@pytest.mark.parametrize(
    "identifier",
    [
        "09123456789",
        "959123456789",
        "+959123456789",
    ],
)
def test_login_with_myanmar_phone_formats(client, identifier):
    create_phone_user("phone-login@example.com")

    response = client.post(
        "/api/v1/auth/login",
        json={"identifier": identifier, "password": PASSWORD},
    )

    assert response.status_code == 200
    assert response.json()["user"]["email"] == "phone-login@example.com"
    assert response.json()["access_token"]


def test_login_rejects_duplicate_normalized_phone_numbers(client):
    create_phone_user("phone-one@example.com", "+959123456789")
    create_phone_user("phone-two@example.com", "09123456789")

    response = client.post(
        "/api/v1/auth/login",
        json={"identifier": "959123456789", "password": PASSWORD},
    )

    assert response.status_code == 401


def test_login_rejects_invalid_phone_identifier(client):
    response = client.post(
        "/api/v1/auth/login",
        json={"identifier": "12345", "password": PASSWORD},
    )

    assert response.status_code == 401
