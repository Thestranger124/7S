"""add worker_video to media_purpose enum

Revision ID: 3c8f6a1d9b20
Revises: 28c4f7a91d30
Create Date: 2026-12-17
"""

from alembic import op

revision = "3c8f6a1d9b20"
down_revision = "28c4f7a91d30"
branch_labels = None
depends_on = None


def upgrade():
    bind = op.get_bind()

    if bind.dialect.name != "postgresql":
        return

    op.execute(
        "ALTER TYPE media_purpose "
        "ADD VALUE IF NOT EXISTS 'worker_video'"
    )


def downgrade():
    # PostgreSQL enum values are intentionally not removed.
    # Removing an enum value can break existing records.
    pass
