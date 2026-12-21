import pytest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from backend.app.core.database import Base, get_db
from backend.app.core.limiter import limiter
from backend.app.main import app
from backend.app.models import PlatformSetting, User, UserRole
from backend.app.models.platform_setting import DEFAULT_PLATFORM_SETTINGS
from uuid import uuid4
from backend.app.core.security import hash_password


@pytest.fixture
def client():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )

    TestingSession = sessionmaker(
        bind=engine,
        autoflush=False,
        autocommit=False,
    )

    Base.metadata.create_all(bind=engine)

    db = TestingSession()
    owner = User(
        email="owner@example.com",
        full_name="Test Owner",
        password_hash=hash_password("OwnerTestPassword123!"),
        role=UserRole.OWNER,
        is_active=True,
    )
    db.add(owner)
    db.add_all([
        PlatformSetting(
            id=str(uuid4()),
            setting_key=key,
            setting_value=value,
        )
        for key, value in DEFAULT_PLATFORM_SETTINGS.items()
    ])
    db.commit()
    db.close()

    def override_get_db():
        session = TestingSession()
        try:
            yield session
        finally:
            session.close()

    app.state.testing_session_factory = TestingSession
    app.dependency_overrides[get_db] = override_get_db
    previous_limiter_enabled = limiter.enabled
    limiter.enabled = False

    with TestClient(app) as test_client:
        yield test_client

    limiter.enabled = previous_limiter_enabled
    app.dependency_overrides.clear()
    Base.metadata.drop_all(bind=engine)
    engine.dispose()
