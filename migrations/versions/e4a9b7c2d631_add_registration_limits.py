"""Add Owner-managed registration limits.

Revision ID: e4a9b7c2d631
Revises: c8f31a6d902e
"""
from datetime import datetime, timezone
from uuid import uuid4

import sqlalchemy as sa
from alembic import op

revision = "e4a9b7c2d631"
down_revision = "c8f31a6d902e"
branch_labels = None
depends_on = None

SETTING_KEYS = (
    "max_total_users",
    "max_workers",
    "max_employers",
)


def upgrade():
    settings_table = sa.table(
        "platform_settings",
        sa.column("id", sa.String(length=36)),
        sa.column("setting_key", sa.String(length=100)),
        sa.column("setting_value", sa.JSON()),
        sa.column("updated_by", sa.String(length=36)),
        sa.column("updated_at", sa.DateTime(timezone=True)),
    )

    bind = op.get_bind()
    existing = set(
        bind.execute(
            sa.select(settings_table.c.setting_key).where(
                settings_table.c.setting_key.in_(SETTING_KEYS)
            )
        ).scalars()
    )

    op.bulk_insert(
        settings_table,
        [
            {
                "id": str(uuid4()),
                "setting_key": key,
                "setting_value": 0,
                "updated_by": None,
                "updated_at": datetime.now(timezone.utc),
            }
            for key in SETTING_KEYS
            if key not in existing
        ],
    )


def downgrade():
    settings_table = sa.table(
        "platform_settings",
        sa.column("setting_key", sa.String(length=100)),
    )
    op.execute(
        sa.delete(settings_table).where(
            settings_table.c.setting_key.in_(SETTING_KEYS)
        )
    )
