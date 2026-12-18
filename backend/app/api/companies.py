from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.core.database import get_db
from backend.app.core.permissions import require_owner, require_roles
from backend.app.models import AuditLog, Company, CompanyStatus, User, UserRole
from backend.app.schemas.company import (
    CompanyCreateRequest,
    CompanyCorrectionRequest,
    CompanyResponse,
    CompanyReviewRequest,
    CompanyReviewStatus,
    PublicCompanyResponse,
    CompanyUpdateRequest,
)

router = APIRouter(prefix="/api/v1/companies", tags=["Companies"])
owner_router = APIRouter(prefix="/api/v1/owner/companies", tags=["Owner Companies"])


_COMPANY_INFORMATION_FIELDS = (
    "name",
    "business_type",
    "address",
    "phone",
    "contact_email",
    "description",
    "logo_url",
)


def _company_information(company: Company) -> dict[str, object]:
    return {field: getattr(company, field) for field in _COMPANY_INFORMATION_FIELDS}


def _validate_company_information(
    values: dict[str, object], *, message: str
) -> CompanyCreateRequest:
    try:
        return CompanyCreateRequest.model_validate(values)
    except ValidationError as exc:
        fields = [
            {
                "field": ".".join(str(part) for part in error["loc"]),
                "message": error["msg"],
            }
            for error in exc.errors()
        ]
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail={"message": message, "fields": fields},
        ) from exc


@router.get("", response_model=list[PublicCompanyResponse])
def list_public_companies(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=100),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(Company)
        .where(Company.status == CompanyStatus.APPROVED)
        .order_by(Company.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.post(
    "",
    response_model=CompanyResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_company(
    data: CompanyCreateRequest,
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    company = Company(
        owner_id=current_user.id,
        name=data.name.strip(),
        business_type=data.business_type.strip(),
        address=data.address.strip(),
        phone=data.phone.strip(),
        contact_email=str(data.contact_email).lower(),
        description=data.description.strip() if data.description else None,
        logo_url=str(data.logo_url) if data.logo_url else None,
        status=CompanyStatus.PENDING,
    )

    db.add(company)
    db.commit()
    db.refresh(company)
    return company


@router.patch("/{company_id}", response_model=CompanyResponse)
def update_my_company(
    company_id: str,
    data: CompanyUpdateRequest,
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    company = db.scalar(
        select(Company).where(
            Company.id == company_id,
            Company.owner_id == current_user.id,
        )
    )
    if company is None:
        raise HTTPException(status_code=404, detail="Company not found.")

    values = _company_information(company)
    values.update(data.model_dump(exclude_unset=True))
    validated = _validate_company_information(
        values,
        message="Company information must be corrected before it can be saved.",
    )
    normalized_values = validated.model_dump()
    normalized_values["contact_email"] = str(validated.contact_email).lower()

    changed_fields = sorted(
        field
        for field, value in normalized_values.items()
        if getattr(company, field) != value
    )
    if not changed_fields:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="At least one company field must be changed.",
        )

    previous_status = company.status.value
    for field, value in normalized_values.items():
        setattr(company, field, value)

    company.status = CompanyStatus.PENDING
    company.reviewed_by = None
    company.reviewed_at = None
    company.rejection_reason = None

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action="company.updated",
            details={
                "company_id": company.id,
                "company_name": company.name,
                "changed_fields": changed_fields,
                "previous_status": previous_status,
                "new_status": company.status.value,
                "requires_review": True,
            },
        )
    )

    db.commit()
    db.refresh(company)
    return company


@router.get("/me", response_model=list[CompanyResponse])
def list_my_companies(
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(Company)
        .where(Company.owner_id == current_user.id)
        .order_by(Company.created_at.desc())
    ).all()


@owner_router.get("", response_model=list[CompanyResponse])
def list_companies_for_owner(
    company_status: CompanyStatus | None = Query(default=None, alias="status"),
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    query = select(Company).order_by(Company.created_at.desc())

    if company_status is not None:
        query = query.where(Company.status == company_status)

    return db.scalars(query.offset(skip).limit(limit)).all()


@owner_router.patch("/{company_id}/review", response_model=CompanyResponse)
def review_company(
    company_id: str,
    data: CompanyReviewRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    company = db.get(Company, company_id)

    if company is None:
        raise HTTPException(status_code=404, detail="Company not found.")

    if company.status != CompanyStatus.PENDING:
        raise HTTPException(
            status_code=409,
            detail="Only pending companies can be reviewed.",
        )

    if data.status == CompanyReviewStatus.APPROVED:
        validated = _validate_company_information(
            _company_information(company),
            message="Company information must be corrected before approval.",
        )
        normalized_values = validated.model_dump()
        normalized_values["contact_email"] = str(validated.contact_email).lower()
        for field, value in normalized_values.items():
            setattr(company, field, value)

    if (
        data.status == CompanyReviewStatus.REJECTED
        and not data.rejection_reason
    ):
        raise HTTPException(
            status_code=422,
            detail="A rejection reason is required.",
        )

    company.status = CompanyStatus(data.status.value)
    company.reviewed_by = current_user.id
    company.reviewed_at = datetime.now(timezone.utc)
    company.rejection_reason = (
        data.rejection_reason.strip()
        if data.status == CompanyReviewStatus.REJECTED
        and data.rejection_reason
        else None
    )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action="company.reviewed",
            details={
                "company_id": company.id,
                "company_name": company.name,
                "status": company.status.value,
                "rejection_reason": company.rejection_reason,
            },
        )
    )

    db.commit()
    db.refresh(company)
    return company


@owner_router.patch(
    "/{company_id}/request-correction",
    response_model=CompanyResponse,
)
def return_company_for_correction(
    company_id: str,
    data: CompanyCorrectionRequest,
    current_user: User = Depends(require_owner),
    db: Session = Depends(get_db),
):
    company = db.get(Company, company_id)
    if company is None:
        raise HTTPException(status_code=404, detail="Company not found.")
    if company.status != CompanyStatus.APPROVED:
        raise HTTPException(
            status_code=409,
            detail="Only approved companies can be returned for correction.",
        )

    company.status = CompanyStatus.PENDING
    company.reviewed_by = None
    company.reviewed_at = None
    company.rejection_reason = None
    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action="company.returned_for_correction",
            details={
                "company_id": company.id,
                "company_name": company.name,
                "previous_status": CompanyStatus.APPROVED.value,
                "new_status": company.status.value,
                "reason": data.reason,
            },
        )
    )

    db.commit()
    db.refresh(company)
    return company
