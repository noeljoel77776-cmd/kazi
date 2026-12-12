"""
A worker must be at the job to say they arrived or started.

Without this, "arrived → started → completed" could be tapped through from
anywhere, and a worker paid for work they never went to do.
"""

import pytest

from tests.test_cancel_reasons import _assigned_job
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client


@pytest.mark.asyncio
async def test_arrived_needs_the_worker_at_the_job():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            job = (await c.get(f"/api/v1/jobs/{job_id}", headers=auth(customer))).json()
            here = (job["address"]["lat"], job["address"]["lng"])
            url = f"/api/v1/jobs/{job_id}/status"
            go = lambda body: c.post(url, headers=auth(worker), json=body)

            assert (await go({"status": "worker_en_route"})).status_code == 200

            # No location at all (and none sent recently): refused.
            r = await go({"status": "arrived"})
            assert r.status_code == 409 and "location" in r.json()["detail"]

            # About 2.2 km away: refused, and told how far.
            r = await go({"status": "arrived", "lat": here[0] + 0.02, "lng": here[1]})
            assert r.status_code == 409
            assert "km from the job" in r.json()["detail"]

            # Skipping ahead is not possible either.
            r = await go({"status": "completed", "lat": here[0], "lng": here[1]})
            assert r.status_code in (400, 409)

            # At the gate (about 100 m off): fine.
            r = await go({"status": "arrived", "lat": here[0] + 0.0009, "lng": here[1]})
            assert r.status_code == 200, r.text

            # Starting reuses the location just sent (fresh), so no reading is
            # needed twice in a row.
            assert (await go({"status": "in_progress"})).status_code == 200
            assert (await go({"status": "completed"})).status_code == 200

            # Finished, and straight on to the customer's payment.
            r = await c.get(f"/api/v1/jobs/{job_id}", headers=auth(customer))
            assert r.json()["status"] in ("completed", "payment_pending")
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_the_distance_message_speaks_swahili():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            job = (await c.get(f"/api/v1/jobs/{job_id}", headers=auth(customer))).json()
            await c.post(f"/api/v1/jobs/{job_id}/status", headers=auth(worker), json={"status": "worker_en_route"})
            r = await c.post(
                f"/api/v1/jobs/{job_id}/status",
                headers={**auth(worker), "accept-language": "sw"},
                json={"status": "arrived", "lat": job["address"]["lat"] + 0.05, "lng": job["address"]["lng"]},
            )
        assert r.status_code == 409
        assert r.json()["detail"].startswith("Uko ")
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_sos_reaches_every_member_of_staff_with_the_location():
    from sqlalchemy import delete, select

    from app.db.session import SessionLocal
    from app.models import Complaint, Notification
    from app.models.enums import IdentityStatus, NotificationChannel, Role
    from tests.test_registration import cleanup, make_user

    customer, worker, _ = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    stranger = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            url = f"/api/v1/jobs/{job_id}/sos"
            assert (await c.post(url, headers=auth(stranger), json={})).status_code == 403
            r = await c.post(url, headers=auth(worker), json={"lat": -6.77, "lng": 39.26, "note": "Customer is threatening me"})
            assert r.status_code == 201, r.text
            assert r.json()["emergency_number"] == "112"
            assert r.json()["staff_alerted"] >= 1
        async with SessionLocal() as db:
            alert = await db.scalar(select(Complaint).where(Complaint.job_id == job_id, Complaint.category == "sos"))
            assert alert is not None and alert.subject_id == customer
            assert "-6.77" in alert.body and "threatening" in alert.body
            told = await db.scalar(
                select(Notification).where(
                    Notification.user_id == agent, Notification.channel == NotificationChannel.PUSH
                )
            )
            assert told is not None and told.title.startswith("SOS")
    finally:
        async with SessionLocal() as db:
            await db.execute(delete(Complaint).where(Complaint.job_id == job_id))
            await db.commit()
        await cleanup(agent, stranger)
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_the_safety_desk_takes_an_alert_from_raised_to_resolved():
    from sqlalchemy import delete, select

    from app.db.session import SessionLocal
    from app.models import Complaint, Notification
    from app.models.enums import IdentityStatus, NotificationChannel, Role
    from tests.test_registration import cleanup, make_user

    customer, worker, _ = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    job_id = None
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            r = await c.post(f"/api/v1/jobs/{job_id}/sos", headers=auth(customer), json={"lat": -6.771, "lng": 39.262})
            alert_id = r.json()["id"]

            # Customers cannot see the desk.
            assert (await c.get("/api/v1/admin/safety", headers=auth(customer))).status_code == 403

            desk = (await c.get("/api/v1/admin/safety", headers=auth(agent))).json()
            alert = next(a for a in desk["alerts"] if a["id"] == alert_id)
            assert alert["status"] == "open" and alert["lat"] == -6.771
            assert alert["raised_by"]["role"] == "customer" and alert["other"]["role"] == "worker"
            assert alert["job"]["id"] == job_id
            assert any(j["id"] == job_id for j in desk["active_jobs"])
            queues = (await c.get("/api/v1/admin/queues", headers=auth(agent))).json()
            assert queues["sos"] >= 1

            r = await c.post(f"/api/v1/admin/safety/{alert_id}/acknowledge", headers=auth(agent))
            assert r.status_code == 200 and r.json()["status"] == "under_review"
            # A second pair of hands is told it is taken.
            assert (await c.post(f"/api/v1/admin/safety/{alert_id}/acknowledge", headers=auth(agent))).status_code == 409

            assert (await c.post(f"/api/v1/admin/safety/{alert_id}/resolve", headers=auth(agent), json={"note": ""})).status_code == 422
            r = await c.post(
                f"/api/v1/admin/safety/{alert_id}/resolve",
                headers=auth(agent),
                json={"note": "Called both; worker left safely, customer suspended pending review."},
            )
            assert r.status_code == 200 and r.json()["status"] == "resolved"
            closed = (await c.get("/api/v1/admin/safety?alerts=closed", headers=auth(agent))).json()
            assert any(a["id"] == alert_id and a["handler"] for a in closed["alerts"])

        async with SessionLocal() as db:
            told = await db.scalar(
                select(Notification).where(
                    Notification.user_id == customer,
                    Notification.channel == NotificationChannel.IN_APP,
                    Notification.title == "KAZI safety team is on it",
                )
            )
        assert told is not None
    finally:
        if job_id:
            async with SessionLocal() as db:
                await db.execute(delete(Complaint).where(Complaint.job_id == job_id))
                await db.commit()
        await cleanup(agent)
        await teardown(customer, worker)
