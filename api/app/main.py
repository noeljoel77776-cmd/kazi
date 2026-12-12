import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.api.v1.router import api_router
from app.core.config import settings
from app.core.messages import translate
from app.db.session import engine
from app.services import push
from app.services.realtime import hub
from app.services.sync import SyncMiddleware

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("kazi")


@asynccontextmanager
async def lifespan(app: FastAPI):
    log.info("KAZI API starting in %s mode", settings.environment)
    hub.on_wake("push", push.worker.nudge)
    hub.start()
    push.worker.start()
    yield
    await push.worker.stop()
    await hub.stop()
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

# Keeps one person's phones and browser in step (see app.services.sync).
app.add_middleware(SyncMiddleware)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    # Lets the website read "the web is closed" off a refused request.
    expose_headers=["X-Kazi-Closed"],
)


@app.exception_handler(ValueError)
async def value_error_handler(request: Request, exc: ValueError) -> JSONResponse:
    """Domain guards raise ValueError; surface them as 400 rather than 500."""
    return JSONResponse(
        status_code=status.HTTP_400_BAD_REQUEST,
        content={"detail": translate(str(exc), request.headers.get("accept-language"))},
    )


@app.exception_handler(StarletteHTTPException)
async def http_error_handler(request: Request, exc: StarletteHTTPException) -> JSONResponse:
    """Errors in the asker's language: the apps send Accept-Language."""
    return JSONResponse(
        status_code=exc.status_code,
        content={"detail": translate(exc.detail, request.headers.get("accept-language"))},
        headers=getattr(exc, "headers", None),
    )


@app.get("/health", tags=["meta"])
async def health() -> dict:
    return {"status": "ok", "environment": settings.environment}


app.include_router(api_router)
