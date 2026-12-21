import asyncio
import base64
from datetime import datetime, timezone, timedelta
from pathlib import PurePosixPath
from urllib.parse import urljoin
from uuid import uuid4

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, Response, UploadFile, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.api.auth import get_current_user
from backend.app.core.config import settings
from backend.app.core.limiter import limiter
from backend.app.core.database import get_db
from backend.app.models import AuditLog, Company, MediaAsset, MediaPurpose, UploadSession, UploadSessionStatus
from backend.app.models.media_asset import MediaStatus, MediaVisibility
from backend.app.models.user import User, UserRole
from backend.app.schemas.auth import UserResponse
from backend.app.schemas.media import (
    MediaAssetResponse,
    MediaPreviewResponse,
    MediaUploadInitRequest,
    MediaUploadInitResponse,
    MediaUploadFinalizeRequest,
)
from backend.app.services.storage import (
    create_signed_url,
    proxy_tus_request,
    delete_object,
    get_tus_upload_endpoint,
    validate_tus_upload_url,
    upload_object,
    verify_uploaded_object,
)

router = APIRouter(prefix="/api/v1/media", tags=["Media"])

IMAGE_TYPES = {
    "image/jpeg": (".jpg", b"\xff\xd8\xff"),
    "image/png": (".png", b"\x89PNG\r\n\x1a\n"),
    "image/webp": (".webp", b"RIFF"),
}

MAX_IMAGE_BYTES = 50 * 1024 * 1024
MAX_PDF_BYTES = 10 * 1024 * 1024
MAX_VIDEO_BYTES = 150 * 1024 * 1024

WORKER_PURPOSES = {
    MediaPurpose.WORKER_AVATAR,
    MediaPurpose.WORKER_PORTFOLIO,
    MediaPurpose.WORKER_VIDEO,
    MediaPurpose.RESUME,
}
EMPLOYER_PURPOSES = {
    MediaPurpose.COMPANY_LOGO,
    MediaPurpose.COMPANY_GALLERY,
}
OWNER_PURPOSES = {
    MediaPurpose.PLATFORM_AD,
    MediaPurpose.SPONSOR_AD,
}

# Only these reviewed profile/company media types may be publicly previewed.
# RESUME is deliberately excluded.
PUBLIC_MEDIA_PURPOSES = {
    MediaPurpose.WORKER_AVATAR,
    MediaPurpose.WORKER_PORTFOLIO,
    MediaPurpose.WORKER_VIDEO,
    MediaPurpose.COMPANY_LOGO,
    MediaPurpose.COMPANY_GALLERY,
}


def authorize_purpose(
    current_user: User,
    purpose: MediaPurpose,
    company_id: str | None,
    db: Session,
) -> Company | None:
    is_company_media = purpose in EMPLOYER_PURPOSES
    if is_company_media and current_user.role == UserRole.OWNER:
        raise HTTPException(status_code=403, detail="Owner cannot upload Employer company media.")
    if is_company_media and current_user.role == UserRole.WORKER:
        raise HTTPException(status_code=403, detail="Worker accounts cannot upload company media.")
    if is_company_media and not company_id:
        raise HTTPException(status_code=400, detail="company_id is required for company media.")
    if not is_company_media and company_id is not None:
        raise HTTPException(status_code=400, detail="company_id is only valid for company media.")

    # Every authenticated role may upload their own profile photo.
    if purpose == MediaPurpose.WORKER_AVATAR:
        return None

    if current_user.role == UserRole.OWNER:
        return None

    if current_user.role == UserRole.WORKER and purpose in WORKER_PURPOSES:
        return None

    if current_user.role == UserRole.EMPLOYER and purpose in EMPLOYER_PURPOSES:
        company = db.scalar(
            select(Company).where(
                Company.id == company_id,
                Company.owner_id == current_user.id,
            )
        )
        if company is not None:
            return company

    raise HTTPException(
        status_code=403,
        detail="Your account role cannot upload this media purpose.",
    )


