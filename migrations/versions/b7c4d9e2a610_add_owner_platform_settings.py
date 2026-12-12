"""Add Owner platform settings.

Revision ID: b7c4d9e2a610
Revises: 89921ef506b8
"""

from uuid import uuid4

import sqlalchemy as sa
from alembic import op


revision = "b7c4d9e2a610"
down_revision = "89921ef506b8"
branch_labels = None
depends_on = None


DEFAULT_SETTINGS = {
    "service_fee_percent": 0.0,
    "employer_commission_percent": 0.0,
    "worker_commission_percent": 0.0,
    "free_plan_enabled": True,
    "premium_plan_enabled": True,
    "maintenance_mode": False,
    "employer_registration_enabled": True,
    "job_auto_approval_enabled": False,
}


def upgrade():
    op.create_table(
        "platform_settings",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("setting_key", sa.String(length=100), nullable=False),
        sa.Column("setting_value", sa.JSON(), nullable=False),
        sa.Column("updated_by", sa.String(length=36), nullable=True),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["updated_by"],
            ["users.id"],
            ondelete="SET NULL",
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("setting_key"),
    )

    settings_table = sa.table(
        "platform_settings",
        sa.column("id", sa.String()),
        sa.column("setting_key", sa.String()),
        sa.column("setting_value", sa.JSON()),
        sa.column("updated_by", sa.String()),
    )

    op.bulk_insert(
        settings_table,
        [
            {
                "id": str(uuid4()),
                "setting_key": key,
                "setting_value": value,
                "updated_by": None,
            }
            for key, value in DEFAULT_SETTINGS.items()
        ],
    )


def downgrade():
    op.drop_table("platform_settings")
