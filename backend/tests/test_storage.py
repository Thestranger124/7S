import pytest
from fastapi import HTTPException

from backend.app.services import storage


BASE_URL = "https://project.supabase.co"


class FakeResponse:
    def __init__(self, payload):
        self.payload = payload

    def raise_for_status(self):
        pass

    def json(self):
        return self.payload


class FakeClient:
    def __init__(self, timeout, payload):
        self.payload = payload

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def post(self, *args, **kwargs):
        return FakeResponse(self.payload)


def mock_storage(monkeypatch, signed_url):
    monkeypatch.setattr(
        storage,
        "_storage_config",
        lambda: (BASE_URL, "test-key", "7stars-media"),
    )
    monkeypatch.setattr(
        storage.httpx,
        "Client",
        lambda timeout: FakeClient(
            timeout,
            {"signedURL": signed_url},
        ),
    )


def test_signed_url_accepts_trusted_absolute_url(monkeypatch):
    signed = (
        f"{BASE_URL}/storage/v1/object/sign/"
        "7stars-media/file.pdf?token=abc"
    )
    mock_storage(monkeypatch, signed)

    assert storage.create_signed_url("file.pdf") == signed


def test_signed_url_accepts_supabase_relative_path(monkeypatch):
    mock_storage(
        monkeypatch,
        "/object/sign/7stars-media/file.pdf?token=abc",
    )

    assert storage.create_signed_url("file.pdf") == (
        f"{BASE_URL}/storage/v1/object/sign/"
        "7stars-media/file.pdf?token=abc"
    )


@pytest.mark.parametrize(
    "signed",
    [
        "http://project.supabase.co/storage/v1/object/sign/bucket/file",
        "https://evil.example/storage/v1/object/sign/bucket/file",
        "//evil.example/storage/v1/object/sign/bucket/file",
        "https://user@project.supabase.co/storage/v1/object/sign/bucket/file",
        "https://project.supabase.co:444/storage/v1/object/sign/bucket/file",
        "https://project.supabase.co/wrong/path",
        "https://project.supabase.co/storage/v1/object/sign/bucket/file#fragment",
        "https://project.supabase.co/storage/v1/object/sign/other-bucket/file?token=abc",
        "/storage/v1/object/sign/other-bucket/file?token=abc",
        "/object/sign/other-bucket/file?token=abc",
        "/other/path",
        "object/other/path",
        r"\evil.example\object\sign\file",
    ],
)
def test_signed_url_rejects_untrusted_or_malformed_urls(
    monkeypatch,
    signed,
):
    mock_storage(monkeypatch, signed)

    with pytest.raises(HTTPException) as exc:
        storage.create_signed_url("file.pdf")

    assert exc.value.status_code == 502


@pytest.mark.parametrize("payload", [None, [], "invalid", {}, {"signedURL": None}])
def test_signed_url_rejects_invalid_storage_response(
    monkeypatch,
    payload,
):
    monkeypatch.setattr(
        storage,
        "_storage_config",
        lambda: (BASE_URL, "test-key", "7stars-media"),
    )
    monkeypatch.setattr(
        storage.httpx,
        "Client",
        lambda timeout: FakeClient(timeout, payload),
    )

    with pytest.raises(HTTPException) as exc:
        storage.create_signed_url("file.pdf")

    assert exc.value.status_code == 502


def test_signed_url_rejects_invalid_expiry(monkeypatch):
    mock_storage(
        monkeypatch,
        "/object/sign/7stars-media/file.pdf?token=abc",
    )

    with pytest.raises(HTTPException) as exc:
        storage.create_signed_url("file.pdf", expires_in=3601)

    assert exc.value.status_code == 400