def validate_file(content: bytes, content_type: str, purpose: MediaPurpose) -> str:
    if not content:
        raise HTTPException(status_code=400, detail="The uploaded file is empty.")

    if purpose == MediaPurpose.RESUME:
        if content_type != "application/pdf":
            raise HTTPException(status_code=415, detail="Resume files must be PDF.")
        if len(content) > MAX_PDF_BYTES or not content.startswith(b"%PDF-"):
            raise HTTPException(status_code=400, detail="Invalid or oversized PDF file.")
        return ".pdf"

    if purpose == MediaPurpose.WORKER_VIDEO:
        if content_type != "video/mp4":
            raise HTTPException(status_code=415, detail="Worker videos must be MP4.")
        if len(content) > MAX_VIDEO_BYTES:
            raise HTTPException(status_code=413, detail="The video exceeds the 150 MB size limit.")
        if len(content) < 12 or content[4:8] != b"ftyp":
            raise HTTPException(status_code=400, detail="Invalid MP4 file signature.")
        return ".mp4"

    if len(content) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="The uploaded file exceeds the size limit.")

    signature = IMAGE_TYPES.get(content_type)
    if signature is None:
        raise HTTPException(status_code=415, detail="This file type is not allowed.")

    extension, magic = signature

    if content_type == "image/webp":
        valid = (
            len(content) >= 12
            and content.startswith(b"RIFF")
            and content[8:12] == b"WEBP"
        )
    else:
        valid = content.startswith(magic)

    if not valid:
        raise HTTPException(
            status_code=400,
            detail="File content does not match its MIME type.",
        )

    return extension




