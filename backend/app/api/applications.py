from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from backend.app.core.database import get_db
from backend.app.core.permissions import require_roles
from backend.app.models import (
    ApplicationStatus,
    AuditLog,
    Company,
    Job,
    JobApplication,
    JobStatus,
    User,
    UserRole,
)
from backend.app.schemas.application import (
    ApplicationCreateRequest,
    ApplicationResponse,
    ApplicationReviewRequest,
)

router = APIRouter(prefix="/api/v1/applications", tags=["Job Applications"])


@router.post(
    "",
    response_model=ApplicationResponse,
    status_code=status.HTTP_201_CREATED,
)
def apply_for_job(
    data: ApplicationCreateRequest,
    current_user: User = Depends(require_roles(UserRole.WORKER)),
    db: Session = Depends(get_db),
):
    job = db.scalar(
        select(Job).where(
            Job.id == data.job_id,
            Job.status == JobStatus.APPROVED,
            Job.is_active.is_(True),
        )
    )

    if job is None:
        raise HTTPException(
            status_code=404,
            detail="Active approved job not found.",
        )

    existing = db.scalar(
        select(JobApplication).where(
            JobApplication.job_id == job.id,
            JobApplication.worker_user_id == current_user.id,
        )
    )
    if existing is not None:
        raise HTTPException(
            status_code=409,
            detail="You have already applied for this job.",
        )

    application = JobApplication(
        job_id=job.id,
        worker_user_id=current_user.id,
        resume_text=data.resume_text,
        cover_letter=data.cover_letter,
        status=ApplicationStatus.PENDING,
    )
    db.add(application)

    try:
        db.flush()
        db.add(
            AuditLog(
                actor_user_id=current_user.id,
                target_user_id=job.employer_user_id,
                action="application.created",
                details={
                    "application_id": application.id,
                    "job_id": job.id,
                    "worker_user_id": current_user.id,
                },
            )
        )
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=409,
            detail="You have already applied for this job.",
        )

    db.refresh(application)
    return application


@router.get("/mine", response_model=list[ApplicationResponse])
def list_my_applications(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=100),
    current_user: User = Depends(require_roles(UserRole.WORKER)),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(JobApplication)
        .where(JobApplication.worker_user_id == current_user.id)
        .order_by(JobApplication.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.get("/employer", response_model=list[ApplicationResponse])
def list_employer_applications(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=100),
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    return db.scalars(
        select(JobApplication)
        .join(Job, JobApplication.job_id == Job.id)
        .join(Company, Job.company_id == Company.id)
        .where(Company.owner_id == current_user.id)
        .order_by(JobApplication.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()


@router.patch(
    "/{application_id}/review",
    response_model=ApplicationResponse,
)
def review_application(
    application_id: str,
    data: ApplicationReviewRequest,
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    application = db.scalar(
        select(JobApplication)
        .join(Job, JobApplication.job_id == Job.id)
        .join(Company, Job.company_id == Company.id)
        .where(
            JobApplication.id == application_id,
            Company.owner_id == current_user.id,
        )
    )

    if application is None:
        raise HTTPException(
            status_code=404,
            detail="Application not found.",
        )

    if application.status in (
        ApplicationStatus.HIRED,
        ApplicationStatus.REJECTED,
    ):
        raise HTTPException(
            status_code=409,
            detail="This application has already been finalized.",
        )

    application.status = ApplicationStatus(data.status.value)
    application.employer_note = (
        data.employer_note.strip()
        if data.employer_note and data.employer_note.strip()
        else None
    )
    application.reviewed_by = current_user.id
    application.reviewed_at = datetime.now(timezone.utc)

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=application.worker_user_id,
            action="application.reviewed",
            details={
                "application_id": application.id,
                "job_id": application.job_id,
                "worker_user_id": application.worker_user_id,
                "status": application.status.value,
            },
        )
    )

    db.commit()
    db.refresh(application)
    return application
