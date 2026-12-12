from fastapi import FastAPI

from backend.app.api.auth import router as auth_router
from backend.app.api.owner import router as owner_router
from backend.app.api.permissions import router as permissions_router

app = FastAPI(
    title="7*Stars API",
    description="AI-powered Myanmar Job Marketplace",
    version="0.1.0",
)

app.include_router(auth_router)
app.include_router(owner_router)
app.include_router(permissions_router)


@app.get("/")
async def root():
    return {
        "app": "7*Stars",
        "message": "7*Stars API is running",
        "version": "0.1.0",
    }


@app.get("/api/v1/health")
async def health():
    return {
        "status": "healthy",
        "service": "7stars-api",
    }
