"""
The AI layer.

Every function here assists a human decision. Nothing in this module suspends an
account, rejects a verification, or moves money — those stay with agents and
admins, per the platform rule on high-risk decisions.
"""

from __future__ import annotations

import logging
import re

import anthropic
from pydantic import BaseModel, Field

from app.core.config import settings

log = logging.getLogger(__name__)

MODEL = "claude-opus-5"

SERVICES = [
    "Gardening", "Cleaning", "Carpentry", "Plumbing", "Electrical", "Painting",
    "Moving", "Furniture Assembly", "Landscaping", "Construction Assistance",
    "Appliance Repair", "Car Washing", "Handyman", "General Labor", "Other",
]

PRICE_FLOOR = 5_000
PRICE_CEILING = 2_000_000


class AssistResult(BaseModel):
    category: str
    task: str = Field(description="Short 2-4 word label")
    duration: str = Field(description='e.g. "2 hours" or "45 minutes"')
    price_min: int
    price_max: int
    notes: list[str] = Field(default_factory=list)
    source: str = "model"


class ModerationResult(BaseModel):
    #: 0-1. Anything at or above the flag threshold goes to an agent, never
    #: straight to deletion.
    score: float
    reason: str
    source: str = "model"


ASSIST_SYSTEM = f"""You are KAZI Assist, for an on-demand manual-labour marketplace in Tanzania.
The user describes a job in English or Swahili. Classify it for a customer about to post it.

Rules:
- category must be exactly one of: {", ".join(SERVICES)}.
- price_min and price_max are Tanzanian Shillings, realistic for Dar es Salaam household
  work (typically 8,000 to 120,000).
- duration is the working time one worker would need.
- notes: 1-2 very short prompts for detail the customer left out (area size, floor,
  access, materials). Write them in the same language the customer used.
- task is a short 2-4 word label.
You classify and estimate only. You never decide identity, safety, payment or legal questions."""

MODERATION_SYSTEM = """You screen customer reviews for an on-demand labour marketplace in Tanzania.
Reviews may be in English or Swahili.

Return a risk score from 0 to 1 and a one-line reason.
High risk: personal abuse, slurs, threats, contact details, off-platform payment solicitation,
obvious spam, or accusations of crime.
Low risk: ordinary negative feedback about the quality or timeliness of work.
Negative but honest feedback is NOT a violation."""


def _client() -> anthropic.AsyncAnthropic | None:
    if not settings.anthropic_api_key:
        return None
    return anthropic.AsyncAnthropic(api_key=settings.anthropic_api_key)


# ---------------------------------------------------------------------------
# Offline fallbacks
#
# Connectivity in the pilot market is not guaranteed and the key may be absent in
# some environments, so every AI call degrades to a deterministic local rule
# rather than blocking the customer's flow.
# ---------------------------------------------------------------------------

_KEYWORDS: list[tuple[str, str, str, int, int]] = [
    ("Gardening", "grass|nyasi|lawn|garden|bustani|hedge|vichaka|weed|magugu", "2 hours", 15000, 25000),
    ("Cleaning", "clean|usafi|safisha|mop|fagia|deep clean", "3 hours", 20000, 40000),
    ("Plumbing", "tap|bomba|leak|vuja|pipe|toilet|choo|sink", "1 hour", 25000, 45000),
    ("Electrical", "electric|umeme|socket|wiring|waya|light|taa|switch", "1 hour", 30000, 55000),
    ("Moving", "move|hamisha|shift|fridge|sofa|boxes|masanduku|beba", "4 hours", 40000, 90000),
    ("Painting", "paint|rangi|ukuta", "6 hours", 35000, 80000),
    ("Carpentry", "carpent|seremala|useremala|door|mlango|wood|mbao|shelf", "3 hours", 28000, 60000),
    ("Furniture Assembly", "assemble|unganisha|flat pack|wardrobe|kabati", "2 hours", 25000, 45000),
    ("Appliance Repair", "repair|rekebisha|friji|washing machine|cooker|jiko", "2 hours", 30000, 65000),
    ("Car Washing", "car wash|osha gari|wash the car", "45 minutes", 8000, 15000),
    ("Construction Assistance", "cement|saruji|build|jenga|brick|tofali|ujenzi", "8 hours", 25000, 60000),
]

