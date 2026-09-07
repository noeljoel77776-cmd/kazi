import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1.router import api_router
from app.core.config import settings
from app.db.session import engine

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("kazi")


@asynccontextmanager
async def lifespan(app: FastAPI):
    log.info("KAZI API starting in %s mode", settings.environment)
    yield
    await engine.dispose()


app = FastAPI(
    title="KAZI API",
    version="0.1.0",
    description=(
        "On-demand labour marketplace for Tanzania. Serves the Next.js web app "
        "and the Flutter mobile app from one contract."
    ),
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(ValueError)
async def value_error_handler(request: Request, exc: ValueError) -> JSONResponse:
    """Domain guards raise ValueError; surface them as 400 rather than 500."""
    return JSONResponse(
        status_code=status.HTTP_400_BAD_REQUEST, content={"detail": str(exc)}
    )


@app.get("/health", tags=["meta"])
async def health() -> dict:
    return {"status": "ok", "environment": settings.environment}


app.include_router(api_router)
