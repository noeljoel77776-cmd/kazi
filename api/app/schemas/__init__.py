"""Request and response models. These define the public API contract shared by
the Next.js web app and the Flutter mobile app."""

from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import EmailStr, BaseModel, ConfigDict, Field, field_validator, model_validator

from app.models.enums import (
    AccountStatus,
    AuthProvider,
    BidStatus,
    OfferStatus,
    DisputeStatus,
    JobMode,
    JobStatus,
    PaymentMethodType,
    PaymentStatus,
    Role,
    VerificationLevel,
    VerificationStatus,
    WorkerAvailability,
)


class ORM(BaseModel):
    model_config = ConfigDict(from_attributes=True)


# --------------------------------------------------------------------------- auth


class PhoneStart(BaseModel):
    phone: str = Field(min_length=9, max_length=20)
    full_name: str | None = Field(default=None, max_length=160)

    @field_validator("phone")
    @classmethod
    def normalise(cls, v: str) -> str:
        """Accepts 0712..., 712..., +255712...; stores the E.164 form."""
        digits = "".join(c for c in v if c.isdigit())
        if digits.startswith("255"):
            digits = digits[3:]
        digits = digits.lstrip("0")
        if len(digits) != 9:
            raise ValueError("Tanzanian mobile numbers have 9 digits after the country code")
        return f"+255{digits}"


class PhoneStartResponse(BaseModel):
    sent: bool
    expires_in_seconds: int
    #: Only populated outside production, so clients can be tested without SMS.
    dev_code: str | None = None


class OtpVerify(BaseModel):
    phone: str
    code: str = Field(min_length=4, max_length=6)

    @field_validator("phone")
    @classmethod
    def normalise(cls, v: str) -> str:
        return PhoneStart.normalise(v)


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int


class FeaturesOut(BaseModel):
    """Which surfaces and pages are currently open."""

    features: dict[str, bool]


class FeaturesUpdate(BaseModel):
    """One or more switches to throw. Unknown keys are rejected."""

    features: dict[str, bool] = Field(min_length=1)


class OnboardingIn(BaseModel):
    """Why someone is here, answered once after their first sign-in."""

    #: "hire" leaves them a customer; "work" sends them on to build a worker
    #: profile. Either way the question stops being asked.
    intent: Literal["hire", "work"]


class PasswordSignIn(BaseModel):
    """Email and password. Staff only — a customer signs in with a code."""

    email: EmailStr
    password: str = Field(min_length=1, max_length=256)


class PasswordSet(BaseModel):
    """Setting or changing your own password."""

    #: Required when one is already set. Absent means "I have none yet".
    current_password: str | None = Field(default=None, max_length=256)
    # Long rather than complex: length is what actually resists guessing, and
    # character rules mostly produce "Password1!".
    new_password: str = Field(min_length=10, max_length=256)


class SocialSignIn(BaseModel):
    """An identity token obtained by the client from Apple or Google."""

    provider: AuthProvider
    id_token: str = Field(min_length=16, max_length=8192)
    #: Apple sends the name once, beside the token rather than inside it, so
    #: the client has to pass it on that first authorisation or it is lost.
    full_name: str | None = Field(default=None, max_length=160)


class RefreshRequest(BaseModel):
    refresh_token: str


# --------------------------------------------------------------------------- users


class AddressIn(BaseModel):
    label: str = Field(max_length=80)
    line1: str = Field(max_length=255)
    ward: str | None = None
    city: str = "Dar es Salaam"
    lat: float
    lng: float
    is_default: bool = False


class PlaceOut(BaseModel):
    """A GPS position with a human-readable name."""

    label: str
    ward: str | None
    city: str
    lat: float
    lng: float
    #: False when the geocoder could not be reached and `label` is coordinates.
    resolved: bool


class AddressOut(ORM):
    id: str
    label: str
    line1: str
    ward: str | None
    city: str
    lat: float
    lng: float
    is_default: bool


class UserOut(ORM):
    id: str
    #: Null for an account created through Apple or Google that has not added
    #: a number yet. Clients use its absence to prompt for one.
    phone: str | None
    full_name: str
    email: str | None
    roles: list[str]
    locale: str
    phone_verified: bool
    initials: str
    #: The admin list has to show who is suspended, and offer to reinstate them.
    status: AccountStatus
    suspended_reason: str | None = None
    #: Null while the app still owes them the "why are you here" question.
    onboarded_at: datetime | None = None


class UserUpdate(BaseModel):
    full_name: str | None = Field(default=None, max_length=160)
    email: str | None = None
    locale: str | None = Field(default=None, pattern="^(en|sw)$")


# --------------------------------------------------------------------------- services


class ServiceTaskOut(ORM):
    id: str
    name_en: str
    name_sw: str
    typical_duration: str
    price_min: int
    price_max: int


class ServiceOut(ORM):
    id: str
    slug: str
    name_en: str
    name_sw: str
    icon_path: str
    base_price: int
    #: The admin catalogue toggles this, and could not show its current value
    #: because it was never serialised.
    active: bool = True
    tasks: list[ServiceTaskOut] = Field(default_factory=list)


