from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from slowapi import _rate_limit_exceeded_handler
from slowapi.errors import RateLimitExceeded

from backend.app.api.auth import router as auth_router
from backend.app.api.password_reset import router as password_reset_router
from backend.app.api.applications import router as applications_router
from backend.app.api.media import router as media_router
from backend.app.api.jobs import router as jobs_router
from backend.app.api.companies import router as companies_router, owner_router as owner_companies_router
from backend.app.api.owner import router as owner_router
from backend.app.api.permissions import router as permissions_router
from backend.app.core.config import settings
from backend.app.core.limiter import limiter

app = FastAPI(
    title=settings.app_name,
    description="AI-powered Myanmar Job Marketplace",
    version=settings.app_version,
)

app.state.limiter = limiter
app.add_exception_handler(RateLimitExceeded, _rate_limit_exceeded_handler)

if settings.cors_origin_list:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origin_list,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

app.include_router(auth_router)
app.include_router(password_reset_router)
app.include_router(companies_router)
app.include_router(owner_companies_router)
app.include_router(owner_router)
app.include_router(permissions_router)


@app.get("/")
async def root():
    return {
        "app": "7*Stars",
        "message": "7*Stars API is running",
        "version": settings.app_version,
    }


@app.get("/api/v1/health")
async def health():
    return {
        "status": "healthy",
        "service": "7stars-api",
    }

app.include_router(jobs_router)

app.include_router(applications_router)
app.include_router(media_router)
