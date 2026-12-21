import jwt
from datetime import datetime, timedelta, timezone
from sqlalchemy import delete

from fastapi import APIRouter, Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from backend.app.core.config import settings
from backend.app.core.database import get_db
from backend.app.core.limiter import limiter
from backend.app.services.phone import normalize_phone
from backend.app.services.password_reset import (
    generate_reset_token,
    generate_phone_otp,
    hash_reset_token,
    hash_phone_otp,
    verify_phone_otp,
)
from backend.app.services.notifications import (
    send_password_reset_email,
    send_password_reset_sms,
)
from backend.app.core.security import (
    create_access_token,
    hash_password,
    verify_password,
)
from backend.app.models import PlatformSetting, User, UserRole
from backend.app.models.password_reset import PasswordResetChallenge
from backend.app.schemas.auth import (
    LoginRequest,
    ProfileUpdateRequest,
    RegisterRequest,
    TokenResponse,
    UserResponse,
    PasswordForgotRequest,
    PhoneResetOtpRequest,
    PasswordResetRequest,
)

router = APIRouter(prefix="/api/v1/auth", tags=["Authentication"])
bearer_scheme = HTTPBearer(auto_error=False)


@router.post(
    "/register",
    response_model=UserResponse,
    status_code=status.HTTP_201_CREATED,
)
@limiter.limit("3/hour")
def register(
    request: Request,
    data: RegisterRequest,
    db: Session = Depends(get_db),
):
    email = str(data.email).lower()

    existing = db.scalar(select(User).where(User.email == email))
    if existing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists",
        )

    # Lock the total-user setting row to serialize concurrent registrations
    # on databases that support SELECT FOR UPDATE (including PostgreSQL).
    total_limit_setting = db.scalar(
        select(PlatformSetting)
        .where(PlatformSetting.setting_key == "max_total_users")
        .with_for_update()
    )
    total_limit = (
        total_limit_setting.setting_value
        if total_limit_setting is not None
        else 0
    )

    worker_limit_setting = db.scalar(
        select(PlatformSetting).where(
            PlatformSetting.setting_key == "max_workers"
        )
    )
    worker_limit = (
        worker_limit_setting.setting_value
        if worker_limit_setting is not None
        else 0
    )

    total_users = db.scalar(
        select(func.count()).select_from(User)
    ) or 0

    workers = db.scalar(
        select(func.count())
        .select_from(User)
        .where(User.role == UserRole.WORKER)
    ) or 0

    if total_limit and total_users >= total_limit:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="The platform has reached its total user registration limit.",
        )

    if worker_limit and workers >= worker_limit:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="The platform has reached its Worker registration limit.",
        )

    user = User(
        email=email,
        full_name=data.full_name.strip(),
        password_hash=hash_password(data.password),
        role=UserRole.WORKER,
    )

    db.add(user)
    try:
        db.commit()
        db.refresh(user)
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists",
        )

    return user




@router.post(
    "/register/employer",
    response_model=UserResponse,
    status_code=status.HTTP_201_CREATED,
)
@limiter.limit("3/hour")
def register_employer(
    request: Request,
    data: RegisterRequest,
    db: Session = Depends(get_db),
):
    email = str(data.email).lower()

    existing = db.scalar(select(User).where(User.email == email))
    if existing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists",
        )

    # Lock registration settings in a consistent order.
    total_limit_setting = db.scalar(
        select(PlatformSetting)
        .where(PlatformSetting.setting_key == "max_total_users")
        .with_for_update()
    )
    employer_limit_setting = db.scalar(
        select(PlatformSetting)
        .where(PlatformSetting.setting_key == "max_employers")
        .with_for_update()
    )
    registration_setting = db.scalar(
        select(PlatformSetting).where(
            PlatformSetting.setting_key == "employer_registration_enabled"
        )
    )

    registration_enabled = (
        registration_setting.setting_value
        if registration_setting is not None
        else True
    )

    if not registration_enabled:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Employer registration is currently disabled.",
        )

    total_limit = (
        total_limit_setting.setting_value
        if total_limit_setting is not None
        else 0
    )
    employer_limit = (
        employer_limit_setting.setting_value
        if employer_limit_setting is not None
        else 0
    )

    total_users = db.scalar(
        select(func.count()).select_from(User)
    ) or 0

    employers = db.scalar(
        select(func.count())
        .select_from(User)
        .where(User.role == UserRole.EMPLOYER)
    ) or 0

    if total_limit and total_users >= total_limit:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="The platform has reached its total user registration limit.",
        )

    if employer_limit and employers >= employer_limit:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="The platform has reached its Employer registration limit.",
        )

    user = User(
        email=email,
        full_name=data.full_name.strip(),
        password_hash=hash_password(data.password),
        role=UserRole.EMPLOYER,
    )

    db.add(user)
    try:
        db.commit()
        db.refresh(user)
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists",
        )

    return user

@router.post("/login", response_model=TokenResponse)
@limiter.limit("5/minute")
def login(
    request: Request,
    data: LoginRequest,
    db: Session = Depends(get_db),
):
    identifier = (
        data.identifier.strip()
        if data.identifier is not None
        else str(data.email).strip()
    )

    if "@" in identifier:
        user = db.scalar(
            select(User).where(User.email == identifier.lower())
        )
    else:
        normalized_phone = normalize_phone(identifier)
        matches = (
            db.scalars(
                select(User).where(
                    User.phone_number_normalized == normalized_phone
                )
            ).all()
            if normalized_phone is not None
            else []
        )
        user = matches[0] if len(matches) == 1 else None

    if not user or not verify_password(data.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/phone number or password",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is disabled",
        )

    return TokenResponse(
        access_token=create_access_token(user.id, user.token_version),
        user=user,
    )


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    unauthorized = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid or missing authentication token",
        headers={"WWW-Authenticate": "Bearer"},
    )

    if credentials is None:
        raise unauthorized

    try:
        payload = jwt.decode(
            credentials.credentials,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
        )
        user_id = payload.get("sub")
        if not user_id:
            raise unauthorized
    except jwt.InvalidTokenError:
        raise unauthorized

    user = db.get(User, user_id)
    if user is None or not user.is_active:
        raise unauthorized

    token_version = payload.get("ver", 0)
    if (
        isinstance(token_version, bool)
        or not isinstance(token_version, int)
        or token_version != user.token_version
    ):
        raise unauthorized

    return user


@router.get("/me", response_model=UserResponse)
def me(current_user: User = Depends(get_current_user)):
    return current_user


@router.patch("/me", response_model=UserResponse)
def update_me(
    data: ProfileUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    updates = data.model_dump(exclude_unset=True)

    for field, value in updates.items():
        if value is None:
            if field in {"full_name", "phone_number"}:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail=f"{field} cannot be empty",
                )
            setattr(current_user, field, None)
        elif isinstance(value, str):
            value = value.strip()
            if not value and field in {"full_name", "phone_number"}:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail=f"{field} cannot be empty",
                )
            setattr(current_user, field, value or None)

    db.commit()
    db.refresh(current_user)
    return current_user
