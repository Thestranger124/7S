from datetime import datetime, timezone
from enum import Enum
from uuid import uuid4

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    Enum as SQLAlchemyEnum,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column

from backend.app.core.database import Base


class MediaPurpose(str, Enum):
    WORKER_AVATAR = "worker_avatar"
    WORKER_PORTFOLIO = "worker_portfolio"
    WORKER_VIDEO = "worker_video"
    RESUME = "resume"
    COMPANY_LOGO = "company_logo"
    COMPANY_GALLERY = "company_gallery"
    JOB_IMAGE = "job_image"
    JOB_VIDEO = "job_video"
    PLATFORM_AD = "platform_ad"
    SPONSOR_AD = "sponsor_ad"


class MediaVisibility(str, Enum):
    PRIVATE = "private"
    APPLICANTS_ONLY = "applicants_only"
    PUBLIC = "public"


class MediaStatus(str, Enum):
    PENDING = "pending"
    APPROVED = "approved"
    REJECTED = "rejected"


class MediaAsset(Base):
    __tablename__ = "media_assets"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid4())
    )
    owner_user_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    company_id: Mapped[str | None] = mapped_column(
        String(36), ForeignKey("companies.id", ondelete="SET NULL"), nullable=True
    )
    bucket: Mapped[str] = mapped_column(String(100), nullable=False)
    object_path: Mapped[str] = mapped_column(
        String(1000), unique=True, nullable=False
    )
    original_filename: Mapped[str] = mapped_column(
        String(255), nullable=False
    )
    mime_type: Mapped[str] = mapped_column(String(150), nullable=False)
    size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)

    purpose: Mapped[MediaPurpose] = mapped_column(
        SQLAlchemyEnum(
            MediaPurpose,
            name="media_purpose",
            values_callable=lambda enum: [item.value for item in enum],
        ),
        nullable=False,
    )
    visibility: Mapped[MediaVisibility] = mapped_column(
        SQLAlchemyEnum(
            MediaVisibility,
            name="media_visibility",
            values_callable=lambda enum: [item.value for item in enum],
        ),
        default=MediaVisibility.PRIVATE,
        nullable=False,
    )
    status: Mapped[MediaStatus] = mapped_column(
        SQLAlchemyEnum(
            MediaStatus,
            name="media_status",
            values_callable=lambda enum: [item.value for item in enum],
        ),
        default=MediaStatus.PENDING,
        nullable=False,
    )

    caption: Mapped[str | None] = mapped_column(Text, nullable=True)
    alt_text: Mapped[str | None] = mapped_column(String(500), nullable=True)

    reviewed_by: Mapped[str | None] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    reviewed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    rejection_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    deleted_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    __table_args__ = (
        CheckConstraint("size_bytes > 0", name="ck_media_assets_positive_size"),
        Index("ix_media_assets_owner_user_id", "owner_user_id"),
        Index("ix_media_assets_company_id", "company_id"),
        Index("ix_media_assets_purpose_status", "purpose", "status"),
        Index("ix_media_assets_visibility_status", "visibility", "status"),
    )
