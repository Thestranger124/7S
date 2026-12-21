"""add remote TUS upload URL to media upload sessions

Revision ID: e7a4c91d2b60
Revises: d62ee28e234b
Create Date: 2026-12-20
"""

from alembic import op
import sqlalchemy as sa

revision = "e7a4c91d2b60"
down_revision = "d62ee28e234b"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "media_upload_sessions",
        sa.Column("tus_upload_url", sa.String(length=2000), nullable=True),
    )


def downgrade():
    op.drop_column("media_upload_sessions", "tus_upload_url")
