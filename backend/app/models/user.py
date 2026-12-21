from datetime import datetime, timezone
from enum import Enum
from uuid import uuid4

from sqlalchemy import Boolean, DateTime, Enum as SQLAlchemyEnum
from sqlalchemy import String, Text
from sqlalchemy.orm import Mapped, mapped_column, validates

from backend.app.core.database import Base
from backend.app.services.phone import normalize_phone


class UserRole(str, Enum):
    OWNER = "owner"
    ADMIN = "admin"
    STAFF = "staff"
    EMPLOYER = "employer"
    WORKER = "worker"


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid4()),
    )
    email: Mapped[str] = mapped_column(
        String(320),
        unique=True,
        index=True,
        nullable=False,
    )
    password_hash: Mapped[str] = mapped_column(
        String(255),
        nullable=False,
    )
    full_name: Mapped[str] = mapped_column(
        String(150),
        nullable=False,
    )
    phone_number: Mapped[str | None] = mapped_column(String(30), nullable=True)
    phone_number_normalized: Mapped[str | None] = mapped_column(
        String(16), nullable=True, index=True
    )
    address: Mapped[str | None] = mapped_column(String(500), nullable=True)
    skills: Mapped[str | None] = mapped_column(Text, nullable=True)
    experience: Mapped[str | None] = mapped_column(Text, nullable=True)
    education: Mapped[str | None] = mapped_column(Text, nullable=True)
    profile_photo_id: Mapped[str | None] = mapped_column(String(36), nullable=True, index=True)

    role: Mapped[UserRole] = mapped_column(
        SQLAlchemyEnum(
            UserRole,
            name="user_role",
            values_callable=lambda enum: [item.value for item in enum],
        ),
        default=UserRole.WORKER,
        nullable=False,
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )
    token_version: Mapped[int] = mapped_column(
        default=0,
        nullable=False,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )

    @validates("phone_number")
    def normalize_phone_number(self, key: str, value: str | None) -> str | None:
        self.phone_number_normalized = normalize_phone(value) if value else None
        return value

    @property
    def missing_fields(self) -> list[str]:
        if self.role == UserRole.WORKER:
            required = {
                "full_name": self.full_name,
                "phone_number": self.phone_number,
                "address": self.address,
                "skills": self.skills,
                "experience": self.experience,
                "education": self.education,
            }
        elif self.role == UserRole.EMPLOYER:
            required = {
                "full_name": self.full_name,
                "phone_number": self.phone_number,
            }
        else:
            return []

        return [
            field for field, value in required.items()
            if not value or not value.strip()
        ]

    @property
    def profile_complete(self) -> bool:
        return len(self.missing_fields) == 0
