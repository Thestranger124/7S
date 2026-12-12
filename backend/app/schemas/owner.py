from datetime import datetime

from pydantic import BaseModel, ConfigDict

from backend.app.models import UserRole


class OwnerUserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    email: str
    full_name: str
    role: UserRole
    is_active: bool
    created_at: datetime


class UpdateUserRoleRequest(BaseModel):
    role: UserRole


class UpdateUserStatusRequest(BaseModel):
    is_active: bool


class AuditLogResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    actor_user_id: str
    target_user_id: str | None
    action: str
    details: dict
    created_at: datetime


class UpdatePlatformSettingRequest(BaseModel):
    value: object


class PlatformSettingResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    setting_key: str
    setting_value: object
    updated_by: str | None
    updated_at: datetime
