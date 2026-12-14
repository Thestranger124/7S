from urllib.parse import quote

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
    headers = {
        "Authorization": f"Bearer {key}",
        "apikey": key,
    }
    if content_type:
        headers["Content-Type"] = content_type
    return headers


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
            response = client.delete(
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
            result = response.json()

        signed_path = result.get("signedURL")
        if not isinstance(signed_path, str) or not signed_path:
            raise HTTPException(
                status_code=502,
                detail="Media storage returned an invalid signed URL.",
            )

        if signed_path.startswith("http://") or signed_path.startswith("https://"):
            return signed_path

        return f"{base_url}/storage/v1{signed_path if signed_path.startswith('/') else '/' + signed_path}"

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
