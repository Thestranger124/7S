"""add password reset challenges

Revision ID: a91c7e3b5d20
Revises: e7a4c91d2b60
"""

from alembic import op
import sqlalchemy as sa

revision = "a91c7e3b5d20"
down_revision = "e7a4c91d2b60"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("token_version", sa.Integer(), nullable=False, server_default=sa.text("0")))
    op.create_table(
        "password_reset_challenges",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column("user_id", sa.String(length=36), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("channel", sa.String(length=10), nullable=False),
        sa.Column("token_hash", sa.String(length=255), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_password_reset_user_channel", "password_reset_challenges", ["user_id", "channel"])
    op.create_index("ix_password_reset_expires_at", "password_reset_challenges", ["expires_at"])


def downgrade():
    op.drop_index("ix_password_reset_expires_at", table_name="password_reset_challenges")
    op.drop_index("ix_password_reset_user_channel", table_name="password_reset_challenges")
    op.drop_table("password_reset_challenges")
    op.drop_column("users", "token_version")
