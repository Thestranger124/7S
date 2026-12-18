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
    company_id: str | None = None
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
    rejection_reason: str | None = None
    created_at: datetime
    updated_at: datetime


class OwnerMediaAssetResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    owner_user_id: str
    company_id: str | None = None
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
    reviewed_by: str | None
    reviewed_at: datetime | None
    rejection_reason: str | None
    created_at: datetime
    updated_at: datetime


class MediaReviewRequest(BaseModel):
    status: MediaStatus
    rejection_reason: str | None = None


class MediaPreviewResponse(BaseModel):
    signed_url: str
    expires_in: int
