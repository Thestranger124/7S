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
    op.add_column(
        "job_applications",
        sa.Column("resume_media_id", sa.String(length=36), nullable=True),
    )
    op.create_foreign_key(
        "fk_job_applications_resume_media_id_media_assets",
        "job_applications",
        "media_assets",
        ["resume_media_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index(
        "ix_job_applications_resume_media_id",
        "job_applications",
        ["resume_media_id"],
    )


def downgrade():
    op.drop_index(
        "ix_job_applications_resume_media_id",
        table_name="job_applications",
    )
    op.drop_constraint(
        "fk_job_applications_resume_media_id_media_assets",
        "job_applications",
        type_="foreignkey",
    )
    op.drop_column("job_applications", "resume_media_id")
