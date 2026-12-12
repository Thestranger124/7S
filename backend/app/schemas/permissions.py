from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field

from backend.app.models import UserRole


class PermissionAssignmentRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    permissions: list[str] = Field(default_factory=list, max_length=9)


class UserPermissionResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    user_id: str
    permission_key: str
    granted_by: str | None
    granted_at: datetime


class MyPermissionsResponse(BaseModel):
    user_id: str
    role: UserRole
    permissions: list[str]
