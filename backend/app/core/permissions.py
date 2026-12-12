from collections.abc import Callable

from fastapi import Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.api.auth import get_current_user
from backend.app.core.database import get_db
from backend.app.models import (
    AVAILABLE_PERMISSIONS,
    User,
    UserPermission,
    UserRole,
)


def require_roles(*allowed_roles: UserRole) -> Callable:
    def role_checker(
        current_user: User = Depends(get_current_user),
    ) -> User:
        if current_user.role not in allowed_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You do not have permission to access this resource.",
            )
        return current_user

    return role_checker


def require_owner(
    current_user: User = Depends(get_current_user),
) -> User:
    if current_user.role != UserRole.OWNER:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Owner access required.",
        )
    return current_user


def require_permission(permission_key: str) -> Callable:
    def permission_checker(
        current_user: User = Depends(get_current_user),
        db: Session = Depends(get_db),
    ) -> User:
        if permission_key not in AVAILABLE_PERMISSIONS:
            raise RuntimeError(f"Unknown permission: {permission_key}")

        if current_user.role == UserRole.OWNER:
            return current_user

        if current_user.role not in (UserRole.ADMIN, UserRole.STAFF):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This role cannot use administrative permissions.",
            )

        granted = db.scalar(
            select(UserPermission.id).where(
                UserPermission.user_id == current_user.id,
                UserPermission.permission_key == permission_key,
            )
        )

        if granted is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Required permission not granted.",
            )

        return current_user

    return permission_checker
