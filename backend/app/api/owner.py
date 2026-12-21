from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from datetime import datetime, timezone
from backend.app.models.media_asset import (
    MediaAsset,
    MediaPurpose,
    MediaStatus,
    MediaVisibility,
)
from backend.app.schemas.media import (
    OwnerMediaAssetResponse,
    MediaReviewRequest,
    MediaPreviewResponse,
)
from backend.app.services.storage import create_signed_url


from backend.app.core.database import get_db
from backend.app.core.permissions import require_owner
from backend.app.models import (
    AVAILABLE_PERMISSIONS,
    AuditLog,
    User,
    UserPermission,
    UserRole,
)
from backend.app.schemas.owner import (
    AuditLogResponse,
    OwnerUserResponse,
    UpdateUserRoleRequest,
    UpdateUserStatusRequest,
)
from backend.app.schemas.permissions import (
    PermissionAssignmentRequest,
    UserPermissionResponse,
)

router = APIRouter(prefix="/api/v1/owner", tags=["Owner"])


@router.get("/dashboard")
def owner_dashboard(current_user: User = Depends(require_owner)):
    return {
        "status": "authorized",
        "owner_id": current_user.id,
        "role": current_user.role.value,
        "message": "Owner access granted",
    }


@router.get("/users", response_model=list[OwnerUserResponse])
def list_users(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(User).order_by(User.created_at.desc()).offset(skip).limit(limit)
    ).all()


@router.patch("/users/{user_id}/role", response_model=OwnerUserResponse)
def update_user_role(
    user_id: str,
    data: UpdateUserRoleRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    if data.role == UserRole.OWNER:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Owner role cannot be assigned through user management.",
        )

    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found.")

    if user.id == current_user.id or user.role == UserRole.OWNER:
        raise HTTPException(
            status_code=400,
            detail="Owner accounts cannot be modified through this endpoint.",
        )

    old_role = user.role.value
    user.role = data.role

    db.add(AuditLog(
        actor_user_id=current_user.id,
        target_user_id=user.id,
        action="user.role_updated",
        details={"old_role": old_role, "new_role": data.role.value},
    ))

    db.commit()
    db.refresh(user)
    return user