_SWAHILI_MARKERS = (
    "nahitaji", "naomba", "kwa", "yangu", "nyumba", "leo", "kesho",
    "fundi", "tafadhali", "linavuja", "naweza", "mtu wa",
)


def _looks_swahili(text: str) -> bool:
    lowered = text.lower()
    return any(m in lowered for m in _SWAHILI_MARKERS)


def heuristic_assist(text: str) -> AssistResult:
    lowered = text.lower()
    note = (
        "Ongeza ukubwa wa eneo na muda unaotaka ikamilike."
        if _looks_swahili(text)
        else "Add the size of the area and when you need it done."
    )
    for category, pattern, duration, lo, hi in _KEYWORDS:
        if re.search(pattern, lowered):
            return AssistResult(
                category=category,
                task=f"{category} work",
                duration=duration,
                price_min=lo,
                price_max=hi,
                notes=[note],
                source="heuristic",
            )
    return AssistResult(
        category="Other",
        task="General task",
        duration="2 hours",
        price_min=15000,
        price_max=30000,
        notes=[note],
        source="heuristic",
    )


_ABUSE = re.compile(
    r"\b(mjinga|mpumbavu|fool|idiot|stupid|thief|mwizi|scam|fraud)\b", re.IGNORECASE
)
_CONTACT = re.compile(r"(\+?255\d{6,}|\b07\d{8}\b|whatsapp|wa\.me|telegram)", re.IGNORECASE)


def heuristic_moderation(text: str) -> ModerationResult:
    if _ABUSE.search(text):
        return ModerationResult(score=0.8, reason="Possible personal abuse", source="heuristic")
    if _CONTACT.search(text):
        return ModerationResult(
            score=0.7, reason="Contains contact details or off-platform contact", source="heuristic"
        )
    return ModerationResult(score=0.05, reason="No signals detected", source="heuristic")


# ---------------------------------------------------------------------------
# Model-backed entry points
# ---------------------------------------------------------------------------


def _clamp(result: AssistResult) -> AssistResult:
    lo = min(max(result.price_min, PRICE_FLOOR), PRICE_CEILING)
    hi = min(max(result.price_max, lo), PRICE_CEILING)
    result.price_min, result.price_max = lo, hi
    result.notes = result.notes[:2]
    if result.category not in SERVICES:
        result.category = "Other"
    return result


async def classify_job(description: str) -> AssistResult:
    """Category, duration and a fair price range for a free-text job description."""
    text = description.strip()[:1000]
    client = _client()
    if client is None:
        return heuristic_assist(text)

    try:
        response = await client.messages.parse(
            model=MODEL,
            max_tokens=2000,
            system=ASSIST_SYSTEM,
            messages=[{"role": "user", "content": text}],
            output_config={"effort": "low", "format": AssistResult},
        )
        if response.stop_reason == "refusal" or response.parsed_output is None:
            return heuristic_assist(text)
        return _clamp(response.parsed_output)
    except anthropic.APIError as exc:
        log.warning("assist: upstream failure (%s), using heuristic", exc)
        return heuristic_assist(text)
    except Exception:
        log.exception("assist: unexpected failure, using heuristic")
        return heuristic_assist(text)


async def moderate_review(text: str) -> ModerationResult:
    """Scores a review. An agent, not this function, decides what to hide."""
    body = text.strip()[:2000]
    if not body:
        return ModerationResult(score=0.0, reason="Empty comment", source="heuristic")

    client = _client()
    if client is None:
        return heuristic_moderation(body)

    try:
        response = await client.messages.parse(
            model=MODEL,
            max_tokens=1000,
            system=MODERATION_SYSTEM,
            messages=[{"role": "user", "content": body}],
            output_config={"effort": "low", "format": ModerationResult},
        )
        if response.stop_reason == "refusal" or response.parsed_output is None:
            return heuristic_moderation(body)
        result = response.parsed_output
        result.score = max(0.0, min(1.0, result.score))
        return result
    except anthropic.APIError as exc:
        log.warning("moderation: upstream failure (%s), using heuristic", exc)
        return heuristic_moderation(body)
    except Exception:
        log.exception("moderation: unexpected failure, using heuristic")
        return heuristic_moderation(body)


#: At or above this, a review is flagged for an agent instead of published.
MODERATION_FLAG_THRESHOLD = 0.6
