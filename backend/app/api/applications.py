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
    CompanyStatus,
    Job,
    JobApplication,
    JobStatus,
    MediaAsset,
    MediaPurpose,
    MediaStatus,
    User,
    UserRole,
)
from backend.app.schemas.application import (
    ApplicationCreateRequest,
    ApplicationResponse,
    ApplicationReviewRequest,
)
from backend.app.schemas.media import MediaPreviewResponse
from backend.app.services.storage import create_signed_url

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
    if not current_user.profile_complete:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail={
                "message": "Complete your profile before applying for jobs.",
                "missing_fields": current_user.missing_fields,
            },
        )

    job = db.scalar(
        select(Job)
        .join(Company, Job.company_id == Company.id)
        .where(
            Job.id == data.job_id,
            Job.status == JobStatus.APPROVED,
            Job.is_active.is_(True),
            Company.status == CompanyStatus.APPROVED,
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

    resume_asset = None
    if data.resume_media_id:
        resume_asset = db.scalar(
            select(MediaAsset).where(
                MediaAsset.id == data.resume_media_id,
                MediaAsset.owner_user_id == current_user.id,
                MediaAsset.purpose == MediaPurpose.RESUME,
                MediaAsset.deleted_at.is_(None),
            )
        )
        if resume_asset is None:
            raise HTTPException(
                status_code=404,
                detail="Resume not found.",
            )

    application = JobApplication(
        job_id=job.id,
        worker_user_id=current_user.id,
        resume_text=data.resume_text,
        resume_media_id=resume_asset.id if resume_asset else None,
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
    rows = db.execute(
        select(JobApplication, Job.title)
        .join(Job, JobApplication.job_id == Job.id)
        .where(JobApplication.worker_user_id == current_user.id)
        .order_by(JobApplication.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()

    return [
        {
            **ApplicationResponse.model_validate(application).model_dump(),
            "job_title": job_title,
        }
        for application, job_title in rows
    ]


@router.get("/employer", response_model=list[ApplicationResponse])
def list_employer_applications(
    skip: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=100),
    current_user: User = Depends(require_roles(UserRole.EMPLOYER)),
    db: Session = Depends(get_db),
):
    rows = db.execute(
        select(JobApplication, User.full_name, Job.title)
        .join(Job, JobApplication.job_id == Job.id)
        .join(Company, Job.company_id == Company.id)
        .join(User, User.id == JobApplication.worker_user_id)
        .where(Company.owner_id == current_user.id)
        .order_by(JobApplication.created_at.desc())
        .offset(skip)
        .limit(limit)
    ).all()

    return [
        {
            **ApplicationResponse.model_validate(application).model_dump(),
            "worker_full_name": worker_full_name,
            "job_title": job_title,
        }
        for application, worker_full_name, job_title in rows
    ]


@router.get(
    "/{application_id}/resume",
    response_model=MediaPreviewResponse,
)
def get_application_resume(
    application_id: str,
    current_user: User = Depends(
        require_roles(UserRole.WORKER, UserRole.EMPLOYER)
    ),
    db: Session = Depends(get_db),
):
    application = db.scalar(
        select(JobApplication).where(
            JobApplication.id == application_id
        )
    )
    if application is None or application.resume_media_id is None:
        raise HTTPException(status_code=404, detail="Resume not found.")

    asset = db.scalar(
        select(MediaAsset).where(
            MediaAsset.id == application.resume_media_id,
            MediaAsset.owner_user_id == application.worker_user_id,
            MediaAsset.purpose == MediaPurpose.RESUME,
            MediaAsset.deleted_at.is_(None),
        )
    )
    if asset is None:
        raise HTTPException(status_code=404, detail="Resume not found.")

    if current_user.role == UserRole.WORKER:
        if application.worker_user_id != current_user.id:
            raise HTTPException(status_code=404, detail="Resume not found.")
    elif current_user.role == UserRole.EMPLOYER:
        owns_application = db.scalar(
            select(JobApplication.id)
            .join(Job, JobApplication.job_id == Job.id)
            .join(Company, Job.company_id == Company.id)
            .where(
                JobApplication.id == application.id,
                Company.owner_id == current_user.id,
            )
        )
        if owns_application is None or asset.status != MediaStatus.APPROVED:
            raise HTTPException(status_code=404, detail="Resume not found.")
    else:
        raise HTTPException(status_code=403, detail="Not permitted.")

    signed_url = create_signed_url(asset.object_path, expires_in=300)

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            target_user_id=application.worker_user_id,
            action="application.resume_accessed",
            details={
                "application_id": application.id,
                "media_id": asset.id,
                "accessor_role": current_user.role.value,
            },
        )
    )
    db.commit()

    return {"signed_url": signed_url, "expires_in": 300}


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