@router.post(
    "/upload/init",
    response_model=MediaUploadInitResponse,
    status_code=status.HTTP_201_CREATED,
)
@limiter.limit("5/minute")
def init_media_upload(
    request: Request,
    payload: MediaUploadInitRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    purpose = payload.purpose
    company = authorize_purpose(
        current_user, purpose, payload.company_id, db
    )

    enabled_purposes = WORKER_PURPOSES | EMPLOYER_PURPOSES | OWNER_PURPOSES
    if purpose not in enabled_purposes:
        raise HTTPException(
            status_code=415,
            detail="This media purpose is not enabled yet.",
        )

    mime_type = payload.mime_type.split(";", 1)[0].strip().lower()
    original_name = PurePosixPath(
        payload.original_filename.replace("\\", "/")
    ).name[:255]
    extension = PurePosixPath(original_name).suffix.lower()

    if purpose == MediaPurpose.RESUME:
        expected = {"application/pdf": ".pdf"}
        max_bytes = MAX_PDF_BYTES
    elif purpose == MediaPurpose.WORKER_VIDEO:
        expected = {"video/mp4": ".mp4"}
        max_bytes = MAX_VIDEO_BYTES
    else:
        expected = {mime: item[0] for mime, item in IMAGE_TYPES.items()}
        max_bytes = MAX_IMAGE_BYTES

    if expected.get(mime_type) != extension:
        raise HTTPException(
            status_code=415,
            detail="File extension does not match the allowed media type.",
        )
    if payload.size_bytes > max_bytes:
        raise HTTPException(
            status_code=413,
            detail="The uploaded file exceeds the size limit.",
        )

    upload_id = str(uuid4())
    object_path = (
        f"{current_user.id}/{purpose.value}/{upload_id}{extension}"
    )
    bucket = settings.supabase_storage_bucket
    expires_at = datetime.now(timezone.utc) + timedelta(hours=2)

    tus_endpoint = f"/api/v1/media/upload/{upload_id}/tus"

    session = UploadSession(
        id=upload_id,
        owner_user_id=current_user.id,
        company_id=company.id if company is not None else None,
        object_path=object_path,
        bucket=bucket,
        original_filename=original_name,
        mime_type=mime_type,
        size_bytes=payload.size_bytes,
        purpose=purpose.value,
        caption=payload.caption.strip() if payload.caption and payload.caption.strip() else None,
        alt_text=payload.alt_text.strip() if payload.alt_text and payload.alt_text.strip() else None,
        status=UploadSessionStatus.PENDING,
        expires_at=expires_at,
    )
    try:
        db.add(session)
        db.commit()
    except Exception:
        db.rollback()
        raise

    return MediaUploadInitResponse(
        upload_id=upload_id,
        tus_endpoint=tus_endpoint,
        chunk_size=6 * 1024 * 1024,
        expires_at=expires_at,
    )




@router.post(
    "/upload/{upload_id}/resume",
    response_model=MediaUploadInitResponse,
)
@limiter.limit("10/minute")
def resume_media_upload(
    request: Request,
    upload_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    session = db.scalar(
        select(UploadSession).where(
            UploadSession.id == upload_id,
            UploadSession.owner_user_id == current_user.id,
        )
    )
    if session is None:
        raise HTTPException(status_code=404, detail="Upload session not found.")

    if session.status != UploadSessionStatus.PENDING:
        raise HTTPException(
            status_code=409,
            detail="This upload session is no longer active.",
        )

    now = datetime.now(timezone.utc)
    expires_at = session.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)

    if now >= expires_at:
        session.status = UploadSessionStatus.EXPIRED
        db.commit()
        raise HTTPException(status_code=410, detail="Upload session has expired.")

    if session.bucket != settings.supabase_storage_bucket:
        raise HTTPException(
            status_code=409,
            detail="Upload storage configuration has changed.",
        )

    tus_endpoint = f"/api/v1/media/upload/{session.id}/tus"

    return MediaUploadInitResponse(
        upload_id=session.id,
        tus_endpoint=tus_endpoint,
        chunk_size=6 * 1024 * 1024,
        expires_at=expires_at,
    )


@router.api_route(
    "/upload/{upload_id}/tus",
    methods=["POST", "HEAD", "PATCH"],
)
@limiter.limit("120/minute")
async def proxy_media_tus_upload(
    request: Request,
    upload_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    session = db.scalar(
        select(UploadSession).where(
            UploadSession.id == upload_id,
            UploadSession.owner_user_id == current_user.id,
        )
    )
    if session is None:
        raise HTTPException(status_code=404, detail="Upload session not found.")
    if session.status != UploadSessionStatus.PENDING:
        raise HTTPException(status_code=409, detail="This upload session is no longer active.")

    now = datetime.now(timezone.utc)
    expires_at = session.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if now >= expires_at:
        session.status = UploadSessionStatus.EXPIRED
        db.commit()
        raise HTTPException(status_code=410, detail="Upload session has expired.")

    if session.bucket != settings.supabase_storage_bucket:
        raise HTTPException(status_code=409, detail="Upload storage configuration has changed.")

    method = request.method.upper()
    headers = dict(request.headers)

    if method == "POST":
        if session.tus_upload_url:
            raise HTTPException(status_code=409, detail="TUS upload has already been created.")

        upload_length = headers.get("upload-length")
        if upload_length is None or not upload_length.isdigit():
            raise HTTPException(status_code=400, detail="Invalid TUS upload length.")
        if int(upload_length) != session.size_bytes:
            raise HTTPException(status_code=400, detail="TUS upload length does not match the upload session.")

        if headers.get("tus-resumable") != "1.0.0":
            raise HTTPException(status_code=412, detail="Unsupported TUS protocol version.")

        metadata = {
            "bucketName": session.bucket,
            "objectName": session.object_path,
            "contentType": session.mime_type,
        }
        for header_name in tuple(headers):
            if header_name.lower() == "upload-metadata":
                del headers[header_name]

        headers["Upload-Metadata"] = ",".join(
            f"{key} {base64.b64encode(value.encode('utf-8')).decode('ascii')}"
            for key, value in metadata.items()
        )
        remote_url = get_tus_upload_endpoint()
    else:
        if not session.tus_upload_url:
            raise HTTPException(status_code=409, detail="TUS upload has not been created.")
        remote_url = session.tus_upload_url

    body = await request.body() if method == "PATCH" else None

    remote = await asyncio.to_thread(
        proxy_tus_request,
        method,
        remote_url,
        headers,
        body,
    )

    response_headers = {}
    for name in (
        "Tus-Resumable",
        "Tus-Version",
        "Upload-Offset",
        "Upload-Length",
        "Cache-Control",
        "Content-Type",
    ):
        value = remote.headers.get(name)
        if value is not None:
            response_headers[name] = value

    if method == "POST" and 200 <= remote.status_code < 300:
        location = remote.headers.get("Location")
        if not location:
            raise HTTPException(status_code=502, detail="Media storage did not return a TUS upload URL.")
        trusted_location = validate_tus_upload_url(urljoin(remote_url, location))
        session.tus_upload_url = trusted_location
        db.commit()
        response_headers["Location"] = f"/api/v1/media/upload/{upload_id}/tus"
    elif method == "POST" and remote.status_code >= 300:
        pass

    return Response(
        content=remote.content,
        status_code=remote.status_code,
        headers=response_headers,
    )


@router.post(
    "/upload/finalize",
    response_model=MediaAssetResponse,
)
def finalize_media_upload(
    payload: MediaUploadFinalizeRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    session = db.scalar(
        select(UploadSession).where(
            UploadSession.id == payload.upload_id,
            UploadSession.owner_user_id == current_user.id,
        )
    )
    if session is None:
        raise HTTPException(status_code=404, detail="Upload session not found.")

    if session.status == UploadSessionStatus.COMPLETED:
        existing = db.scalar(
            select(MediaAsset).where(
                MediaAsset.object_path == session.object_path
            )
        )
        if existing is not None:
            return existing
        raise HTTPException(
            status_code=409,
            detail="Upload was completed but its media record is unavailable.",
        )

    if session.status != UploadSessionStatus.PENDING:
        raise HTTPException(
            status_code=409,
            detail="This upload session is no longer active.",
        )

    now = datetime.now(timezone.utc)
    expires_at = session.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)

    if now >= expires_at:
        session.status = UploadSessionStatus.EXPIRED
        db.commit()
        raise HTTPException(status_code=410, detail="Upload session has expired.")

    if session.bucket != settings.supabase_storage_bucket:
        raise HTTPException(
            status_code=409,
            detail="Upload storage configuration has changed.",
        )

    verified = verify_uploaded_object(
        session.object_path,
        session.size_bytes,
        session.mime_type,
    )

    if not verified:
        try:
            delete_object(session.object_path)
        finally:
            session.status = UploadSessionStatus.FAILED
            db.commit()
        raise HTTPException(
            status_code=400,
            detail="Uploaded file failed storage verification.",
        )

    purpose = MediaPurpose(session.purpose)
    asset = MediaAsset(
        id=str(uuid4()),
        owner_user_id=current_user.id,
        company_id=session.company_id,
        bucket=session.bucket,
        object_path=session.object_path,
        original_filename=session.original_filename,
        mime_type=session.mime_type,
        size_bytes=session.size_bytes,
        purpose=purpose,
        visibility=MediaVisibility.PRIVATE,
        status=MediaStatus.PENDING,
        caption=session.caption,
        alt_text=session.alt_text,
    )

    try:
        db.add(asset)
        db.flush()
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                target_user_id=current_user.id,
                action="media.uploaded",
                details={
                    "media_id": asset.id,
                    "purpose": purpose.value,
                    "size_bytes": session.size_bytes,
                    "upload_method": "tus",
                },
            )
        )
        session.status = UploadSessionStatus.COMPLETED
        session.completed_at = now
        db.commit()
        db.refresh(asset)
        return asset
    except Exception:
        db.rollback()
        raise

