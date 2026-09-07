"""
Fraud risk scoring.

Produces a score and the signals behind it. It never suspends an account — an
agent reviews every alert, per the platform's rule on irreversible decisions.
"""

from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import FraudAlert, Job, Review
from app.models.enums import JobStatus

ALERT_THRESHOLD = 0.5


@dataclass(slots=True)
class RiskAssessment:
    score: float
    signals: list[str]


async def assess_user(db: AsyncSession, user_id: str) -> RiskAssessment:
    signals: list[str] = []
    score = 0.0

    cancelled = await db.scalar(
        select(func.count())
        .select_from(Job)
        .where(Job.customer_id == user_id, Job.status == JobStatus.CANCELLED)
    ) or 0
    total = await db.scalar(
        select(func.count()).select_from(Job).where(Job.customer_id == user_id)
    ) or 0

    if total >= 5 and cancelled / total > 0.4:
        score += 0.35
        signals.append(f"High cancellation rate: {cancelled}/{total}")

    disputed = await db.scalar(
        select(func.count())
        .select_from(Job)
        .where(Job.customer_id == user_id, Job.status == JobStatus.DISPUTED)
    ) or 0
    if disputed >= 2:
        score += 0.3
        signals.append(f"{disputed} disputed jobs")

    flagged = await db.scalar(
        select(func.count())
        .select_from(Review)
        .where(Review.author_id == user_id, Review.moderation_score >= 0.6)
    ) or 0
    if flagged >= 2:
        score += 0.25
        signals.append(f"{flagged} reviews flagged by moderation")

    return RiskAssessment(score=min(round(score, 3), 1.0), signals=signals)


async def raise_alert_if_needed(
    db: AsyncSession, user_id: str, job_id: str | None = None
) -> FraudAlert | None:
    assessment = await assess_user(db, user_id)
    if assessment.score < ALERT_THRESHOLD:
        return None
    alert = FraudAlert(
        subject_id=user_id, job_id=job_id, score=assessment.score, signals=assessment.signals
    )
    db.add(alert)
    return alert