# --------------------------------------------------------------------------- workers


class WorkerSkillOut(BaseModel):
    service_id: str
    slug: str
    name_en: str
    name_sw: str
    verified: bool


class PriceItemOut(ORM):
    id: str
    service_id: str
    label: str
    amount: int
    unit: str


class WorkerPublic(BaseModel):
    """
    The customer-facing view of a worker. Identity documents, identity numbers
    and verification records are deliberately absent.
    """

    id: str
    user_id: str
    name: str
    initials: str
    headline: str
    bio: str | None
    verification: VerificationLevel | None
    availability: WorkerAvailability
    #: Derived, not stored: "active" means available *and* heard from in the
    #: last few minutes. "on_a_job" says why someone is unavailable, which is
    #: the difference between "busy" and "not interested".
    presence: str = "offline"
    last_seen_at: datetime | None = None
    rating: float
    rating_count: int
    completed_jobs: int
    completion_rate: float
    on_time_rate: float
    repeat_customer_rate: float
    skills: list[WorkerSkillOut]
    price_items: list[PriceItemOut]
    lat: float
    lng: float
    distance_km: float | None = None
    eta_minutes: int | None = None
    quoted_price: int | None = None


class WorkerProfileIn(BaseModel):
    headline: str = Field(max_length=160)
    bio: str | None = None
    base_lat: float
    base_lng: float
    service_radius_km: float = Field(default=10, ge=1, le=50)
    service_slugs: list[str] = Field(default_factory=list)


class AvailabilityIn(BaseModel):
    availability: WorkerAvailability


class LocationIn(BaseModel):
    lat: float
    lng: float


class PriceItemIn(BaseModel):
    service_slug: str
    label: str = Field(max_length=160)
    amount: int = Field(ge=0)
    unit: str = "job"


# --------------------------------------------------------------------------- jobs


class AssistIn(BaseModel):
    description: str = Field(min_length=1, max_length=1000)


class AssistOut(BaseModel):
    category: str
    task: str
    duration: str
    price_min: int
    price_max: int
    notes: list[str]
    source: str


class JobCreate(BaseModel):
    description: str = Field(min_length=1, max_length=2000)
    service_slug: str
    task: str = Field(max_length=120)
    estimated_duration: str = Field(max_length=48)
    budget_min: int = Field(ge=0)
    budget_max: int = Field(ge=0)
    #: Either a saved address, or a dropped pin. A pin is the common case: the
    #: customer's phone already knows where they are.
    address_id: str | None = None
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)
    address_label: str | None = Field(default=None, max_length=255)
    #: Set when the customer picked a specific worker, e.g. from the map. The
    #: job goes straight to them instead of entering dispatch or bidding.
    preferred_worker_id: str | None = None
    mode: JobMode = JobMode.BID
    scheduled_for: datetime
    photos: list[str] = Field(default_factory=list)
    assist: dict | None = None

    @field_validator("budget_max")
    @classmethod
    def check_range(cls, v: int, info) -> int:
        lo = info.data.get("budget_min")
        if lo is not None and v < lo:
            raise ValueError("budget_max must be greater than or equal to budget_min")
        return v

    @model_validator(mode="after")
    def require_a_location(self) -> "JobCreate":
        if self.address_id is None and (self.lat is None or self.lng is None):
            raise ValueError("Provide either address_id or both lat and lng")
        return self


class JobEventOut(ORM):
    status: JobStatus
    note: str | None
    created_at: datetime


class BidMessageOut(BaseModel):
    author_role: str
    author_name: str
    amount: int
    note: str | None
    created_at: datetime


class CounterIn(BaseModel):
    """A counter-offer from either side."""

    amount: int = Field(ge=0)
    note: str | None = Field(default=None, max_length=500)


class BidOut(BaseModel):
    id: str
    job_id: str
    worker_user_id: str
    worker_name: str
    worker_initials: str
    worker_rating: float
    worker_completed_jobs: int
    worker_verification: VerificationLevel | None
    amount: int
    estimated_duration: str
    message: str
    status: BidStatus
    match_score: float
    best_match: bool = False
    #: The live number: whatever the last side put on the table.
    current_amount: int
    counter_amount: int | None
    counter_note: str | None
    rounds: int
    #: Whose turn it is to move: "customer", "worker", or None when settled.
    awaiting: str | None
    messages: list[BidMessageOut] = Field(default_factory=list)
    created_at: datetime


class JobOut(BaseModel):
    id: str
    reference: str
    status: JobStatus
    mode: JobMode
    description: str
    task: str
    service: ServiceOut
    estimated_duration: str
    budget_min: int
    budget_max: int
    agreed_price: int | None
    scheduled_for: datetime
    address: AddressOut
    photos: list[str]
    customer_id: str
    customer_name: str
    worker: WorkerPublic | None
    bid_count: int
    created_at: datetime
    #: The other party's number, and only once a worker has been assigned and
    #: only to the two people on the job. Before that there is nobody to call;
    #: after it, hiding it would mean neither can say "I'm at the gate". Never
    #: present on a browsable worker profile.
    contact_phone: str | None = None
    contact_name: str | None = None
    events: list[JobEventOut] = Field(default_factory=list)


