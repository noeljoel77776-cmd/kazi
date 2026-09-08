from fastapi import APIRouter

from app.api.v1 import (
    admin,
    agent,
    auth,
    geo,
    jobs,
    platform,
    payments,
    reviews,
    services_router,
    trust,
    users,
    workers,
)

api_router = APIRouter(prefix="/api/v1")
api_router.include_router(auth.router)
api_router.include_router(users.router)
api_router.include_router(services_router.router)
api_router.include_router(geo.router)
api_router.include_router(workers.router)
api_router.include_router(jobs.router)
api_router.include_router(payments.router)
api_router.include_router(reviews.router)
api_router.include_router(trust.router)
api_router.include_router(agent.router)
api_router.include_router(admin.router)
api_router.include_router(platform.router)
