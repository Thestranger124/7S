"""Add user profile completion fields."""

from alembic import op
import sqlalchemy as sa

revision = "8b7e2c4d1a90"
down_revision = "6e91b4c7d203"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("users", sa.Column("phone_number", sa.String(30), nullable=True))
    op.add_column("users", sa.Column("address", sa.String(500), nullable=True))
    op.add_column("users", sa.Column("skills", sa.Text(), nullable=True))
    op.add_column("users", sa.Column("experience", sa.Text(), nullable=True))
    op.add_column("users", sa.Column("education", sa.Text(), nullable=True))


def downgrade() -> None:
    op.drop_column("users", "education")
    op.drop_column("users", "experience")
    op.drop_column("users", "skills")
    op.drop_column("users", "address")
    op.drop_column("users", "phone_number")
