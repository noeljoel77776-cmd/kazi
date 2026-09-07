from fastapi import APIRouter
from sqlalchemy import select

from sqlalchemy.orm import selectinload

from app.core.deps import DbSession
from app.models import Service, ServiceTask
from app.schemas import ServiceOut, ServiceTaskOut

router = APIRouter(prefix="/services", tags=["services"])


@router.get("", response_model=list[ServiceOut])
async def list_services(db: DbSession) -> list[ServiceOut]:
    """
    The public service catalogue, each with its common tasks.

    Both clients use the nested tasks to offer a dropdown, so a customer can
    pick "Cut the grass" instead of describing it.
    """
    rows = await db.scalars(
        select(Service)
        .options(selectinload(Service.tasks))
        .where(Service.active.is_(True))
        .order_by(Service.sort_order)
    )
    return [
        ServiceOut(
            id=s.id,
            slug=s.slug,
            name_en=s.name_en,
            name_sw=s.name_sw,
            icon_path=s.icon_path,
            base_price=s.base_price,
            tasks=[
                ServiceTaskOut.model_validate(t)
                for t in sorted(
                    (t for t in s.tasks if t.active), key=lambda t: t.sort_order
                )
            ],
        )
        for s in rows
    ]
