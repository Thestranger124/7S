from datetime import datetime

from pydantic import BaseModel, ConfigDict

from backend.app.models.media_asset import (
    MediaPurpose,
    MediaStatus,
    MediaVisibility,
)


class MediaAssetResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    owner_user_id: str
    bucket: str
    object_path: str
    original_filename: str
    mime_type: str
    size_bytes: int
    purpose: MediaPurpose
    visibility: MediaVisibility
    status: MediaStatus
    caption: str | None
    alt_text: str | None
    created_at: datetime
    updated_at: datetime
