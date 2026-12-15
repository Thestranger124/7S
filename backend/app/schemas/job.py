from datetime import datetime
from enum import Enum

from pydantic import BaseModel, ConfigDict, Field, model_validator

from backend.app.models.job import JobStatus


class JobCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    company_id: str = Field(min_length=36, max_length=36)
    title: str = Field(min_length=3, max_length=200)
    description: str = Field(min_length=20, max_length=20000)
    location: str = Field(min_length=2, max_length=300)
    employment_type: str = Field(min_length=2, max_length=50)
    requirements: str | None = Field(default=None, max_length=10000)
    salary_min: float | None = Field(default=None, ge=0)
    salary_max: float | None = Field(default=None, ge=0)
    salary_currency: str = Field(default="MMK", min_length=3, max_length=10)

    @model_validator(mode="after")
    def validate_salary_range(self):
        if (
            self.salary_min is not None
            and self.salary_max is not None
            and self.salary_max < self.salary_min
        ):
            raise ValueError("salary_max must be greater than or equal to salary_min")
        return self


class JobUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: str | None = Field(default=None, min_length=3, max_length=200)
    description: str | None = Field(default=None, min_length=20, max_length=20000)
    location: str | None = Field(default=None, min_length=2, max_length=300)
    employment_type: str | None = Field(default=None, min_length=2, max_length=50)
    requirements: str | None = Field(default=None, max_length=10000)
    salary_min: float | None = Field(default=None, ge=0)
    salary_max: float | None = Field(default=None, ge=0)
    salary_currency: str | None = Field(default=None, min_length=3, max_length=10)
    is_active: bool | None = None

    @model_validator(mode="after")
    def validate_salary_range(self):
        if (
            self.salary_min is not None
            and self.salary_max is not None
            and self.salary_max < self.salary_min
        ):
            raise ValueError("salary_max must be greater than or equal to salary_min")
        return self


class JobResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    company_id: str
    employer_user_id: str
    title: str
    description: str
    location: str
    employment_type: str
    requirements: str | None
    salary_min: float | None
    salary_max: float | None
    salary_currency: str
    status: JobStatus
    is_active: bool
    reviewed_by: str | None
    reviewed_at: datetime | None
    rejection_reason: str | None
    created_at: datetime
    updated_at: datetime


class PublicJobResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    company_id: str
    title: str
    description: str
    location: str
    employment_type: str
    requirements: str | None
    salary_min: float | None
    salary_max: float | None
    salary_currency: str
    created_at: datetime


class JobReviewStatus(str, Enum):
    APPROVED = "approved"
    REJECTED = "rejected"


class JobReviewRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: JobReviewStatus
    rejection_reason: str | None = Field(default=None, min_length=3, max_length=2000)
