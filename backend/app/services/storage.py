from urllib.parse import parse_qs, quote, unquote, urlsplit

import httpx
from fastapi import HTTPException, status

from backend.app.core.config import settings


def _storage_config() -> tuple[str, str, str]:
    if not settings.supabase_url or not settings.supabase_service_role_key:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Media storage is not configured.",
        )

    return (
        settings.supabase_url.rstrip("/"),
        settings.supabase_service_role_key.get_secret_value(),
        settings.supabase_storage_bucket,
    )


def get_tus_upload_endpoint() -> str:
    """Return the validated Supabase Storage TUS endpoint."""
    base_url, _, _ = _storage_config()
    parsed = urlsplit(base_url)

    if (
        parsed.scheme.lower() != "https"
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
        or parsed.port is not None
        or parsed.path not in ("", "/")
        or parsed.query
        or parsed.fragment
        or not parsed.hostname.lower().endswith(".supabase.co")
    ):
        raise HTTPException(
            status_code=503,
            detail="Supabase Storage endpoint is not configured correctly.",
        )

    project_ref = parsed.hostname[:-len(".supabase.co")]
    if not project_ref or "." in project_ref:
        raise HTTPException(
            status_code=503,
            detail="Supabase Storage endpoint is not configured correctly.",
        )

    return f"https://{project_ref}.storage.supabase.co/storage/v1/upload/resumable"


def _headers(key: str, content_type: str | None = None) -> dict[str, str]:
    headers = {"apikey": key}
    if content_type:
        headers["Content-Type"] = content_type
    return headers


def _invalid_signed_url() -> HTTPException:
    return HTTPException(
        status_code=502,
        detail="Media storage returned an invalid signed URL.",
    )


def _validate_signed_url(base_url: str, signed_path: str, bucket: str) -> str:
    if (
        not signed_path
        or any(ord(char) <= 32 or ord(char) == 127 for char in signed_path)
        or "\\" in signed_path
    ):
        raise _invalid_signed_url()

    try:
        base = urlsplit(base_url)
        parsed = urlsplit(signed_path)
        bucket_prefix = f"/storage/v1/object/sign/{quote(bucket, safe='')}/"

        if (
            base.scheme != "https"
            or not base.hostname
            or base.username is not None
            or base.password is not None
            or base.query
            or base.fragment
        ):
            raise _invalid_signed_url()

        if parsed.scheme or parsed.netloc:
            if (
                parsed.scheme.lower() != "https"
                or not parsed.hostname
                or parsed.username is not None
                or parsed.password is not None
                or parsed.fragment
                or parsed.hostname.lower() != base.hostname.lower()
                or (parsed.port or 443) != (base.port or 443)
                or not parsed.path.startswith(bucket_prefix)
            ):
                raise _invalid_signed_url()

            return signed_path

        if parsed.fragment or parsed.path.startswith("//"):
            raise _invalid_signed_url()

        if parsed.path.startswith(bucket_prefix):
            return f"{base_url}{signed_path}"

        if parsed.path.startswith(("/object/sign/", "object/sign/")):
            path = parsed.path
            if not path.startswith("/"):
                path = f"/{path}"
            expected_prefix = f"/object/sign/{quote(bucket, safe='')}/"
            if not path.startswith(expected_prefix):
                raise _invalid_signed_url()
            return f"{base_url}/storage/v1{path}" + (
                f"?{parsed.query}" if parsed.query else ""
            )

        raise _invalid_signed_url()

    except ValueError as exc:
        raise _invalid_signed_url() from exc


