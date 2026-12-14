from datetime import datetime, timezone
from pathlib import PurePosixPath
from uuid import uuid4

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.api.auth import get_current_user
from backend.app.core.config import settings
from backend.app.core.database import get_db
from backend.app.models import AuditLog, Company, MediaAsset, MediaPurpose
from backend.app.models.media_asset import MediaStatus, MediaVisibility
from backend.app.models.user import User, UserRole
from backend.app.schemas.media import MediaAssetResponse
from backend.app.services.storage import delete_object, upload_object

router = APIRouter(prefix="/api/v1/media", tags=["Media"])

IMAGE_TYPES = {
    "image/jpeg": (".jpg", b"\xff\xd8\xff"),
    "image/png": (".png", b"\x89PNG\r\n\x1a\n"),
    "image/webp": (".webp", b"RIFF"),
}

MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_PDF_BYTES = 10 * 1024 * 1024

WORKER_PURPOSES = {
    MediaPurpose.WORKER_AVATAR,
    MediaPurpose.WORKER_PORTFOLIO,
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


def authorize_purpose(current_user: User, purpose: MediaPurpose, db: Session) -> None:
    if current_user.role == UserRole.OWNER:
        return

    if current_user.role == UserRole.WORKER and purpose in WORKER_PURPOSES:
        return

    if current_user.role == UserRole.EMPLOYER and purpose in EMPLOYER_PURPOSES:
        company = db.scalar(
            select(Company.id).where(Company.owner_id == current_user.id)
        )
        if company is not None:
            return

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
    "/upload",
    response_model=MediaAssetResponse,
    status_code=status.HTTP_201_CREATED,
)
def upload_media(
    file: UploadFile = File(...),
    purpose: MediaPurpose = Form(...),
    caption: str | None = Form(default=None, max_length=2000),
    alt_text: str | None = Form(default=None, max_length=500),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    authorize_purpose(current_user, purpose, db)

    enabled_purposes = (
        WORKER_PURPOSES
        | EMPLOYER_PURPOSES
        | OWNER_PURPOSES
    )
    if purpose not in enabled_purposes:
        raise HTTPException(status_code=415, detail="This media purpose is not enabled yet.")

    content_type = (file.content_type or "").lower().strip()
    max_bytes = MAX_PDF_BYTES if purpose == MediaPurpose.RESUME else MAX_IMAGE_BYTES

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
