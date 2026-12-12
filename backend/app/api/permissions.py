from fastapi import APIRouter, Depends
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
from backend.app.schemas.permissions import MyPermissionsResponse

router = APIRouter(prefix="/api/v1/permissions", tags=["Permissions"])


@router.get("/me", response_model=MyPermissionsResponse)
def get_my_permissions(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if current_user.role == UserRole.OWNER:
        permissions = list(AVAILABLE_PERMISSIONS)

    elif current_user.role in (UserRole.ADMIN, UserRole.STAFF):
        permissions = list(
            db.scalars(
                select(UserPermission.permission_key)
                .where(UserPermission.user_id == current_user.id)
                .order_by(UserPermission.permission_key)
            ).all()
        )

    else:
        permissions = []

    return MyPermissionsResponse(
        user_id=current_user.id,
        role=current_user.role,
        permissions=permissions,
    )