@router.post(
    "/upload",
    response_model=MediaAssetResponse,
    status_code=status.HTTP_201_CREATED,
)
def upload_media(
    file: UploadFile = File(...),
    purpose: MediaPurpose = Form(...),
    caption: str | None = Form(default=None, max_length=2000),
    alt_text: str | None = Form(default=None, max_length=500),
    company_id: str | None = Form(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    company = authorize_purpose(current_user, purpose, company_id, db)

    enabled_purposes = (
        WORKER_PURPOSES
        | EMPLOYER_PURPOSES
        | OWNER_PURPOSES
    )
    if purpose not in enabled_purposes:
        raise HTTPException(status_code=415, detail="This media purpose is not enabled yet.")

    content_type = (file.content_type or "").lower().strip()
    if purpose == MediaPurpose.RESUME:
        max_bytes = MAX_PDF_BYTES
    elif purpose == MediaPurpose.WORKER_VIDEO:
        max_bytes = MAX_VIDEO_BYTES
    else:
        max_bytes = MAX_IMAGE_BYTES

    content = file.file.read(max_bytes + 1)
    if len(content) > max_bytes:
        raise HTTPException(status_code=413, detail="The uploaded file exceeds the size limit.")

    extension = validate_file(content, content_type, purpose)

    original_name = PurePosixPath(
        (file.filename or "upload").replace("\\", "/")
    ).name[:255] or "upload"

    media_id = str(uuid4())
    object_path = f"{current_user.id}/{purpose.value}/{media_id}{extension}"
    bucket = settings.supabase_storage_bucket

    try:
        upload_object(object_path, content, content_type)

        asset = MediaAsset(
            id=media_id,
            owner_user_id=current_user.id,
            company_id=company.id if company is not None else None,
            bucket=bucket,
            object_path=object_path,
            original_filename=original_name,
            mime_type=content_type,
            size_bytes=len(content),
            purpose=purpose,
            visibility=MediaVisibility.PRIVATE,
            status=MediaStatus.PENDING,
            caption=caption.strip() if caption and caption.strip() else None,
            alt_text=alt_text.strip() if alt_text and alt_text.strip() else None,
        )

        db.add(asset)
        db.flush()
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                target_user_id=current_user.id,
                action="media.uploaded",
                details={
                    "media_id": media_id,
                    "purpose": purpose.value,
                    "size_bytes": len(content),
                },
            )
        )
        db.commit()
        db.refresh(asset)
        return asset

    except Exception:
        db.rollback()
        try:
            delete_object(object_path)
        except Exception:
            pass
        raise

    finally:
        file.file.close()


