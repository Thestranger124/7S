from datetime import datetime
from enum import Enum

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    ValidationInfo,
    field_validator,
    model_validator,
)

from backend.app.models.company import CompanyStatus


_COMPANY_TEXT_FIELDS = (
    "name",
    "business_type",
    "address",
    "phone",
    "contact_email",
    "description",
    "logo_url",
)
_OPTIONAL_COMPANY_TEXT_FIELDS = {"description", "logo_url"}
_PLACEHOLDER_VALUES = {
    "string",
    "test",
    "null",
    "undefined",
    "none",
    "n/a",
    "na",
    "unknown",
    "placeholder",
    "your company name",
    "company name",
    "your business type",
    "business type",
    "your address",
    "address",
    "your phone",
    "phone number",
    "example",
    "sample",
    "demo",
    "lorem ipsum",
}


def _normalize_company_text(value: object, info: ValidationInfo) -> object:
    if value is None or not isinstance(value, str):
        return value

    normalized = value.strip()
    if not normalized:
        if info.field_name in _OPTIONAL_COMPANY_TEXT_FIELDS:
            return None
        raise ValueError(f"{info.field_name} cannot be blank.")

    if normalized.casefold() in _PLACEHOLDER_VALUES:
        raise ValueError(f"{info.field_name} must not be a placeholder value.")

    return normalized


class CompanyCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(min_length=2, max_length=200)
    business_type: str = Field(min_length=2, max_length=100)
    address: str = Field(min_length=5, max_length=500)
    phone: str = Field(min_length=6, max_length=30)
    contact_email: EmailStr
    description: str | None = Field(default=None, max_length=5000)
    logo_url: str | None = Field(default=None, max_length=2048)

    @field_validator(*_COMPANY_TEXT_FIELDS, mode="before")
    @classmethod
    def normalize_company_text(cls, value: object, info: ValidationInfo) -> object:
        return _normalize_company_text(value, info)


class CompanyUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str | None = Field(default=None, min_length=2, max_length=200)
    business_type: str | None = Field(default=None, min_length=2, max_length=100)
    address: str | None = Field(default=None, min_length=5, max_length=500)
    phone: str | None = Field(default=None, min_length=6, max_length=30)
    contact_email: EmailStr | None = None
    description: str | None = Field(default=None, max_length=5000)
    logo_url: str | None = Field(default=None, max_length=2048)

    @field_validator(*_COMPANY_TEXT_FIELDS, mode="before")
    @classmethod
    def normalize_company_text(cls, value: object, info: ValidationInfo) -> object:
        return _normalize_company_text(value, info)

    @model_validator(mode="after")
    def require_update_fields(self):
        if not self.model_fields_set:
            raise ValueError("At least one company field must be provided.")
        return self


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

    @field_validator("rejection_reason", mode="before")
    @classmethod
    def normalize_rejection_reason(cls, value: object) -> object:
        if value is None:
            return None
        if not isinstance(value, str):
            return value
        normalized = " ".join(value.split())
        if not normalized:
            raise ValueError("rejection_reason cannot be blank.")
        return normalized


class CompanyCorrectionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    reason: str = Field(min_length=12, max_length=2000)

    @field_validator("reason", mode="before")
    @classmethod
    def normalize_reason(cls, value: object) -> object:
        if not isinstance(value, str):
            return value

        normalized = " ".join(value.split())
        if not normalized:
            raise ValueError("reason cannot be blank.")
        if normalized.casefold() in _PLACEHOLDER_VALUES or normalized.casefold() in {
            "reason",
            "correction needed",
            "please correct",
            "fix this",
            "update this",
        }:
            raise ValueError("reason must be a meaningful correction reason.")
        if sum(character.isalnum() for character in normalized) < 6:
            raise ValueError("reason must contain at least six letters or numbers.")
        return normalized
