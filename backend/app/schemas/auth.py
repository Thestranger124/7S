from pydantic import BaseModel, ConfigDict, EmailStr, Field, model_validator, field_validator

from backend.app.services.phone import normalize_phone


class RegisterRequest(BaseModel):
    email: EmailStr
    full_name: str = Field(min_length=2, max_length=150)
    password: str = Field(min_length=12, max_length=128)


class LoginRequest(BaseModel):
    identifier: str | None = Field(default=None, min_length=3, max_length=320)
    email: EmailStr | None = None
    password: str = Field(min_length=1, max_length=128)

    @model_validator(mode="after")
    def validate_login_identifier(self):
        if bool(self.identifier) == bool(self.email):
            raise ValueError("Provide exactly one email or phone number")
        if self.identifier is not None and not self.identifier.strip():
            raise ValueError("Login identifier cannot be empty")
        return self


class UserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    email: EmailStr
    full_name: str
    role: str
    is_active: bool
    phone_number: str | None = None
    address: str | None = None
    skills: str | None = None
    experience: str | None = None
    education: str | None = None
    profile_photo_id: str | None = None
    profile_complete: bool = False
    missing_fields: list[str] = Field(default_factory=list)


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserResponse



class ProfileUpdateRequest(BaseModel):
    full_name: str | None = Field(default=None, min_length=2, max_length=150)
    phone_number: str | None = Field(default=None, max_length=30)

    @field_validator("phone_number")
    @classmethod
    def validate_phone_number(cls, value: str | None) -> str | None:
        if value is not None and normalize_phone(value) is None:
            raise ValueError("Invalid phone number format")
        return value
    address: str | None = Field(default=None, max_length=500)
    skills: str | None = None
    experience: str | None = None
    education: str | None = None


class PasswordForgotRequest(BaseModel):
    identifier: str = Field(min_length=3, max_length=320)


class PhoneResetOtpRequest(BaseModel):
    phone_number: str = Field(min_length=8, max_length=30)
    otp: str = Field(pattern=r"^[0-9]{6}$")


class PasswordResetRequest(BaseModel):
    token: str = Field(min_length=20, max_length=200)
    new_password: str = Field(min_length=12, max_length=128)
