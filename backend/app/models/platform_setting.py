from datetime import datetime, timezone

from sqlalchemy import DateTime, ForeignKey, JSON, String
from sqlalchemy.orm import Mapped, mapped_column

from backend.app.core.database import Base


DEFAULT_PLATFORM_SETTINGS = {
    "service_fee_percent": 0.0,
    "employer_commission_percent": 0.0,
    "worker_commission_percent": 0.0,
    "free_plan_enabled": True,
    "premium_plan_enabled": True,
    "maintenance_mode": False,
    "employer_registration_enabled": True,
    "job_auto_approval_enabled": False,
    "max_total_users": 0,
    "max_workers": 0,
    "max_employers": 0,
}


class PlatformSetting(Base):
    __tablename__ = "platform_settings"

    id: Mapped[str] = mapped_column(String(36), primary_key=True)
    setting_key: Mapped[str] = mapped_column(
        String(100), unique=True, nullable=False
    )
    setting_value: Mapped[object] = mapped_column(JSON, nullable=False)
    updated_by: Mapped[str | None] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
