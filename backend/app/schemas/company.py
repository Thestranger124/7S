from datetime import datetime
from enum import Enum

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from backend.app.models.company import CompanyStatus


class CompanyCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(min_length=2, max_length=200)
    business_type: str = Field(min_length=2, max_length=100)
    address: str = Field(min_length=5, max_length=500)
    phone: str = Field(min_length=6, max_length=30)
    contact_email: EmailStr
    description: str | None = Field(default=None, max_length=5000)
    logo_url: str | None = Field(default=None, max_length=2048)


class CompanyResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    owner_id: str
    name: str
    business_type: str
    address: str
    phone: str
    contact_email: EmailStr
    description: str | None
    logo_url: str | None
    status: CompanyStatus
    reviewed_by: str | None
    reviewed_at: datetime | None
    rejection_reason: str | None
    created_at: datetime
    updated_at: datetime


class PublicCompanyResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    business_type: str
    address: str
    description: str | None
    logo_url: str | None
    created_at: datetime


class CompanyReviewStatus(str, Enum):
    APPROVED = "approved"
    REJECTED = "rejected"


class CompanyReviewRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: CompanyReviewStatus
    rejection_reason: str | None = Field(default=None, min_length=3, max_length=2000)
