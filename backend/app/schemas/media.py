from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field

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


class MediaUploadInitRequest(BaseModel):
    original_filename: str = Field(min_length=1, max_length=255)
    size_bytes: int = Field(gt=0, le=2147483647)
    mime_type: str = Field(min_length=1, max_length=150)
    purpose: MediaPurpose
    company_id: str | None = None
    caption: str | None = Field(default=None, max_length=2000)
    alt_text: str | None = Field(default=None, max_length=500)


class MediaUploadInitResponse(BaseModel):
    upload_id: str
    tus_endpoint: str
    chunk_size: int
    expires_at: datetime


class MediaUploadFinalizeRequest(BaseModel):
    upload_id: str = Field(min_length=36, max_length=36)
