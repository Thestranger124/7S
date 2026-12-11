from getpass import getpass
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from email_validator import validate_email, EmailNotValidError
from sqlalchemy import select, func

from backend.app.core.database import SessionLocal
from backend.app.core.security import hash_password
from backend.app.models import User, UserRole


def main():
    db = SessionLocal()

    try:
        owner_count = db.scalar(
            select(func.count())
            .select_from(User)
            .where(User.role == UserRole.OWNER)
        )

        if owner_count:
            print("ERROR: An Owner account already exists.")
            print("Owner bootstrap is disabled.")
            return

        email = input("Owner email: ").strip().lower()

        try:
            email = validate_email(
                email,
                check_deliverability=False,
            ).normalized
        except EmailNotValidError:
            print("ERROR: Invalid email address.")
            return

        existing = db.scalar(
            select(User).where(User.email == email)
        )

        if existing:
            print("ERROR: This email is already registered.")
            return

        full_name = input("Owner full name: ").strip()

        if len(full_name) < 2 or len(full_name) > 150:
            print("ERROR: Name must be 2-150 characters.")
            return

        password = getpass("Owner password (minimum 12 characters): ")

        if len(password) < 12 or len(password) > 128:
            print("ERROR: Password must be 12-128 characters.")
            return

        confirmation = getpass("Confirm password: ")

        if password != confirmation:
            print("ERROR: Passwords do not match.")
            return

        owner = User(
            email=email,
            full_name=full_name,
            password_hash=hash_password(password),
            role=UserRole.OWNER,
            is_active=True,
        )

        db.add(owner)
        db.commit()

        print("\nSUCCESS: Initial Owner account created.")
        print("Email:", owner.email)
        print("Role:", owner.role.value)
        print("Password: [HIDDEN]")

    except Exception:
        db.rollback()
        print("ERROR: Owner creation failed.")
        raise
    finally:
        db.close()


if __name__ == "__main__":
    main()
