"""
Development seed.

Creates the service catalogue and a small Dar es Salaam marketplace: customers,
verified and unverified workers, an agent and an admin — enough to exercise
matching, bidding, payment, review and moderation end to end.
"""

import asyncio
from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.core.security import hash_secret
from app.db.session import SessionLocal
from app.models import (
    Address,
    ServiceTask,
    PaymentMethod,
    Service,
    User,
    WorkerPriceItem,
    WorkerProfile,
    WorkerSkill,
)
from app.models.enums import (
    IdentityStatus,
    PaymentMethodType,
    Role,
    VerificationLevel,
    WorkerAvailability,
)

#: Development-only staff password. Documented in the README; the production
#: seed must never ship a known credential.
STAFF_DEV_PASSWORD = "kazi-admin-2026"

SERVICES = [
    ("gardening", "Gardening", "Bustani", 15000,
     "M4 20c2-6 5-9 8-9M12 11c3 0 6 3 8 9M12 11V4M9 6.5 12 4l3 2.5"),
    ("cleaning", "Cleaning", "Usafi", 20000, "M9 3h6l1 8H8l1-8zM12 11v10M8 16h8"),
    ("carpentry", "Carpentry", "Useremala", 28000,
     "M4 20 14 10M14 10l-3-3 4-4 3 3-4 4zM2.5 21.5 6 18l1.5 1.5L4 23z"),
    ("plumbing", "Plumbing", "Mabomba", 25000, "M4 8h6v6M14 20h6v-6M10 8a4 4 0 0 1 4 4v8"),
    ("electrical", "Electrical", "Umeme", 30000, "M13 2.5 4.5 13.5H11l-.8 8L19 10.5h-6.5l.5-8z"),
    ("painting", "Painting", "Upakaji rangi", 35000, "M4 5h13v5H4zM10.5 10v4M8.5 14h4v7h-4z"),
    ("moving", "Moving", "Uhamishaji", 40000,
     "M2 16h13V7H2zM15 11h4l3 3v2h-7M6 19a1.6 1.6 0 1 0 0-3.2A1.6 1.6 0 0 0 6 19zM18 19a1.6 1.6 0 1 0 0-3.2A1.6 1.6 0 0 0 18 19z"),
    ("furniture-assembly", "Furniture Assembly", "Kuunganisha samani", 25000,
     "M4 6h16v5H4zM6 11v8M18 11v8M4 15h16"),
    ("landscaping", "Landscaping", "Kupanga bustani", 45000,
     "M3 20h18M6 20v-5l3-3 3 3 3-4 3 4v5"),
    ("construction-assistance", "Construction Assistance", "Msaada wa ujenzi", 25000,
     "M3 21h18M5 21V10h14v11M9 10V6h6v4"),
    ("appliance-repair", "Appliance Repair", "Kurekebisha vifaa", 30000,
     "M5 3h14v18H5zM9 7h6M9 11h6M12 15v2"),
    ("car-washing", "Car Washing", "Kuosha gari", 8000,
     "M3 15h18M5 15l1.5-5h11L19 15M6 19v-2M18 19v-2"),
    ("handyman", "Handyman", "Fundi wa jumla", 22000,
     "M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.8-3.8a6 6 0 0 1-7.9 7.9l-6.9 6.9a2.1 2.1 0 0 1-3-3l6.9-6.9a6 6 0 0 1 7.9-7.9l-3.8 3.8z"),
    ("general-labor", "General Labor", "Kazi za jumla", 18000,
     "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 21c.8-4 3.9-6 7.5-6s6.7 2 7.5 6"),
    ("other", "Other", "Nyingine", 15000, "M12 8v.4M12 11v5M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"),
]

