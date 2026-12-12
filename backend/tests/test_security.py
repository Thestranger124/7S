from uuid import uuid4

import pytest
from pydantic import ValidationError

from backend.app.core.config import Settings
from backend.app.core.limiter import limiter


def test_login_rate_limit(client):
    previous = limiter.enabled
    limiter.reset()
    limiter.enabled = True

    try:
        payload = {
            "email": "unknown@example.com",
            "password": "WrongPassword123!",
        }

        responses = [
            client.post("/api/v1/auth/login", json=payload)
            for _ in range(6)
        ]

        assert all(r.status_code == 401 for r in responses[:5])
        assert responses[5].status_code == 429
    finally:
        limiter.enabled = previous
        limiter.reset()


def test_register_rate_limit(client):
    previous = limiter.enabled
    limiter.reset()
    limiter.enabled = True

    try:
        responses = []

        for _ in range(4):
            responses.append(
                client.post(
                    "/api/v1/auth/register",
                    json={
                        "email": f"limit-{uuid4().hex}@example.com",
                        "full_name": "Rate Limit Test",
                        "password": "WorkerTestPassword123!",
                    },
                )
            )

        assert all(r.status_code == 201 for r in responses[:3])
        assert responses[3].status_code == 429
    finally:
        limiter.enabled = previous
        limiter.reset()


def test_production_requires_strong_jwt_secret():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="short",
            database_url="postgresql+psycopg://user:pass@localhost/db",
            rate_limit_storage_uri="redis://localhost:6379/0",
        )


def test_production_rejects_sqlite():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="A" * 48,
            database_url="sqlite:///./test.db",
            rate_limit_storage_uri="redis://localhost:6379/0",
        )


def test_production_requires_redis():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="A" * 48,
            database_url="postgresql+psycopg://user:pass@localhost/db",
            rate_limit_storage_uri="memory://",
        )


def test_valid_production_configuration():
    config = Settings(
        _env_file=None,
        environment="production",
        jwt_secret_key="A" * 48,
        database_url="postgresql+psycopg://user:pass@localhost/db",
        rate_limit_storage_uri="rediss://localhost:6379/0",
    )

    assert config.environment == "production"


def test_cors_origin_parsing():
    config = Settings(
        _env_file=None,
        jwt_secret_key="A" * 48,
        cors_origins="https://example.com, https://app.example.com/",
    )

    assert config.cors_origin_list == [
        "https://example.com",
        "https://app.example.com",
    ]


def test_production_rejects_placeholder_secret():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="replace-with-a-random-secret-of-at-least-32-characters",
            database_url="postgresql+psycopg://user:pass@localhost/db",
            rate_limit_storage_uri="redis://localhost:6379/0",
        )


def test_production_requires_rate_limiting_enabled():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="A" * 48,
            database_url="postgresql+psycopg://user:pass@localhost/db",
            rate_limit_enabled=False,
            rate_limit_storage_uri="redis://localhost:6379/0",
        )


def test_production_rejects_unknown_database_scheme():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="A" * 48,
            database_url="mysql://user:pass@localhost/db",
            rate_limit_storage_uri="redis://localhost:6379/0",
        )


def test_rejects_non_hs256_algorithm():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            jwt_secret_key="A" * 48,
            jwt_algorithm="none",
        )
