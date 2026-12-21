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
    with op.batch_alter_table("media_assets") as batch_op:
        batch_op.add_column(
            sa.Column("company_id", sa.String(length=36), nullable=True)
        )
        batch_op.create_foreign_key(
            "fk_media_assets_company_id_companies",
            "companies",
            ["company_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_index(
            "ix_media_assets_company_id",
            ["company_id"],
        )


def downgrade() -> None:
    with op.batch_alter_table("media_assets") as batch_op:
        batch_op.drop_index("ix_media_assets_company_id")
        batch_op.drop_constraint(
            "fk_media_assets_company_id_companies",
            type_="foreignkey",
        )
        batch_op.drop_column("company_id")
