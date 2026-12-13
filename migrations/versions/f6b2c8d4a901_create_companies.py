"""Create companies table.

Revision ID: f6b2c8d4a901
Revises: e4a9b7c2d631
"""

import sqlalchemy as sa
from alembic import op

revision = "f6b2c8d4a901"
down_revision = "e4a9b7c2d631"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "companies",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column(
            "owner_id",
            sa.String(length=36),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("name", sa.String(length=200), nullable=False),
        sa.Column("business_type", sa.String(length=100), nullable=False),
        sa.Column("address", sa.String(length=500), nullable=False),
        sa.Column("phone", sa.String(length=30), nullable=False),
        sa.Column("contact_email", sa.String(length=320), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("logo_url", sa.String(length=2048), nullable=True),
        sa.Column("status", sa.String(length=8), nullable=False),
        sa.Column(
            "reviewed_by",
            sa.String(length=36),
            sa.ForeignKey("users.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("reviewed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("rejection_reason", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
    )

    op.create_index(
        "ix_companies_owner_id",
        "companies",
        ["owner_id"],
    )
    op.create_index(
        "ix_companies_status",
        "companies",
        ["status"],
    )


def downgrade():
    op.drop_index("ix_companies_status", table_name="companies")
    op.drop_index("ix_companies_owner_id", table_name="companies")
    op.drop_table("companies")