# Common jobs per service, so a customer can pick from a dropdown instead of
# describing the work. Durations and prices are typical for Dar es Salaam.
TASKS: dict[str, list[tuple[str, str, str, int, int]]] = {
    "gardening": [
        ("Cut the grass", "Kata nyasi", "2 hours", 15000, 25000),
        ("Trim hedges", "Pogoa vichaka", "2 hours", 12000, 20000),
        ("Clear the yard", "Safisha uwanja", "3 hours", 20000, 35000),
        ("Remove green waste", "Ondoa taka za bustani", "1 hour", 10000, 18000),
    ],
    "cleaning": [
        ("General house clean", "Usafi wa kawaida", "3 hours", 20000, 35000),
        ("Deep clean", "Usafi wa kina", "5 hours", 40000, 70000),
        ("Post-construction clean", "Usafi baada ya ujenzi", "6 hours", 60000, 110000),
        ("Windows and glass", "Madirisha na vioo", "2 hours", 15000, 28000),
        ("Laundry and ironing", "Kufua na kupiga pasi", "3 hours", 15000, 25000),
    ],
    "plumbing": [
        ("Fix a leaking tap", "Rekebisha bomba linalovuja", "1 hour", 20000, 35000),
        ("Unblock a drain", "Fungua mfereji", "1 hour", 25000, 45000),
        ("Repair a toilet", "Rekebisha choo", "2 hours", 30000, 55000),
        ("Install a sink", "Funga sinki", "3 hours", 45000, 80000),
        ("Fix a water tank", "Rekebisha tanki la maji", "3 hours", 40000, 75000),
    ],
    "electrical": [
        ("Replace a socket", "Badilisha soketi", "1 hour", 20000, 35000),
        ("Fix the lights", "Rekebisha taa", "1 hour", 25000, 40000),
        ("Install a ceiling fan", "Funga feni ya dari", "2 hours", 35000, 60000),
        ("Rewire a room", "Badilisha waya chumbani", "6 hours", 90000, 160000),
    ],
    "carpentry": [
        ("Repair a door", "Rekebisha mlango", "2 hours", 25000, 45000),
        ("Build shelves", "Tengeneza rafu", "4 hours", 45000, 85000),
        ("Fix a window frame", "Rekebisha fremu ya dirisha", "2 hours", 28000, 50000),
    ],
    "painting": [
        ("Paint one room", "Paka rangi chumba kimoja", "6 hours", 45000, 85000),
        ("Paint the exterior", "Paka rangi nje", "2 days", 150000, 350000),
        ("Touch up and patch", "Rekebisha madoa", "3 hours", 25000, 45000),
    ],
    "moving": [
        ("Move a few items", "Hamisha vitu vichache", "2 hours", 30000, 55000),
        ("Move a one-bedroom home", "Hamisha nyumba ya chumba kimoja", "4 hours", 60000, 120000),
        ("Move an office", "Hamisha ofisi", "6 hours", 120000, 250000),
        ("Loading help only", "Msaada wa kupakia tu", "2 hours", 20000, 40000),
    ],
    "furniture-assembly": [
        ("Assemble a wardrobe", "Unganisha kabati", "2 hours", 25000, 45000),
        ("Assemble a bed", "Unganisha kitanda", "1 hour", 18000, 32000),
        ("Assemble a desk or table", "Unganisha meza", "1 hour", 15000, 28000),
    ],
    "landscaping": [
        ("Design a small garden", "Buni bustani ndogo", "1 day", 80000, 180000),
        ("Lay new grass", "Panda nyasi mpya", "1 day", 100000, 220000),
        ("Prune trees", "Pogoa miti", "4 hours", 45000, 90000),
    ],
    "construction-assistance": [
        ("General site labour", "Kazi za jumla za ujenzi", "8 hours", 25000, 45000),
        ("Mix and carry cement", "Changanya na beba saruji", "8 hours", 25000, 40000),
        ("Demolition help", "Msaada wa kubomoa", "8 hours", 30000, 55000),
    ],
    "appliance-repair": [
        ("Repair a fridge", "Rekebisha friji", "2 hours", 35000, 70000),
        ("Repair a washing machine", "Rekebisha mashine ya kufua", "2 hours", 35000, 70000),
        ("Repair a cooker", "Rekebisha jiko", "2 hours", 30000, 60000),
        ("Service an air conditioner", "Huduma ya kiyoyozi", "2 hours", 40000, 80000),
    ],
    "car-washing": [
        ("Exterior wash", "Osha nje", "45 minutes", 8000, 15000),
        ("Full valet", "Usafi kamili", "2 hours", 25000, 45000),
        ("Interior only", "Ndani tu", "1 hour", 15000, 25000),
    ],
    "handyman": [
        ("Hang pictures or mirrors", "Tundika picha au vioo", "1 hour", 12000, 22000),
        ("Mount a TV", "Funga TV ukutani", "1 hour", 20000, 35000),
        ("Small repairs around the house", "Marekebisho madogo nyumbani", "3 hours", 25000, 45000),
    ],
    "general-labor": [
        ("Loading and unloading", "Kupakia na kushusha", "4 hours", 18000, 35000),
        ("Clearing and carrying", "Kusafisha na kubeba", "4 hours", 18000, 35000),
        ("Event setup", "Kuandaa tukio", "5 hours", 25000, 50000),
    ],
    "other": [
        ("Something else", "Kitu kingine", "2 hours", 15000, 30000),
    ],
}

WORKERS = [
    # name, phone, headline, lat, lng, services, verification, rating, count,
    # jobs, availability, price
    ("Amina Mwakalinga", "+255712000001", "Gardening · Landscaping", -6.7668, 39.2712,
     ["gardening", "landscaping"], VerificationLevel.TRUSTED_WORKER, 4.92, 214, 1284,
     WorkerAvailability.AVAILABLE, 18000),
    ("Juma Msangi", "+255712000002", "Gardening · Handyman", -6.7781, 39.2601,
     ["gardening", "handyman"], VerificationLevel.IDENTITY_VERIFIED, 4.71, 98, 612,
     WorkerAvailability.AVAILABLE, 15000),
    ("Neema Kanyeki", "+255712000003", "Cleaning · Gardening", -6.7649, 39.2588,
     ["cleaning", "gardening"], VerificationLevel.SKILL_VERIFIED, 5.0, 41, 208,
     WorkerAvailability.BUSY, 22000),
    ("Baraka Mwenda", "+255712000004", "General labour", -6.7802, 39.2745,
     ["general-labor", "gardening"], None, 4.62, 17, 96,
     WorkerAvailability.AVAILABLE, 14000),
    ("Salma Hamisi", "+255712000005", "Cleaning · Gardening", -6.7595, 39.2661,
     ["cleaning", "gardening"], VerificationLevel.IDENTITY_VERIFIED, 4.83, 76, 431,
     WorkerAvailability.AVAILABLE, 20000),
    ("Godfrey Nyerere", "+255712000006", "Plumbing · Electrical", -6.7735, 39.2588,
     ["plumbing", "electrical"], VerificationLevel.SKILL_VERIFIED, 4.88, 63, 355,
     WorkerAvailability.AVAILABLE, 32000),
]