def upload_object(
    object_path: str,
    content: bytes,
    content_type: str,
) -> None:
    base_url, key, bucket = _storage_config()
    encoded_path = quote(object_path, safe="/")

    try:
        with httpx.Client(timeout=60.0) as client:
            response = client.post(
                f"{base_url}/storage/v1/object/{bucket}/{encoded_path}",
                content=content,
                headers={
                    **_headers(key, content_type),
                    "x-upsert": "false",
                },
            )
            response.raise_for_status()
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 409:
            raise HTTPException(
                status_code=409,
                detail="A media object with this path already exists.",
            ) from exc
        raise HTTPException(
            status_code=502,
            detail="Media storage rejected the upload.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc


def delete_object(object_path: str) -> None:
    base_url, key, bucket = _storage_config()

    try:
        with httpx.Client(timeout=30.0) as client:
            response = client.request(
                "DELETE",
                f"{base_url}/storage/v1/object/{bucket}",
                json={"prefixes": [object_path]},
                headers=_headers(key, "application/json"),
            )
            response.raise_for_status()
    except httpx.HTTPStatusError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage could not delete the object.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc


def create_signed_url(
    object_path: str,
    expires_in: int = 300,
) -> str:
    base_url, key, bucket = _storage_config()
    encoded_path = quote(object_path, safe="/")

    if not 1 <= expires_in <= 3600:
        raise HTTPException(
            status_code=400,
            detail="Signed URL expiry must be between 1 and 3600 seconds.",
        )

    try:
        with httpx.Client(timeout=30.0) as client:
            response = client.post(
                f"{base_url}/storage/v1/object/sign/{bucket}/{encoded_path}",
                json={"expiresIn": expires_in},
                headers=_headers(key, "application/json"),
            )
            response.raise_for_status()

            try:
                result = response.json()
            except (ValueError, TypeError) as exc:
                raise _invalid_signed_url() from exc

        if not isinstance(result, dict):
            raise _invalid_signed_url()

        signed_path = result.get("signedURL")
        if not isinstance(signed_path, str):
            raise _invalid_signed_url()

        return _validate_signed_url(base_url, signed_path, bucket)

    except httpx.HTTPStatusError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage could not create a signed URL.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc


def create_signed_upload_token(object_path: str) -> str:
    """Create a non-upsert Supabase signed token for TUS uploads."""
    base_url, key, bucket = _storage_config()
    encoded_bucket = quote(bucket, safe="")
    encoded_path = quote(object_path, safe="/")
    endpoint = (
        f"{base_url}/storage/v1/object/upload/sign/"
        f"{encoded_bucket}/{encoded_path}"
    )

    try:
        with httpx.Client(timeout=30.0) as client:
            response = client.post(
                endpoint,
                headers={**_headers(key), "Authorization": f"Bearer {key}", "x-upsert": "false"},
            )
            response.raise_for_status()
            result = response.json()

        if not isinstance(result, dict):
            raise ValueError("Invalid signed upload response")

        signed_url = result.get("url") or result.get("signedURL")
        token = result.get("token")

        if not isinstance(signed_url, str) or not signed_url:
            raise ValueError("Missing signed upload URL")

        parsed = urlsplit(signed_url)
        expected_path = (
            f"/object/upload/sign/{encoded_bucket}/{encoded_path}"
        )
        if (
            parsed.scheme
            or parsed.netloc
            or parsed.fragment
            or parsed.path != expected_path
        ):
            raise ValueError("Unexpected signed upload URL")

        if not isinstance(token, str) or not token.strip():
            query_token = parse_qs(parsed.query).get("token", [])
            token = query_token[0] if query_token else None

        if not isinstance(token, str) or not token.strip():
            raise ValueError("Missing signed upload token")

        return token
    except httpx.HTTPStatusError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage could not create a signed upload token.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc
    except (ValueError, TypeError) as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage returned an invalid signed upload token.",
        ) from exc

