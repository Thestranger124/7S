from urllib.parse import quote, urlsplit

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
