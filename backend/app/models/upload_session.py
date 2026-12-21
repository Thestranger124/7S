from datetime import datetime, timezone
from enum import Enum
from uuid import uuid4

from sqlalchemy import DateTime, Enum as SQLAlchemyEnum, ForeignKey, Index, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from backend.app.core.database import Base


class UploadSessionStatus(str, Enum):
    PENDING = "pending"
    COMPLETED = "completed"
    FAILED = "failed"
    EXPIRED = "expired"


class UploadSession(Base):
    __tablename__ = "media_upload_sessions"

    __table_args__ = (
        Index("ix_media_upload_sessions_owner_status", "owner_user_id", "status"),
        Index("ix_media_upload_sessions_expires_at", "expires_at"),
    )

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid4())
    )
    owner_user_id: Mapped[str] = mapped_column(
        String(36), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    company_id: Mapped[str | None] = mapped_column(
        String(36), ForeignKey("companies.id", ondelete="SET NULL"), nullable=True
    )
    object_path: Mapped[str] = mapped_column(String(1000), unique=True, nullable=False)
    tus_upload_url: Mapped[str | None] = mapped_column(String(2000), nullable=True)
    bucket: Mapped[str] = mapped_column(String(100), nullable=False)
    original_filename: Mapped[str] = mapped_column(String(255), nullable=False)
    mime_type: Mapped[str] = mapped_column(String(150), nullable=False)
    size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    purpose: Mapped[str] = mapped_column(String(50), nullable=False)
    caption: Mapped[str | None] = mapped_column(String(2000), nullable=True)
    alt_text: Mapped[str | None] = mapped_column(String(500), nullable=True)
    status: Mapped[UploadSessionStatus] = mapped_column(
        SQLAlchemyEnum(
            UploadSessionStatus,
            name="media_upload_session_status",
            values_callable=lambda enum: [item.value for item in enum],
        ),
        default=UploadSessionStatus.PENDING,
        nullable=False,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