def verify_uploaded_object(
    object_path: str,
    expected_size: int,
    expected_content_type: str,
) -> bool:
    """Verify object metadata and its file signature using a bounded range read."""
    base_url, key, bucket = _storage_config()
    encoded_bucket = quote(bucket, safe="")
    encoded_path = quote(object_path, safe="/")
    endpoint = (
        f"{base_url}/storage/v1/object/authenticated/"
        f"{encoded_bucket}/{encoded_path}"
    )
    headers = {
        **_headers(key),
        "Authorization": f"Bearer {key}",
    }

    signatures = {
        "application/pdf": lambda data: data.startswith(b"%PDF-"),
        "video/mp4": lambda data: len(data) >= 8 and data[4:8] == b"ftyp",
        "image/jpeg": lambda data: data.startswith(b"\xff\xd8\xff"),
        "image/png": lambda data: data.startswith(b"\x89PNG\r\n\x1a\n"),
        "image/webp": lambda data: (
            len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"
        ),
    }
    content_type = expected_content_type.split(";", 1)[0].strip().lower()
    signature_check = signatures.get(content_type)
    if signature_check is None:
        return False

    try:
        with httpx.Client(timeout=30.0) as client:
            response = client.head(endpoint, headers=headers)

            if response.status_code in (400, 404):
                return False
            response.raise_for_status()
            if response.status_code != 200:
                return False

            actual_size = response.headers.get("content-length")
            actual_type = response.headers.get("content-type", "")
            actual_type = actual_type.split(";", 1)[0].strip().lower()

            try:
                actual_size = int(actual_size)
            except (TypeError, ValueError):
                return False

            if actual_size != expected_size or actual_type != content_type:
                return False

            range_headers = {**headers, "Range": "bytes=0-15"}
            with client.stream("GET", endpoint, headers=range_headers) as ranged:
                if ranged.status_code != 206:
                    return False
                content_range = ranged.headers.get("content-range", "").lower()
                if not content_range.startswith("bytes 0-"):
                    return False

                prefix = bytearray()
                for chunk in ranged.iter_bytes(chunk_size=16):
                    prefix.extend(chunk[:16 - len(prefix)])
                    if len(prefix) >= 16:
                        break

            return signature_check(bytes(prefix))

    except httpx.HTTPStatusError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage could not verify the uploaded object.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc

def _validate_tus_upload_url(upload_url: str) -> str:
    """Accept only the TUS collection or one upload URL on our Storage host."""
    endpoint = urlsplit(get_tus_upload_endpoint())
    parsed = urlsplit(upload_url)
    expected_prefix = "/storage/v1/upload/resumable"
    decoded_path = unquote(parsed.path)

    is_collection = decoded_path == expected_prefix
    upload_id = (
        decoded_path[len(expected_prefix) + 1:]
        if decoded_path.startswith(expected_prefix + "/")
        else ""
    )
    is_upload_url = (
        bool(upload_id)
        and "/" not in upload_id
        and upload_id not in {".", ".."}
    )

    if (
        parsed.scheme.lower() != "https"
        or parsed.hostname is None
        or endpoint.hostname is None
        or parsed.hostname.lower() != endpoint.hostname.lower()
        or parsed.username is not None
        or parsed.password is not None
        or (parsed.port or 443) != (endpoint.port or 443)
        or not (is_collection or is_upload_url)
        or parsed.path != decoded_path
        or "\\" in decoded_path
        or "\x00" in decoded_path
        or parsed.fragment
    ):
        raise HTTPException(
            status_code=502,
            detail="Media storage returned an invalid TUS upload URL.",
        )
    return upload_url

def validate_tus_upload_url(upload_url: str) -> str:
    """Validate a remote TUS URL returned by Supabase."""
    return _validate_tus_upload_url(upload_url)


def proxy_tus_request(
    method: str,
    upload_url: str,
    headers: dict[str, str],
    content: bytes | None = None,
) -> httpx.Response:
    """Forward one TUS request using the private server-side Storage key."""
    base_url, key, _ = _storage_config()
    del base_url
    trusted_url = _validate_tus_upload_url(upload_url)

    allowed_request_headers = {
        "Tus-Resumable",
        "Upload-Length",
        "Upload-Metadata",
        "Upload-Offset",
        "Content-Type",
        "Cache-Control",
    }
    forwarded = {
        name: value
        for name, value in headers.items()
        if name.lower() in {item.lower() for item in allowed_request_headers}
    }
    forwarded["apikey"] = key
    forwarded["Authorization"] = f"Bearer {key}"

    try:
        with httpx.Client(timeout=httpx.Timeout(120.0, connect=15.0)) as client:
            response = client.request(
                method.upper(),
                trusted_url,
                headers=forwarded,
                content=content,
            )
            return response
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=502,
            detail="Media storage is temporarily unavailable.",
        ) from exc
