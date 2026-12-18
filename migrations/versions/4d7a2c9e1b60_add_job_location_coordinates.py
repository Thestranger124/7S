"""Add optional GPS coordinates to jobs.

Revision ID: 4d7a2c9e1b60
Revises: 3c8f6a1d9b20
"""

from alembic import op
import sqlalchemy as sa

revision = "4d7a2c9e1b60"
down_revision = "3c8f6a1d9b20"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("jobs", sa.Column("latitude", sa.Float(), nullable=True))
    op.add_column("jobs", sa.Column("longitude", sa.Float(), nullable=True))


def downgrade() -> None:
    op.drop_column("jobs", "longitude")
    op.drop_column("jobs", "latitude")
