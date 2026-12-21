"""Add user profile photo reference."""

from alembic import op
import sqlalchemy as sa

revision = "9c2f6a1d8b40"
down_revision = "8b7e2c4d1a90"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("profile_photo_id", sa.String(length=36), nullable=True),
    )
    op.create_index(
        "ix_users_profile_photo_id",
        "users",
        ["profile_photo_id"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index("ix_users_profile_photo_id", table_name="users")
    op.drop_column("users", "profile_photo_id")