class MyBidOut(BaseModel):
    """
    One of the worker's own live bids, with just enough of the job to show it.

    The board lists every open job matching a worker's skills, so a bid the
    customer has countered was indistinguishable from one nobody had answered.
    This is the worker's side of the offer inbox.
    """

    bid_id: str
    job_id: str
    job_reference: str
    job_task: str
    service_name_en: str
    service_name_sw: str
    amount: int
    current_amount: int
    rounds: int
    status: BidStatus
    #: "customer", "worker", or None once settled.
    awaiting: str | None
    #: True when the customer has moved and the worker owes a reply.
    your_move: bool


class BidSearchOut(BaseModel):
    """
    Live state of the hunt for a bidding job.

    The customer's screen is a search in progress, not a waiting room, so it
    needs the same facts a ride-hailing search shows: who has been reached, who
    is nearby, and what has come back.
    """

    job_id: str
    searching: bool
    invited: int
    bids: int
    elapsed_seconds: int
    candidates: list[WorkerPublic]


class OfferOut(BaseModel):
    """A dispatch offer, as the worker and the customer each see it."""

    id: str
    job_id: str
    worker_id: str
    worker_name: str
    status: OfferStatus
    rank: int
    quoted_price: int
    distance_km: float
    eta_minutes: int
    expires_at: datetime
    seconds_remaining: int


class DeclineIn(BaseModel):
    reason: str | None = Field(default=None, max_length=200)


class JobStatusUpdate(BaseModel):
    status: JobStatus
    note: str | None = None


class CancelIn(BaseModel):
    reason: str = Field(max_length=500)


class BidCreate(BaseModel):
    amount: int = Field(ge=0)
    estimated_duration: str = Field(max_length=48)
    message: str = Field(max_length=1000)


class MessageIn(BaseModel):
    body: str = Field(min_length=1, max_length=2000)


class MessageOut(BaseModel):
    id: str
    job_id: str
    sender_id: str
    sender_name: str
    body: str
    created_at: datetime


# --------------------------------------------------------------------------- payments


class PaymentMethodIn(BaseModel):
    type: PaymentMethodType
    label: str = Field(max_length=80)
    #: Masked handle only. Never send a full instrument number to this API.
    masked_ref: str = Field(max_length=48)
    is_default: bool = False


class PaymentMethodOut(ORM):
    id: str
    type: PaymentMethodType
    label: str
    masked_ref: str
    provider: str
    is_default: bool


class PaymentQuote(BaseModel):
    amount: int
    platform_fee: int
    total: int
    currency: str


class PayIn(BaseModel):
    payment_method_id: str


class PaymentOut(ORM):
    id: str
    job_id: str
    status: PaymentStatus
    currency: str
    amount: int
    platform_fee: int
    worker_payout: int
    provider: str
    provider_ref: str | None
    failure_reason: str | None
    created_at: datetime


# --------------------------------------------------------------------------- reviews


class ReviewIn(BaseModel):
    rating: int = Field(ge=1, le=5)
    quality: int | None = Field(default=None, ge=1, le=5)
    professionalism: int | None = Field(default=None, ge=1, le=5)
    punctuality: int | None = Field(default=None, ge=1, le=5)
    communication: int | None = Field(default=None, ge=1, le=5)
    value: int | None = Field(default=None, ge=1, le=5)
    comment: str | None = Field(default=None, max_length=2000)


class ReviewOut(BaseModel):
    id: str
    job_id: str
    author_name: str
    subject_id: str
    rating: int
    comment: str | None
    created_at: datetime


# --------------------------------------------------------------------------- trust


class ComplaintIn(BaseModel):
    subject_id: str
    job_id: str | None = None
    category: str = Field(max_length=64)
    body: str = Field(max_length=2000)


class DisputeIn(BaseModel):
    reason: str = Field(max_length=1000)


class DisputeResolveIn(BaseModel):
    status: DisputeStatus
    resolution: str = Field(max_length=2000)
    refund_amount: int | None = Field(default=None, ge=0)


class VerificationSubmitIn(BaseModel):
    level: VerificationLevel
    #: References to documents in secure storage, never the documents themselves.
    document_refs: list[str] = Field(default_factory=list, max_length=10)


class VerificationDecisionIn(BaseModel):
    status: VerificationStatus
    notes: str | None = Field(default=None, max_length=1000)


class VerificationOut(ORM):
    id: str
    worker_id: str
    level: VerificationLevel
    status: VerificationStatus
    review_notes: str | None
    submitted_at: datetime
    decided_at: datetime | None


class SuspendIn(BaseModel):
    reason: str = Field(max_length=500)


class RoleUpdateIn(BaseModel):
    roles: list[Role]


# --------------------------------------------------------------------------- platform


class NotificationOut(ORM):
    id: str
    title: str
    body: str
    data: dict | None
    read_at: datetime | None
    created_at: datetime


class Page[T](BaseModel):
    items: list[T]
    total: int
    limit: int
    offset: int
