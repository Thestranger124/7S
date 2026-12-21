from uuid import uuid4

import pytest

from backend.app.core.database import get_db
from backend.app.models import UploadSession, UploadSessionStatus


def worker_headers(client):
    email = f"tus-worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "TUS Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201, register.text

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def test_tus_init_creates_private_upload_session(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media, "get_tus_upload_endpoint",
        lambda: "https://test.storage.supabase.co/storage/v1/upload/resumable",
    )

    headers = worker_headers(client)
    response = client.post(
        "/api/v1/media/upload/init",
        headers=headers,
        json={
            "original_filename": "portfolio.png",
            "size_bytes": 1024,
            "mime_type": "image/png",
            "purpose": "worker_portfolio",
            "caption": "My portfolio",
        },
    )

    assert response.status_code == 201, response.text
    result = response.json()
    assert result["chunk_size"] == 6 * 1024 * 1024
    assert result["tus_endpoint"] == f"/api/v1/media/upload/{result['upload_id']}/tus"

    from backend.app.main import app
    db = app.state.testing_session_factory()
    try:
        session = db.get(UploadSession, result["upload_id"])
        assert session is not None
        assert session.owner_user_id
        assert session.status == UploadSessionStatus.PENDING
        assert session.size_bytes == 1024
        assert session.caption == "My portfolio"
    finally:
        db.close()


def test_tus_init_rejects_oversized_video(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media, "get_tus_upload_endpoint",
        lambda: "https://test.storage.supabase.co/storage/v1/upload/resumable",
    )

    headers = worker_headers(client)
    response = client.post(
        "/api/v1/media/upload/init",
        headers=headers,
        json={
            "original_filename": "large.mp4",
            "size_bytes": media.MAX_VIDEO_BYTES + 1,
            "mime_type": "video/mp4",
            "purpose": "worker_video",
        },
    )
    assert response.status_code == 413


def test_tus_init_rejects_mismatched_extension(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media, "get_tus_upload_endpoint",
        lambda: "https://test.storage.supabase.co/storage/v1/upload/resumable",
    )

    response = client.post(
        "/api/v1/media/upload/init",
        headers=worker_headers(client),
        json={
            "original_filename": "portfolio.jpg",
            "size_bytes": 1024,
            "mime_type": "image/png",
            "purpose": "worker_portfolio",
        },
    )
    assert response.status_code == 415


def test_tus_init_requires_authentication(client):
    response = client.post(
        "/api/v1/media/upload/init",
        json={
            "original_filename": "portfolio.png",
            "size_bytes": 1024,
            "mime_type": "image/png",
            "purpose": "worker_portfolio",
        },
    )
    assert response.status_code == 401


def _init_test_upload(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media,
        "get_tus_upload_endpoint",
        lambda: "https://test.storage.supabase.co/storage/v1/upload/resumable",
    )

    headers = worker_headers(client)
    response = client.post(
        "/api/v1/media/upload/init",
        headers=headers,
        json={
            "original_filename": "portfolio.png",
            "size_bytes": 1024,
            "mime_type": "image/png",
            "purpose": "worker_portfolio",
            "caption": "Finalize test",
            "alt_text": "Portfolio image",
        },
    )
    assert response.status_code == 201, response.text
    return response.json(), headers


def test_tus_finalize_creates_private_pending_media_and_is_idempotent(
    client, monkeypatch
):
    from backend.app.api import media

    monkeypatch.setattr(media, "verify_uploaded_object", lambda *args: True)

    deleted = []
    monkeypatch.setattr(media, "delete_object", lambda path: deleted.append(path))

    upload, headers = _init_test_upload(client, monkeypatch)
    payload = {"upload_id": upload["upload_id"]}

    first = client.post(
        "/api/v1/media/upload/finalize",
        headers=headers,
        json=payload,
    )
    assert first.status_code == 200, first.text
    asset = first.json()
    assert asset["visibility"] == "private"
    assert asset["status"] == "pending"
    assert asset["purpose"] == "worker_portfolio"
    assert asset["size_bytes"] == 1024
    assert asset["caption"] == "Finalize test"

    second = client.post(
        "/api/v1/media/upload/finalize",
        headers=headers,
        json=payload,
    )
    assert second.status_code == 200, second.text
    assert second.json()["id"] == asset["id"]
    assert deleted == []


def test_tus_finalize_rejects_failed_storage_verification(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "verify_uploaded_object", lambda *args: False)

    deleted = []
    monkeypatch.setattr(media, "delete_object", lambda path: deleted.append(path))

    upload, headers = _init_test_upload(client, monkeypatch)
    payload = {"upload_id": upload["upload_id"]}

    response = client.post(
        "/api/v1/media/upload/finalize",
        headers=headers,
        json=payload,
    )
    assert response.status_code == 400
    from backend.app.models.upload_session import UploadSession

    TestingSession = client.app.state.testing_session_factory
    with TestingSession() as db:
        session = db.get(UploadSession, upload["upload_id"])
        expected_object_path = session.object_path

    assert deleted == [expected_object_path]

    repeated = client.post(
        "/api/v1/media/upload/finalize",
        headers=headers,
        json=payload,
    )
    assert repeated.status_code == 409


def test_tus_finalize_rejects_another_users_upload(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "verify_uploaded_object", lambda *args: True)

    upload, _ = _init_test_upload(client, monkeypatch)
    another_worker = worker_headers(client)

    response = client.post(
        "/api/v1/media/upload/finalize",
        headers=another_worker,
        json={"upload_id": upload["upload_id"]},
    )
    assert response.status_code == 404


def test_tus_resume_returns_same_proxy_session(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media,
        "get_tus_upload_endpoint",
        lambda: "https://test.storage.supabase.co/storage/v1/upload/resumable",
    )
    upload, headers = _init_test_upload(client, monkeypatch)


    response = client.post(
        f"/api/v1/media/upload/{upload['upload_id']}/resume",
        headers=headers,
    )

    assert response.status_code == 200, response.text
    resumed = response.json()
    assert resumed["upload_id"] == upload["upload_id"]
    assert resumed["tus_endpoint"] == f"/api/v1/media/upload/{upload['upload_id']}/tus"
    assert resumed["chunk_size"] == upload["chunk_size"]


def test_tus_resume_rejects_another_users_session(client, monkeypatch):
    upload, _ = _init_test_upload(client, monkeypatch)
    another_worker = worker_headers(client)

    response = client.post(
        f"/api/v1/media/upload/{upload['upload_id']}/resume",
        headers=another_worker,
    )
    assert response.status_code == 404


def test_tus_resume_rejects_expired_session(client, monkeypatch):
    from datetime import datetime, timedelta, timezone
    from backend.app.main import app

    upload, headers = _init_test_upload(client, monkeypatch)
    db = app.state.testing_session_factory()
    try:
        session = db.get(UploadSession, upload["upload_id"])
        session.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        db.commit()
    finally:
        db.close()

    response = client.post(
        f"/api/v1/media/upload/{upload['upload_id']}/resume",
        headers=headers,
    )
    assert response.status_code == 410


def test_tus_resume_rejects_completed_session(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "verify_uploaded_object", lambda *args: True)
    upload, headers = _init_test_upload(client, monkeypatch)

    finalized = client.post(
        "/api/v1/media/upload/finalize",
        headers=headers,
        json={"upload_id": upload["upload_id"]},
    )
    assert finalized.status_code == 200, finalized.text

    response = client.post(
        f"/api/v1/media/upload/{upload['upload_id']}/resume",
        headers=headers,
    )
    assert response.status_code == 409
