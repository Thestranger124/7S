from datetime import datetime, timezone
import math

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from backend.app.core.database import get_db
from backend.app.core.permissions import require_permission, require_roles
from backend.app.models import (
    AuditLog,
    Company,
    CompanyStatus,
    Job,
    JobStatus,
    PlatformSetting,
    User,
    UserRole,
)
from backend.app.schemas.job import (
    JobCreateRequest,
    JobResponse,
    PublicJobResponse,
    JobReviewRequest,
    JobReviewStatus,
    JobUpdateRequest,
)

router = APIRouter(prefix="/api/v1/jobs", tags=["Jobs"])


@router.get("", response_model=list[PublicJobResponse])
def list_public_jobs(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=100),
    latitude: float | None = Query(default=None, ge=-90, le=90),
    longitude: float | None = Query(default=None, ge=-180, le=180),
    radius_km: float = Query(default=25, ge=1, le=500),
    db: Session = Depends(get_db),
):
    if (latitude is None) != (longitude is None):
        raise HTTPException(
            status_code=422,
            detail="latitude and longitude must be provided together.",
        )

    statement = (
        select(Job)
        .join(Company, Job.company_id == Company.id)
        .where(
            Job.status == JobStatus.APPROVED,
            Job.is_active.is_(True),
            Company.status == CompanyStatus.APPROVED,
        )
    )

    if latitude is not None and longitude is not None:
        lat_delta = radius_km / 111.045
        lon_delta = min(
            180.0,
            radius_km / (
                111.045 * max(abs(math.cos(math.radians(latitude))), 0.01)
            ),
        )
        statement = statement.where(
            Job.latitude.is_not(None),
            Job.longitude.is_not(None),
            Job.latitude >= max(-90.0, latitude - lat_delta),
            Job.latitude <= min(90.0, latitude + lat_delta),
            Job.longitude >= longitude - lon_delta,
            Job.longitude <= longitude + lon_delta,
        )

        jobs = db.scalars(statement).all()

        def distance_km(job):
            lat1 = math.radians(latitude)
            lat2 = math.radians(job.latitude)
            dlat = lat2 - lat1
            dlon = math.radians(job.longitude - longitude)
            value = (
                math.sin(dlat / 2) ** 2
                + math.cos(lat1) * math.cos(lat2)
                * math.sin(dlon / 2) ** 2
            )
            return 6371.0 * 2 * math.asin(min(1.0, math.sqrt(value)))

        nearby = [
            (distance_km(job), job)
            for job in jobs
        ]
        nearby = [item for item in nearby if item[0] <= radius_km]
        nearby.sort(key=lambda item: item[0])
        return [job for _, job in nearby[skip:skip + limit]]

    return db.scalars(
        statement.order_by(Job.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.get("/mine", response_model=list[JobResponse])
def list_my_jobs(
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(Job)
        .where(Job.employer_user_id == current_user.id)
        .order_by(Job.created_at.desc())
    ).all()


@router.post(
    "",
    response_model=JobResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_job(
    data: JobCreateRequest,
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    if not current_user.profile_complete:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail={
                "message": "Complete your profile before posting jobs.",
                "missing_fields": current_user.missing_fields,
            },
        )

    company = db.scalar(
        select(Company).where(
            Company.id == data.company_id,
            Company.owner_id == current_user.id,
        )
    )

    if company is None:
        raise HTTPException(
            status_code=404,
            detail="Company not found or does not belong to this Employer.",
        )

    if company.status != CompanyStatus.APPROVED:
        raise HTTPException(
            status_code=403,
            detail="Only an approved company can publish job listings.",
        )

    auto_setting = db.scalar(
        select(PlatformSetting).where(
            PlatformSetting.setting_key == "job_auto_approval_enabled"
        )
    )
    auto_approval = (
        auto_setting.setting_value
        if auto_setting is not None
        else False
    )

    job = Job(
        company_id=company.id,
        employer_user_id=current_user.id,
        title=data.title.strip(),
        description=data.description.strip(),
        location=data.location.strip(),
        latitude=data.latitude,
        longitude=data.longitude,
        employment_type=data.employment_type.strip(),
        requirements=data.requirements.strip() if data.requirements else None,
        salary_min=data.salary_min,
        salary_max=data.salary_max,
        salary_currency=data.salary_currency.strip().upper(),
        status=(
            JobStatus.APPROVED if auto_approval else JobStatus.PENDING
        ),
        is_active=True,
    )

    db.add(job)
    db.flush()

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action="job.created",
            details={
                "job_id": job.id,
                "company_id": company.id,
                "status": job.status.value,
                "auto_approved": bool(auto_approval),
            },
        )
    )

    db.commit()
    db.refresh(job)
    return job


@router.patch("/{job_id}", response_model=JobResponse)
def update_my_job(
    job_id: str,
    data: JobUpdateRequest,
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    job = db.scalar(
        select(Job).where(
            Job.id == job_id,
            Job.employer_user_id == current_user.id,
        )
    )

    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")

    changes = data.model_dump(exclude_unset=True)

    if not changes:
        raise HTTPException(
            status_code=422,
            detail="At least one field must be provided.",
        )

    non_nullable = {
        "title",
        "description",
        "location",
        "employment_type",
        "salary_currency",
    }
    for key in non_nullable:
        if key in changes and changes[key] is None:
            raise HTTPException(
                status_code=422,
                detail=f"{key} cannot be null.",
            )

    merged_min = changes.get("salary_min", job.salary_min)
    merged_max = changes.get("salary_max", job.salary_max)

    if (
        merged_min is not None
        and merged_max is not None
        and merged_max < merged_min
    ):
        raise HTTPException(
            status_code=422,
            detail="salary_max must be greater than or equal to salary_min.",
        )

    content_fields = {
        "title",
        "description",
        "location",
        "latitude",
        "longitude",
        "employment_type",
        "requirements",
        "salary_min",
        "salary_max",
        "salary_currency",
    }
    content_changed = bool(content_fields.intersection(changes))

    old_status = job.status.value
    old_is_active = job.is_active

    for key, value in changes.items():
        if isinstance(value, str):
            value = value.strip()
            if key == "salary_currency":
                value = value.upper()
        setattr(job, key, value)

    if content_changed:
        job.status = JobStatus.PENDING
        job.reviewed_by = None
        job.reviewed_at = None
        job.rejection_reason = None

    audit_action = "job.updated"
    if set(changes) == {"is_active"}:
        audit_action = (
            "job.deactivated" if old_is_active and not job.is_active
            else "job.activated"
        )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=None,
            action=audit_action,
            details={
                "job_id": job.id,
                "changed_fields": sorted(changes.keys()),
                "previous_status": old_status,
                "new_status": job.status.value,
                "previous_is_active": old_is_active,
                "new_is_active": job.is_active,
                "requires_review": content_changed,
            },
        )
    )

    db.commit()
    db.refresh(job)
    return job


