from datetime import datetime
from enum import Enum

from pydantic import BaseModel, ConfigDict, Field

from backend.app.models.application import ApplicationStatus


class ApplicationCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    job_id: str = Field(min_length=36, max_length=36)
    resume_text: str | None = Field(default=None, max_length=30000)
    resume_media_id: str | None = Field(default=None, min_length=36, max_length=36)
    cover_letter: str | None = Field(default=None, max_length=10000)


class ApplicationReviewStatus(str, Enum):
    REVIEWING = "reviewing"
    SHORTLISTED = "shortlisted"
    REJECTED = "rejected"
    HIRED = "hired"


class ApplicationReviewRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: ApplicationReviewStatus
    employer_note: str | None = Field(default=None, max_length=5000)


class ApplicationResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    job_id: str
    job_title: str | None = None
    worker_full_name: str | None = None
    resume_text: str | None
    resume_media_id: str | None
    cover_letter: str | None
    status: ApplicationStatus
    employer_note: str | None
    reviewed_at: datetime | None
    created_at: datetime
    updated_at: datetime