@router.get("/mine", response_model=list[MediaAssetResponse])
def list_my_media(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(MediaAsset)
        .where(
            MediaAsset.owner_user_id == current_user.id,
            MediaAsset.deleted_at.is_(None),
        )
        .order_by(MediaAsset.created_at.desc())
        .limit(100)
    ).all()




@router.get(
    "/{media_id}/preview",
    response_model=MediaPreviewResponse,
)
def preview_my_media(
    media_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    query = select(MediaAsset).where(
        MediaAsset.id == media_id,
        MediaAsset.owner_user_id == current_user.id,
        MediaAsset.deleted_at.is_(None),
    )

    if current_user.role == UserRole.WORKER:
        query = query.where(MediaAsset.purpose.in_(WORKER_PURPOSES))
        asset = db.scalar(query)
    elif current_user.role == UserRole.EMPLOYER:
        query = query.where(
            (MediaAsset.purpose == MediaPurpose.WORKER_AVATAR)
            | (
                MediaAsset.purpose.in_(EMPLOYER_PURPOSES)
                & MediaAsset.company_id.in_(
                    select(Company.id).where(Company.owner_id == current_user.id)
                )
            )
        )
        asset = db.scalar(query)
    else:
        query = query.where(MediaAsset.purpose == MediaPurpose.WORKER_AVATAR)
        asset = db.scalar(query)
        if asset is None:
            raise HTTPException(
                status_code=403,
                detail="This account role can only preview its own profile photo.",
            )

    if asset is None:
        raise HTTPException(status_code=404, detail="Media not found.")

    if asset.purpose in EMPLOYER_PURPOSES:
        company = db.scalar(
            select(Company).where(
                Company.id == asset.company_id,
                Company.owner_id == asset.owner_user_id,
            )
        )
        if company is None:
            raise HTTPException(status_code=404, detail="Media not found.")

    signed_url = create_signed_url(asset.object_path, expires_in=300)
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=current_user.id,
            action="media.previewed",
            details={"media_id": asset.id, "purpose": asset.purpose.value},
        )
    )
    db.commit()
    return MediaPreviewResponse(signed_url=signed_url, expires_in=300)


