"""link application to private resume media

Revision ID: 28c4f7a91d30
Revises: 17a3ce5a4639
Create Date: 2026-12-14
"""

from alembic import op
import sqlalchemy as sa

revision = "28c4f7a91d30"
down_revision = "17a3ce5a4639"
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table("job_applications") as batch_op:
        batch_op.add_column(
            sa.Column("resume_media_id", sa.String(length=36), nullable=True)
        )
        batch_op.create_foreign_key(
            "fk_job_applications_resume_media_id_media_assets",
            "media_assets",
            ["resume_media_id"],
            ["id"],
            ondelete="SET NULL",
        )
        batch_op.create_index(
            "ix_job_applications_resume_media_id",
            ["resume_media_id"],
        )


def downgrade():
    with op.batch_alter_table("job_applications") as batch_op:
        batch_op.drop_index("ix_job_applications_resume_media_id")
        batch_op.drop_constraint(
            "fk_job_applications_resume_media_id_media_assets",
            type_="foreignkey",
        )
        batch_op.drop_column("resume_media_id")