@router.get("/review-queue", response_model=list[JobResponse])
def list_jobs_for_review(
    job_status: JobStatus = Query(default=JobStatus.PENDING, alias="status"),
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
    current_user: User = Depends(require_permission("jobs.approve")),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(Job)
        .where(Job.status == job_status)
        .order_by(Job.created_at.asc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.get("/{job_id}", response_model=PublicJobResponse)
def get_public_job(job_id: str, db: Session = Depends(get_db)):
    job = db.scalar(
        select(Job)
        .join(Company, Job.company_id == Company.id)
        .where(
            Job.id == job_id,
            Job.status == JobStatus.APPROVED,
            Job.is_active.is_(True),
            Company.status == CompanyStatus.APPROVED,
        )
    )
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    return job


@router.patch("/{job_id}/review", response_model=JobResponse)
def review_job(
    job_id: str,
    data: JobReviewRequest,
    current_user: User = Depends(require_permission("jobs.approve")),
    db: Session = Depends(get_db),
):
    job = db.get(Job, job_id)

    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")

    if job.status != JobStatus.PENDING:
        raise HTTPException(
            status_code=409,
            detail="Only pending jobs can be reviewed.",
        )

    if (
        data.status == JobReviewStatus.REJECTED
        and not data.rejection_reason
    ):
        raise HTTPException(
            status_code=422,
            detail="A rejection reason is required.",
        )

    job.status = JobStatus(data.status.value)
    job.reviewed_by = current_user.id
    job.reviewed_at = datetime.now(timezone.utc)
    job.rejection_reason = (
        data.rejection_reason.strip()
        if data.status == JobReviewStatus.REJECTED
        and data.rejection_reason
        else None
    )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=job.employer_user_id,
            action="job.reviewed",
            details={
                "job_id": job.id,
                "company_id": job.company_id,
                "employer_user_id": job.employer_user_id,
                "status": job.status.value,
                "rejection_reason": job.rejection_reason,
            },
        )
    )

    db.commit()
    db.refresh(job)
    return job