@router.get(
    "/public/{media_id}/preview",
    response_model=MediaPreviewResponse,
)
def preview_approved_public_media(
    media_id: str,
    db: Session = Depends(get_db),
):
    asset = db.scalar(
        select(MediaAsset).where(
            MediaAsset.id == media_id,
            MediaAsset.deleted_at.is_(None),
            MediaAsset.status == MediaStatus.APPROVED,
            MediaAsset.visibility == MediaVisibility.PUBLIC,
            MediaAsset.purpose.in_(PUBLIC_MEDIA_PURPOSES),
        )
    )
    if asset is None:
        raise HTTPException(status_code=404, detail="Media not found.")

    if asset.purpose in EMPLOYER_PURPOSES:
        company = db.scalar(
            select(Company).where(
                Company.id == asset.company_id,
                Company.owner_id == asset.owner_user_id,
                Company.status == "approved",
            )
        )
        if company is None:
            raise HTTPException(status_code=404, detail="Media not found.")

    signed_url = create_signed_url(asset.object_path, expires_in=300)
    return MediaPreviewResponse(
        signed_url=signed_url,
        expires_in=300,
    )


@router.patch(
    "/profile-photo/{media_id}",
    response_model=UserResponse,
)
def select_profile_photo(
    media_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    asset = db.scalar(
        select(MediaAsset).where(
            MediaAsset.id == media_id,
            MediaAsset.owner_user_id == current_user.id,
            MediaAsset.deleted_at.is_(None),
            MediaAsset.purpose == MediaPurpose.WORKER_AVATAR,
            MediaAsset.status == MediaStatus.APPROVED,
            MediaAsset.visibility == MediaVisibility.PUBLIC,
        )
    )
    if asset is None:
        raise HTTPException(status_code=404, detail="Approved profile photo not found.")

    current_user.profile_photo_id = asset.id
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=current_user.id,
            action="profile_photo.selected",
            details={"media_id": asset.id},
        )
    )
    db.commit()
    db.refresh(current_user)
    return current_user


@router.delete("/{media_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_my_media(
    media_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    asset = db.get(MediaAsset, media_id)

    if asset is None or asset.deleted_at is not None:
        raise HTTPException(status_code=404, detail="Media asset not found.")

    if (
        asset.owner_user_id != current_user.id
        and current_user.role != UserRole.OWNER
    ):
        raise HTTPException(status_code=404, detail="Media asset not found.")

    delete_object(asset.object_path)
    asset.deleted_at = datetime.now(timezone.utc)

    if asset.purpose == MediaPurpose.WORKER_AVATAR:
        photo_owner = db.get(User, asset.owner_user_id)
        if photo_owner is not None and photo_owner.profile_photo_id == asset.id:
            photo_owner.profile_photo_id = None
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=asset.owner_user_id,
            action="media.deleted",
            details={
                "media_id": asset.id,
                "purpose": asset.purpose.value,
            },
        )
    )
    db.commit()
    return None
