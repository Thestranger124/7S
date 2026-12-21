"""Add normalized phone number lookup."""

from alembic import op
import sqlalchemy as sa


revision = "b3c8d1e5f702"
down_revision = "a91c7e3b5d20"
branch_labels = None
depends_on = None


def _normalize_phone(value: str) -> str | None:
    digits = "".join(char for char in value.strip() if char.isdigit())

    if digits.startswith("00"):
        digits = digits[2:]
    elif digits.startswith("09"):
        digits = "95" + digits[1:]
    elif digits.startswith("959"):
        pass
    elif digits.startswith("9") and len(digits) == 10:
        digits = "95" + digits
    else:
        return None

    if not 8 <= len(digits) <= 15:
        return None

    return "+" + digits


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("phone_number_normalized", sa.String(length=16), nullable=True),
    )
    op.create_index(
        "ix_users_phone_number_normalized",
        "users",
        ["phone_number_normalized"],
        unique=False,
    )

    users = sa.table(
        "users",
        sa.column("id", sa.String(length=36)),
        sa.column("phone_number", sa.String(length=30)),
        sa.column("phone_number_normalized", sa.String(length=16)),
    )

    connection = op.get_bind()
    rows = connection.execute(
        sa.select(users.c.id, users.c.phone_number).where(
            users.c.phone_number.is_not(None)
        )
    ).mappings()

    for row in rows:
        normalized = _normalize_phone(row["phone_number"])
        if normalized is not None:
            connection.execute(
                users.update()
                .where(users.c.id == row["id"])
                .values(phone_number_normalized=normalized)
            )


def downgrade() -> None:
    op.drop_index("ix_users_phone_number_normalized", table_name="users")
    op.drop_column("users", "phone_number_normalized")
