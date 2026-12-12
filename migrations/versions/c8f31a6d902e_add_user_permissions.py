"""Add per-user permissions for Admin and Staff.

Revision ID: c8f31a6d902e
Revises: b7c4d9e2a610
"""

import sqlalchemy as sa
from alembic import op

revision = "c8f31a6d902e"
down_revision = "b7c4d9e2a610"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "user_permissions",
        sa.Column("id", sa.String(length=36), primary_key=True),
        sa.Column(
            "user_id",
            sa.String(length=36),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("permission_key", sa.String(length=100), nullable=False),
        sa.Column(
            "granted_by",
            sa.String(length=36),
            sa.ForeignKey("users.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column(
            "granted_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.UniqueConstraint(
            "user_id",
            "permission_key",
            name="uq_user_permissions_user_permission",
        ),
    )
    op.create_index(
        "ix_user_permissions_user_id",
        "user_permissions",
        ["user_id"],
    )


def downgrade():
    op.drop_index(
        "ix_user_permissions_user_id",
        table_name="user_permissions",
    )
    op.drop_table("user_permissions")
