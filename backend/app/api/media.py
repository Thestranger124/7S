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
from backend.app.schemas.media import MediaAssetResponse, MediaPreviewResponse
from backend.app.services.storage import create_signed_url, delete_object, upload_object

router = APIRouter(prefix="/api/v1/media", tags=["Media"])

IMAGE_TYPES = {
    "image/jpeg": (".jpg", b"\xff\xd8\xff"),
    "image/png": (".png", b"\x89PNG\r\n\x1a\n"),
    "image/webp": (".webp", b"RIFF"),
}

MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_PDF_BYTES = 10 * 1024 * 1024
MAX_VIDEO_BYTES = 25 * 1024 * 1024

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
            raise HTTPException(status_code=413, detail="The video exceeds the 25 MB size limit.")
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
    if current_user.role == UserRole.WORKER:
        allowed_purposes = WORKER_PURPOSES
    elif current_user.role == UserRole.EMPLOYER:
        allowed_purposes = EMPLOYER_PURPOSES
    else:
        raise HTTPException(
            status_code=403,
            detail="This account role cannot preview personal media.",
        )

    asset = db.scalar(
        select(MediaAsset).where(
            MediaAsset.id == media_id,
            MediaAsset.owner_user_id == current_user.id,
            MediaAsset.deleted_at.is_(None),
            MediaAsset.purpose.in_(allowed_purposes),
            *(
                (MediaAsset.company_id.in_(select(Company.id).where(Company.owner_id == current_user.id)),)
                if current_user.role == UserRole.EMPLOYER else ()
            ),
        )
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
            details={
                "media_id": asset.id,
                "purpose": asset.purpose.value,
            },
        )
    )
    db.commit()

    return MediaPreviewResponse(
        signed_url=signed_url,
        expires_in=300,
    )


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
