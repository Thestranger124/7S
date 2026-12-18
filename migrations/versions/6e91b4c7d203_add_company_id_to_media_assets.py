"""Attach company media to its company.

Revision ID: 6e91b4c7d203
Revises: 4d7a2c9e1b60
"""

from alembic import op
import sqlalchemy as sa

revision = "6e91b4c7d203"
down_revision = "4d7a2c9e1b60"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("media_assets", sa.Column("company_id", sa.String(length=36), nullable=True))
    op.create_foreign_key(
        "fk_media_assets_company_id_companies",
        "media_assets",
        "companies",
        ["company_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index("ix_media_assets_company_id", "media_assets", ["company_id"])


def downgrade() -> None:
    op.drop_index("ix_media_assets_company_id", table_name="media_assets")
    op.drop_constraint("fk_media_assets_company_id_companies", "media_assets", type_="foreignkey")
    op.drop_column("media_assets", "company_id")
