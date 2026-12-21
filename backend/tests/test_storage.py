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


def test_signed_upload_token_extracts_valid_token(monkeypatch):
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
            {
                "url": "/object/upload/sign/7stars-media/folder/video.mp4",
                "token": "secret123",
            },
        ),
    )

    assert storage.create_signed_upload_token("folder/video.mp4") == "secret123"


def test_signed_upload_token_extracts_token_from_url_query(monkeypatch):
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
            {"url": "/object/upload/sign/7stars-media/file.mp4?token=query-secret"},
        ),
    )
    assert storage.create_signed_upload_token("file.mp4") == "query-secret"


@pytest.mark.parametrize(
    "signed_url",
    [
        "/object/upload/sign/other-bucket/file.mp4",
        "/object/upload/sign/7stars-media/other.mp4",
        "https://evil.example/object/upload/sign/7stars-media/file.mp4",
        "/object/upload/sign/7stars-media/file.mp4#fragment",
    ],
)
def test_signed_upload_token_rejects_invalid_url(monkeypatch, signed_url):
    monkeypatch.setattr(
        storage,
        "_storage_config",
        lambda: (BASE_URL, "test-key", "7stars-media"),
    )
    monkeypatch.setattr(
        storage.httpx,
        "Client",
        lambda timeout: FakeClient(
            timeout, {"url": signed_url, "token": "abc"}
        ),
    )

    with pytest.raises(HTTPException) as exc:
        storage.create_signed_upload_token("file.mp4")

    assert exc.value.status_code == 502


@pytest.mark.parametrize(
    "payload",
    [
        None,
        [],
        "invalid",
        {},
        {"url": None, "token": "abc"},
        {"url": "/object/upload/sign/7stars-media/file.mp4"},
        {"url": "/object/upload/sign/7stars-media/file.mp4", "token": ""},
        {"url": "/object/upload/sign/7stars-media/file.mp4", "token": None},
    ],
)
def test_signed_upload_token_rejects_invalid_response(monkeypatch, payload):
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
        storage.create_signed_upload_token("file.mp4")

    assert exc.value.status_code == 502


class FakeHeadResponse:
    def __init__(self, status_code=200, headers=None):
        self.status_code = status_code
        self.headers = headers or {}

    def raise_for_status(self):
        if self.status_code >= 400:
            import httpx
            request = httpx.Request("HEAD", "https://project.supabase.co")
            response = httpx.Response(self.status_code, request=request)
            raise httpx.HTTPStatusError(
                "Storage error", request=request, response=response
            )


class FakeRangeResponse:
    def __init__(self, content=bytes.fromhex("000000186674797069736f6d")):
        self.status_code = 206
        self.headers = {"content-range": f"bytes 0-{len(content) - 1}/1024"}
        self.content = content

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def iter_bytes(self, chunk_size=16):
        yield self.content


class FakeHeadClient:
    def __init__(self, response, range_response=None):
        self.response = response
        self.range_response = range_response or FakeRangeResponse()

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def head(self, *args, **kwargs):
        return self.response

    def stream(self, method, url, **kwargs):
        assert method == "GET"
        assert kwargs["headers"]["Range"] == "bytes=0-15"
        return self.range_response


def mock_head_storage(monkeypatch, response, range_response=None):
    monkeypatch.setattr(
        storage,
        "_storage_config",
        lambda: (BASE_URL, "test-key", "7stars-media"),
    )
    monkeypatch.setattr(
        storage.httpx,
        "Client",
        lambda timeout: FakeHeadClient(response, range_response),
    )


def test_verify_uploaded_object_accepts_matching_metadata(monkeypatch):
    mock_head_storage(
        monkeypatch,
        FakeHeadResponse(
            headers={
                "content-length": "1024",
                "content-type": "video/mp4",
            },
        ),
    )
    assert storage.verify_uploaded_object(
        "folder/video.mp4", 1024, "video/mp4"
    ) is True


@pytest.mark.parametrize(
    "headers",
    [
        {"content-length": "1023", "content-type": "video/mp4"},
        {"content-length": "1024", "content-type": "image/jpeg"},
        {"content-length": "invalid", "content-type": "video/mp4"},
        {"content-type": "video/mp4"},
    ],
)
def test_verify_uploaded_object_rejects_mismatched_metadata(
    monkeypatch, headers
):
    mock_head_storage(monkeypatch, FakeHeadResponse(headers=headers))
    assert storage.verify_uploaded_object(
        "folder/video.mp4", 1024, "video/mp4"
    ) is False


@pytest.mark.parametrize("status_code", [400, 404, 403])
def test_verify_uploaded_object_rejects_missing_or_inaccessible_object(
    monkeypatch, status_code
):
    mock_head_storage(
        monkeypatch, FakeHeadResponse(status_code=status_code)
    )
    if status_code in (400, 404):
        assert storage.verify_uploaded_object(
            "folder/video.mp4", 1024, "video/mp4"
        ) is False
    else:
        with pytest.raises(HTTPException) as exc:
            storage.verify_uploaded_object(
                "folder/video.mp4", 1024, "video/mp4"
            )
        assert exc.value.status_code == 502