async def seed() -> None:
    """Assumes the schema exists — run `alembic upgrade head` first."""
    async with SessionLocal() as db:
        if await db.scalar(select(Service).limit(1)):
            print("Already seeded — nothing to do.")
            return

        services: dict[str, Service] = {}
        for order, (slug, en, sw, price, icon) in enumerate(SERVICES):
            svc = Service(
                slug=slug, name_en=en, name_sw=sw, base_price=price,
                icon_path=icon, sort_order=order,
            )
            db.add(svc)
            services[slug] = svc
        await db.flush()

        for slug, rows in TASKS.items():
            for order, (en, sw, duration, lo, hi) in enumerate(rows):
                db.add(
                    ServiceTask(
                        service_id=services[slug].id,
                        name_en=en,
                        name_sw=sw,
                        typical_duration=duration,
                        price_min=lo,
                        price_max=hi,
                        sort_order=order,
                    )
                )

        customer = User(
            identity_status=IdentityStatus.APPROVED,
            phone="+255712345678", full_name="Fatma Hamad",
            roles=[Role.CUSTOMER.value], phone_verified=True, locale="sw",
        )
        agent = User(
            identity_status=IdentityStatus.APPROVED,
            phone="+255713000001", full_name="Asha Mrema",
            roles=[Role.AGENT.value], phone_verified=True,
        )
        admin = User(
            identity_status=IdentityStatus.APPROVED,
            # A person, not a label: the app greets people by their first name,
            # and "Platform Admin" came out as "Hello, Platform".
            phone="+255713000002", full_name="Neema Shirima",
            roles=[Role.ADMIN.value, Role.AGENT.value], phone_verified=True,
        )
        # Staff sign in from a desk with an email and a password. Development
        # only — the production seed must not ship a known credential.
        for staff, address in ((agent, "asha@kazi.co.tz"), (admin, "neema@kazi.co.tz")):
            staff.email = address
            staff.password_hash = hash_secret(STAFF_DEV_PASSWORD)

        db.add_all([customer, agent, admin])
        await db.flush()

        db.add(
            Address(
                user_id=customer.id, label="Home", line1="Mikocheni B, Plot 412",
                ward="Mikocheni", lat=-6.7719, lng=39.2652, is_default=True,
            )
        )
        db.add(
            PaymentMethod(
                user_id=customer.id, type=PaymentMethodType.MOBILE_MONEY,
                label="M-Pesa", masked_ref="•••678", provider="sandbox", is_default=True,
            )
        )

        for (
            name, phone, headline, lat, lng, slugs, verification,
            rating, rating_count, completed, availability, price,
        ) in WORKERS:
            user = User(
                identity_status=IdentityStatus.APPROVED,
                phone=phone, full_name=name,
                roles=[Role.CUSTOMER.value, Role.WORKER.value], phone_verified=True,
            )
            db.add(user)
            await db.flush()

            profile = WorkerProfile(
                user_id=user.id, headline=headline, base_lat=lat, base_lng=lng,
                service_radius_km=12, availability=availability,
                verification=verification, rating=rating, rating_count=rating_count,
                completed_jobs=completed, completion_rate=0.97, on_time_rate=0.96,
                repeat_customer_rate=0.94,
                location_updated_at=datetime.now(UTC) - timedelta(minutes=3),
            )
            db.add(profile)
            await db.flush()

            for slug in slugs:
                db.add(
                    WorkerSkill(
                        worker_id=profile.id, service_id=services[slug].id,
                        verified=verification is not None,
                    )
                )
            db.add(
                WorkerPriceItem(
                    worker_id=profile.id, service_id=services[slugs[0]].id,
                    label=f"{services[slugs[0]].name_en} — standard job",
                    amount=price, unit="job",
                )
            )

        await db.commit()
        task_count = sum(len(v) for v in TASKS.values())
        print(
            f"Seeded {len(SERVICES)} services, {task_count} tasks, "
            f"{len(WORKERS)} workers, 3 staff/customer accounts."
        )
        print(f"Customer: {customer.phone}   Agent: {agent.phone}   Admin: {admin.phone}")


if __name__ == "__main__":
    asyncio.run(seed())
