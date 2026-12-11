from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.core.database import get_db
from backend.app.core.permissions import require_owner
from backend.app.models import AuditLog, User, UserRole
from backend.app.schemas.owner import (
    AuditLogResponse,
    OwnerUserResponse,
    UpdateUserRoleRequest,
    UpdateUserStatusRequest,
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
