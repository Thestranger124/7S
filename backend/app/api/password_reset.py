from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.core.config import settings
from backend.app.core.database import get_db
from backend.app.core.limiter import limiter
from backend.app.core.security import hash_password
from backend.app.models import User
from backend.app.models.password_reset import PasswordResetChallenge
from backend.app.schemas.auth import (
    PasswordForgotRequest,
    PhoneResetOtpRequest,
    PasswordResetRequest,
)
from backend.app.services.phone import normalize_phone
from backend.app.services.notifications import (
    send_password_reset_email,
    send_password_reset_sms,
)
from backend.app.services.password_reset import (
    generate_phone_otp,
    generate_reset_token,
    hash_phone_otp,
    hash_reset_token,
    verify_phone_otp,
)

router = APIRouter(prefix="/api/v1/auth", tags=["Password Recovery"])


def challenge_is_valid(challenge, now):
    expires_at = challenge.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    return challenge.consumed_at is None and expires_at > now


def generic_response():
    return {
        "message": (
            "If the account exists and recovery is available, "
            "instructions will be sent."
        )
    }


@router.post("/password/forgot")
@limiter.limit("3/minute")
def forgot_password(
    request: Request,
    data: PasswordForgotRequest,
    db: Session = Depends(get_db),
):
    identifier = data.identifier.strip()
    now = datetime.now(timezone.utc)

    if "@" in identifier:
        user = db.scalar(
            select(User)
            .where(User.email == identifier.lower())
            .with_for_update()
        )
        if user is None or not user.is_active or not settings.password_reset_base_url:
            return generic_response()

        latest_challenge = db.scalar(
            select(PasswordResetChallenge)
            .where(
                PasswordResetChallenge.user_id == user.id,
                PasswordResetChallenge.channel == "email",
            )
            .order_by(PasswordResetChallenge.created_at.desc())
            .limit(1)
            .with_for_update()
        )
        if latest_challenge is not None:
            created_at = latest_challenge.created_at
            if created_at.tzinfo is None:
                created_at = created_at.replace(tzinfo=timezone.utc)
            if now - created_at < timedelta(seconds=60):
                return generic_response()

        previous_challenges = db.scalars(
            select(PasswordResetChallenge).where(
                PasswordResetChallenge.user_id == user.id,
                PasswordResetChallenge.channel == "email",
                PasswordResetChallenge.consumed_at.is_(None),
            )
        ).all()
        for previous in previous_challenges:
            previous.consumed_at = now

        token = generate_reset_token()
        challenge = PasswordResetChallenge(
            user_id=user.id,
            channel="email",
            token_hash=hash_reset_token(token),
            expires_at=now + timedelta(minutes=20),
        )
        db.add(challenge)
        try:
            db.flush()
            reset_url = (
                settings.password_reset_base_url.rstrip("/")
                + "/reset-password?token="
                + token
            )
            result = send_password_reset_email(user.email, reset_url)
            if not result.sent:
                db.rollback()
                return generic_response()
            db.commit()
        except Exception:
            db.rollback()
        return generic_response()

    phone = normalize_phone(identifier)
    if phone is None or settings.password_reset_otp_secret is None:
        return generic_response()

    matches = db.scalars(
        select(User)
        .where(User.phone_number_normalized == phone)
        .with_for_update()
    ).all()
    if len(matches) != 1:
        return generic_response()

    user = matches[0]
    if not user.is_active:
        return generic_response()

    latest_challenge = db.scalar(
        select(PasswordResetChallenge)
        .where(
            PasswordResetChallenge.user_id == user.id,
            PasswordResetChallenge.channel == "phone",
        )
        .order_by(PasswordResetChallenge.created_at.desc())
        .limit(1)
        .with_for_update()
    )
    if latest_challenge is not None:
        created_at = latest_challenge.created_at
        if created_at.tzinfo is None:
            created_at = created_at.replace(tzinfo=timezone.utc)
        if now - created_at < timedelta(seconds=60):
            return generic_response()

    previous_challenges = db.scalars(
        select(PasswordResetChallenge).where(
            PasswordResetChallenge.user_id == user.id,
            PasswordResetChallenge.channel == "phone",
            PasswordResetChallenge.consumed_at.is_(None),
        )
    ).all()
    for previous in previous_challenges:
        previous.consumed_at = now

    otp = generate_phone_otp()
    challenge = PasswordResetChallenge(
        user_id=user.id,
        channel="phone",
        token_hash=hash_phone_otp(otp),
        expires_at=now + timedelta(minutes=5),
    )
    db.add(challenge)
    try:
        db.flush()
        result = send_password_reset_sms(user.phone_number, otp)
        if not result.sent:
            db.rollback()
            return generic_response()
        db.commit()
    except Exception:
        db.rollback()

    return generic_response()


@router.post("/password/verify-otp")
@limiter.limit("5/minute")
def verify_reset_otp(
    request: Request,
    data: PhoneResetOtpRequest,
    db: Session = Depends(get_db),
):
    invalid = HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail="Invalid or expired password reset code",
    )
    phone = normalize_phone(data.phone_number)
    if phone is None or settings.password_reset_otp_secret is None:
        raise invalid

    matches = db.scalars(
        select(User)
        .where(User.phone_number_normalized == phone)
        .with_for_update()
    ).all()
    if len(matches) != 1:
        raise invalid

    user = matches[0]
    challenge = db.scalar(
        select(PasswordResetChallenge)
        .where(
            PasswordResetChallenge.user_id == user.id,
            PasswordResetChallenge.channel == "phone",
            PasswordResetChallenge.consumed_at.is_(None),
        )
        .order_by(PasswordResetChallenge.created_at.desc())
        .with_for_update()
    )
    now = datetime.now(timezone.utc)

    if challenge is None or not challenge_is_valid(challenge, now):
        raise invalid

    if challenge.attempts >= 5:
        challenge.consumed_at = now
        db.commit()
        raise invalid

    if not verify_phone_otp(data.otp, challenge.token_hash):
        challenge.attempts += 1
        if challenge.attempts >= 5:
            challenge.consumed_at = now
        db.commit()
        raise invalid

    challenge.consumed_at = now
    reset_token = generate_reset_token()
    db.add(
        PasswordResetChallenge(
            user_id=user.id,
            channel="reset",
            token_hash=hash_reset_token(reset_token),
            expires_at=now + timedelta(minutes=10),
        )
    )
    db.commit()
    return {"reset_token": reset_token, "token_type": "bearer"}


@router.post("/password/reset")
@limiter.limit("5/minute")
def reset_password(
    request: Request,
    data: PasswordResetRequest,
    db: Session = Depends(get_db),
):
    challenge = db.scalar(
        select(PasswordResetChallenge)
        .where(
            PasswordResetChallenge.token_hash == hash_reset_token(data.token),
            PasswordResetChallenge.channel.in_(("email", "reset")),
            PasswordResetChallenge.consumed_at.is_(None),
        )
        .with_for_update()
    )
    now = datetime.now(timezone.utc)

    if challenge is None or not challenge_is_valid(challenge, now):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset token",
        )

    user = db.get(User, challenge.user_id)
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset token",
        )

    user.password_hash = hash_password(data.new_password)
    user.token_version += 1

    outstanding = db.scalars(
        select(PasswordResetChallenge).where(
            PasswordResetChallenge.user_id == user.id,
            PasswordResetChallenge.consumed_at.is_(None),
        )
    ).all()
    for item in outstanding:
        item.consumed_at = now

    db.commit()
    return {
        "message": "Password has been reset successfully. Please log in again."
    }