@router.patch("/users/{user_id}/status", response_model=OwnerUserResponse)
def update_user_status(
    user_id: str,
    data: UpdateUserStatusRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found.")

    if user.id == current_user.id or user.role == UserRole.OWNER:
        raise HTTPException(
            status_code=400,
            detail="Owner accounts cannot be modified through this endpoint.",
        )

    old_status = user.is_active
    user.is_active = data.is_active

    db.add(AuditLog(
        actor_user_id=current_user.id,
        target_user_id=user.id,
        action="user.status_updated",
        details={"old_is_active": old_status, "new_is_active": data.is_active},
    ))

    db.commit()
    db.refresh(user)
    return user


@router.get("/audit-logs", response_model=list[AuditLogResponse])
def list_audit_logs(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(AuditLog)
        .order_by(AuditLog.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


# Owner-only Platform Settings
import math
from uuid import uuid4

from backend.app.models import PlatformSetting
from backend.app.models.platform_setting import DEFAULT_PLATFORM_SETTINGS
from backend.app.schemas.owner import (
    PlatformSettingResponse,
    UpdatePlatformSettingRequest,
)


PERCENT_SETTING_KEYS = {
    "service_fee_percent",
    "employer_commission_percent",
    "worker_commission_percent",
}

BOOLEAN_SETTING_KEYS = {
    "free_plan_enabled",
    "premium_plan_enabled",
    "maintenance_mode",
    "employer_registration_enabled",
    "job_auto_approval_enabled",
}

INTEGER_SETTING_KEYS = {
    "max_total_users",
    "max_workers",
    "max_employers",
}


def validate_platform_setting(key: str, value: object) -> None:
    if key not in DEFAULT_PLATFORM_SETTINGS:
        raise HTTPException(status_code=404, detail="Unknown platform setting.")

    if key in PERCENT_SETTING_KEYS:
        if (
            isinstance(value, bool)
            or not isinstance(value, (int, float))
            or not math.isfinite(value)
            or not 0 <= value <= 100
        ):
            raise HTTPException(
                status_code=422,
                detail="Percentage must be a number between 0 and 100.",
            )

    elif key in BOOLEAN_SETTING_KEYS and not isinstance(value, bool):
        raise HTTPException(
            status_code=422,
            detail="This setting requires a boolean value.",
        )

    elif key in INTEGER_SETTING_KEYS:
        if isinstance(value, bool) or not isinstance(value, int) or value < 0:
            raise HTTPException(
                status_code=422,
                detail="Registration limit must be a non-negative integer; 0 means unlimited.",
            )


@router.get(
    "/settings",
    response_model=list[PlatformSettingResponse],
)
def list_platform_settings(
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    rows = db.scalars(
        select(PlatformSetting).order_by(PlatformSetting.setting_key)
    ).all()

    return rows


@router.patch(
    "/settings/{setting_key}",
    response_model=PlatformSettingResponse,
)
def update_platform_setting(
    setting_key: str,
    data: UpdatePlatformSettingRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    validate_platform_setting(setting_key, data.value)

    setting = db.scalar(
        select(PlatformSetting).where(
            PlatformSetting.setting_key == setting_key
        )
    )

    if setting is None:
        raise HTTPException(
            status_code=404,
            detail="Platform setting not found. Run the database migration.",
        )

    old_value = setting.setting_value
    if setting_key in PERCENT_SETTING_KEYS:
        new_value = float(data.value)
    elif setting_key in INTEGER_SETTING_KEYS:
        new_value = int(data.value)
    else:
        new_value = data.value

    setting.setting_value = new_value
    setting.updated_by = current_user.id

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action="platform.setting_updated",
            details={
                "setting_key": setting_key,
                "old_value": old_value,
                "new_value": new_value,
            },
        )
    )

    db.commit()
    db.refresh(setting)
    return setting


# Owner-only Admin/Staff Permission Management
def get_permission_target(user_id: str, db: Session) -> User:
    user = db.get(User, user_id)

    if user is None:
        raise HTTPException(status_code=404, detail="User not found.")

    if user.role not in (UserRole.ADMIN, UserRole.STAFF):
        raise HTTPException(
            status_code=400,
            detail="Permissions can only be assigned to Admin or Staff accounts.",
        )

    return user


@router.get(
    "/users/{user_id}/permissions",
    response_model=list[UserPermissionResponse],
)
def get_user_permissions(
    user_id: str,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    user = get_permission_target(user_id, db)

    return db.scalars(
        select(UserPermission)
        .where(UserPermission.user_id == user.id)
        .order_by(UserPermission.permission_key)
    ).all()


@router.put(
    "/users/{user_id}/permissions",
    response_model=list[UserPermissionResponse],
)
def update_user_permissions(
    user_id: str,
    data: PermissionAssignmentRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    user = get_permission_target(user_id, db)

    if len(data.permissions) != len(set(data.permissions)):
        raise HTTPException(
            status_code=422,
            detail="Duplicate permissions are not allowed.",
        )

    invalid_permissions = sorted(
        set(data.permissions) - set(AVAILABLE_PERMISSIONS)
    )
    if invalid_permissions:
        raise HTTPException(
            status_code=422,
            detail={
                "message": "Unknown permission keys.",
                "invalid_permissions": invalid_permissions,
            },
        )

    old_permissions = list(
        db.scalars(
            select(UserPermission.permission_key)
            .where(UserPermission.user_id == user.id)
            .order_by(UserPermission.permission_key)
        ).all()
    )

    new_permissions = sorted(data.permissions)

    try:
        db.execute(
            delete(UserPermission).where(
                UserPermission.user_id == user.id
            )
        )

        db.add_all([
            UserPermission(
                user_id=user.id,
                permission_key=permission_key,
                granted_by=current_user.id,
            )
            for permission_key in new_permissions
        ])

        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                target_user_id=user.id,
                action="user.permissions_updated",
                details={
                    "old_permissions": old_permissions,
                    "new_permissions": new_permissions,
                },
            )
        )

        db.commit()

    except Exception:
        db.rollback()
        raise

    return db.scalars(
        select(UserPermission)
        .where(UserPermission.user_id == user.id)
        .order_by(UserPermission.permission_key)
    ).all()


# Owner-only Media Moderation

@router.get(
    "/media",
    response_model=list[OwnerMediaAssetResponse],
)
def list_media_for_review(
    media_status: MediaStatus = Query(default=MediaStatus.PENDING, alias="status"),
    purpose: MediaPurpose | None = Query(default=None),
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    query = select(MediaAsset).where(MediaAsset.deleted_at.is_(None))
    query = query.where(MediaAsset.status == media_status)

    if purpose is not None:
        query = query.where(MediaAsset.purpose == purpose)

    return db.scalars(
        query.order_by(MediaAsset.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.get(
    "/media/{media_id}/preview",
    response_model=MediaPreviewResponse,
)
def preview_media(
    media_id: str,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    asset = db.scalar(
        select(MediaAsset).where(
            MediaAsset.id == media_id,
            MediaAsset.deleted_at.is_(None),
        )
    )
    if asset is None:
        raise HTTPException(status_code=404, detail="Media not found.")

    signed_url = create_signed_url(asset.object_path, expires_in=300)

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=asset.owner_user_id,
            action="media.previewed",
            details={
                "media_id": asset.id,
                "purpose": asset.purpose.value,
                "status": asset.status.value,
            },
        )
    )
    db.commit()

    return MediaPreviewResponse(
        signed_url=signed_url,
        expires_in=300,
    )


@router.patch(
    "/media/{media_id}/review",
    response_model=OwnerMediaAssetResponse,
)
def review_media(
    media_id: str,
    data: MediaReviewRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    if data.status == MediaStatus.PENDING:
        raise HTTPException(
            status_code=422,
            detail="Media can only be approved or rejected.",
        )

    rejection_reason = (
        data.rejection_reason.strip()
        if data.rejection_reason is not None
        else None
    )

    if data.status == MediaStatus.REJECTED and not rejection_reason:
        raise HTTPException(
            status_code=422,
            detail="A rejection reason is required.",
        )

    if data.status == MediaStatus.APPROVED and rejection_reason:
        raise HTTPException(
            status_code=422,
            detail="Rejection reason is only allowed when rejecting media.",
        )

    try:
        asset = db.scalar(
            select(MediaAsset)
            .where(
                MediaAsset.id == media_id,
                MediaAsset.deleted_at.is_(None),
            )
            .with_for_update()
        )

        if asset is None:
            raise HTTPException(status_code=404, detail="Media not found.")

        if asset.status != MediaStatus.PENDING:
            raise HTTPException(
                status_code=409,
                detail="Only pending media can be reviewed.",
            )

        now = datetime.now(timezone.utc)
        asset.status = data.status

        # Only approved profile/company presentation media becomes public.
        # CVs/resumes and all rejected files remain private.
        public_purposes = {
            MediaPurpose.WORKER_AVATAR,
            MediaPurpose.WORKER_PORTFOLIO,
            MediaPurpose.WORKER_VIDEO,
            MediaPurpose.COMPANY_LOGO,
            MediaPurpose.COMPANY_GALLERY,
        }
        if (
            data.status == MediaStatus.APPROVED
            and asset.purpose in public_purposes
        ):
            asset.visibility = MediaVisibility.PUBLIC
        else:
            asset.visibility = MediaVisibility.PRIVATE

        asset.reviewed_by = current_user.id
        asset.reviewed_at = now
        asset.rejection_reason = rejection_reason

        # Automatically select an approved avatar as the owner's profile photo.
        if (
            data.status == MediaStatus.APPROVED
            and asset.purpose == MediaPurpose.WORKER_AVATAR
        ):
            photo_owner = db.get(User, asset.owner_user_id)
            if photo_owner is not None:
                photo_owner.profile_photo_id = asset.id
                db.add(
                    AuditLog(
                        actor_user_id=current_user.id,
                        target_user_id=photo_owner.id,
                        action="profile_photo.auto_selected",
                        details={"media_id": asset.id},
                    )
                )

        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                target_user_id=asset.owner_user_id,
                action=(
                    "media.approved"
                    if data.status == MediaStatus.APPROVED
                    else "media.rejected"
                ),
                details={
                    "media_id": asset.id,
                    "purpose": asset.purpose.value,
                    "status": data.status.value,
                    "rejection_reason": rejection_reason,
                },
            )
        )

        db.commit()
        db.refresh(asset)
        return asset

    except HTTPException:
        db.rollback()
        raise
    except Exception:
        db.rollback()
        raise
