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
    CitizenshipDocument,
    IdentityStatus,
    OfferStatus,
    DisputeStatus,
    JobMode,
    JobStatus,
    MediaKind,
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
    #: Signed and short-lived, null when they have not set a picture.
    avatar_url: str | None = None
    #: The registration check. Anything but "approved" means the account can
    #: browse but not hire or work.
    identity_status: IdentityStatus = IdentityStatus.APPROVED
    #: Why a registration was rejected, so the person can fix it.
    identity_note: str | None = None
    #: "hire" (task provider) or "work" (worker), chosen at registration.
    intent: str | None = None


class RegistrationIn(BaseModel):
    """A citizenship document and the place the person lives."""

    #: Who they are: a task provider ("hire") or a worker ("work").
    intent: Literal["hire", "work"]
    document_type: CitizenshipDocument
    document_media_id: str = Field(min_length=1, max_length=32)
    document_number: str | None = Field(default=None, max_length=64)
    #: The pin the person placed on the map.
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)
    #: The device's own fix. Required: registration is refused with location
    #: off, and this is the evidence it was on.
    gps_lat: float = Field(ge=-90, le=90)
    gps_lng: float = Field(ge=-180, le=180)
    accuracy_m: float | None = Field(default=None, ge=0)
    place_label: str | None = Field(default=None, max_length=255)


class RegistrationOut(ORM):
    id: str
    user_id: str
    intent: str
    document_type: CitizenshipDocument
    document_number: str | None
    lat: float
    lng: float
    gps_lat: float | None
    gps_lng: float | None
    accuracy_m: float | None
    place_label: str | None
    status: IdentityStatus
    review_note: str | None
    submitted_at: datetime
    decided_at: datetime | None
    #: Signed and short-lived. Present for the owner and for staff only.
    document_url: str | None = None
    document_content_type: str | None = None
    #: For the admin queue.
    user_name: str | None = None
    user_phone: str | None = None


class RegistrationRejectIn(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


class UserUpdate(BaseModel):
    full_name: str | None = Field(default=None, max_length=160)
    email: str | None = None
    locale: str | None = Field(default=None, pattern="^(en|sw)$")
    #: The id of an uploaded avatar, or an explicit null to remove the current
    #: one. Absent means "leave it alone", which is why this is not just a
    #: nullable field: the three states are different instructions.
    avatar_media_id: str | None = None


# --------------------------------------------------------------------------- media


class MediaOut(BaseModel):
    """
    An uploaded object as a client sees it.

    `url` is a path under the API root, signed and short-lived, so an `<img>`
    tag can load it without a header. It is minted per response: refetch the
    job or the profile to get a fresh one rather than storing this.
    """

    id: str
    kind: MediaKind
    content_type: str
    byte_size: int
    url: str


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


class WorkerRecord(BaseModel):
    """
    A worker's track record, for a customer deciding whether to hire them.

    Plain counts rather than percentages alone: "2 not completed out of 40"
    says more than "95%", and a newcomer's "0 of 0" is honest where a rate
    would flatter or punish them.
    """

    #: Every job they were hired for: finished, not finished, or under way.
    taken: int
    completed: int
    #: Cancelled by the worker after being hired, plus no-shows.
    not_completed: int
    cancelled_by_worker: int
    no_shows: int
    in_progress: int
    #: Reports from customers that KAZI has not dismissed.
    reports: int
    member_since: datetime


class WorkerPublic(BaseModel):
    """
    The customer-facing view of a worker. Identity documents, identity numbers
    and verification records are deliberately absent.
    """

    id: str
    user_id: str
    name: str
    initials: str
    avatar_url: str | None = None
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
    service_radius_km: float | None = None
    distance_km: float | None = None
    eta_minutes: int | None = None
    quoted_price: int | None = None
    #: The full track record — on a worker's own profile page only, not in
    #: lists, where it would cost several counts per row.
    record: WorkerRecord | None = None


class WorkerProfileIn(BaseModel):
    headline: str = Field(max_length=160)
    bio: str | None = None
    base_lat: float
    base_lng: float
    service_radius_km: float = Field(default=10, ge=1, le=50)
    service_slugs: list[str] = Field(default_factory=list)


class WorkerProfilePatch(BaseModel):
    """Only the fields being changed; the rest stay as they are."""

    headline: str | None = Field(default=None, min_length=3, max_length=160)
    bio: str | None = Field(default=None, max_length=1000)
    service_radius_km: float | None = Field(default=None, ge=1, le=50)


class SkillsIn(BaseModel):
    """The full set of services a worker offers; the server works out the change."""

    service_slugs: list[str] = Field(min_length=1, max_length=6)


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
    #: The stars this viewer gave, once they have rated the job; null before.
    my_rating: int | None = None
    #: When the assigned worker should be there; null when no one is coming.
    arrive_by: datetime | None = None
    #: Past that time and still not arrived: show it, before it is reassigned.
    late: bool = False
    #: How far the job is from the worker asking, on the job board only.
    distance_km: float | None = None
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
    photos: list[MediaOut]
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
    #: Once cancelled: why, readable, and who did it.
    cancel_reason: str | None = None
    cancelled_by: str | None = None
    #: A place in a team request: the request, which kind of work, which place.
    group_id: str | None = None
    group_role: int | None = None
    group_slot: int | None = None
    #: Job board only: how many people this kind of work needs, and how many
    #: places are still open.
    group_places: int | None = None
    group_places_left: int | None = None
    #: The request's title, on the customer's own job lists.
    group_title: str | None = None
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
    #: The customer picked this worker by name rather than dispatch finding them.
    direct: bool = False
    #: The full answer window, so a countdown can be drawn as a share of it.
    window_seconds: int = 0
    # What the worker needs to decide: the job, who, where, when.
    task: str = ""
    description: str = ""
    service_name: str = ""
    service_slug: str = ""
    estimated_duration: str | None = None
    scheduled_for: datetime | None = None
    customer_name: str = ""
    customer_since: datetime | None = None
    customer_jobs: int = 0
    area: str = ""
    lat: float | None = None
    lng: float | None = None
    photo_count: int = 0


class DeclineIn(BaseModel):
    reason: str | None = Field(default=None, max_length=200)


class JobStatusUpdate(BaseModel):
    status: JobStatus
    note: str | None = None
    #: Where the worker's phone is right now. Required (or a location sent in
    #: the last few minutes) for "arrived" and "in progress": both must be
    #: done at the job.
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)


class CancelIn(BaseModel):
    """A reason from GET /jobs/{id}/cancel-reasons, plus words for "other"."""

    reason: str = Field(min_length=1, max_length=32)
    note: str | None = Field(default=None, max_length=500)


class CancelReasonOut(BaseModel):
    code: str
    label_en: str
    label_sw: str
    needs_note: bool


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
    #: When the other side opened the conversation with this in it: "Seen".
    read_at: datetime | None = None


class ChatOut(BaseModel):
    """A conversation as the chat screen polls it: messages, and whether the
    other side is typing right now."""

    messages: list[MessageOut]
    typing: bool = False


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
    #: The customer's service fee on this job (zero on KAZI Plus).
    platform_fee: int
    total: int
    currency: str
    #: The customer's monthly plan, when they have one.
    plan: str | None = None


class PayIn(BaseModel):
    payment_method_id: str


class PaymentOut(ORM):
    id: str
    job_id: str
    status: PaymentStatus
    currency: str
    amount: int
    platform_fee: int
    customer_fee: int = 0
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
    #: Who is asking, so the queue reads as people rather than ids.
    worker_name: str = ""
    level: VerificationLevel
    status: VerificationStatus
    review_notes: str | None
    #: The submitted documents, links and all. Populated for the worker who
    #: submitted them and for staff; nobody else ever sees this endpoint.
    documents: list[MediaOut] = Field(default_factory=list)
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


class HistoryService(BaseModel):
    slug: str
    name_en: str
    name_sw: str


class JobHistoryPage(BaseModel):
    """One page of History, with what the filter bar needs to describe it."""

    items: list[JobOut]
    #: Jobs matching every filter — the "N jobs" line.
    total: int
    #: Per status chip (all, done, cancelled, disputed), status filter ignored.
    counts: dict[str, int]
    #: What the matching, not-cancelled jobs came to, in shillings.
    value: int
    #: Services anywhere in this person's History, for the service picker.
    services: list[HistoryService]
    #: Pass as `offset` for the next page; null on the last one.
    next_offset: int | None = None


class TeamRoleIn(BaseModel):
    """One kind of work in a team request: what, how many people, the pay each."""

    service_slug: str
    task: str = Field(min_length=1, max_length=120)
    workers: int = Field(ge=1, le=100)
    estimated_duration: str = Field(min_length=1, max_length=48)
    budget_min: int = Field(ge=0)
    budget_max: int = Field(ge=0)

    @field_validator("budget_max")
    @classmethod
    def check_range(cls, v: int, info) -> int:
        lo = info.data.get("budget_min")
        if lo is not None and v < lo:
            raise ValueError("budget_max must be greater than or equal to budget_min")
        return v


class TeamRequestIn(BaseModel):
    """Several people for one place and time — the same task, or different ones."""

    title: str = Field(min_length=3, max_length=120)
    description: str = Field(min_length=1, max_length=2000)
    roles: list[TeamRoleIn] = Field(min_length=1, max_length=10)
    address_id: str | None = None
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)
    address_label: str | None = Field(default=None, max_length=255)
    scheduled_for: datetime
    photos: list[str] = Field(default_factory=list)

    @model_validator(mode="after")
    def check(self) -> "TeamRequestIn":
        if self.address_id is None and (self.lat is None or self.lng is None):
            raise ValueError("Provide either address_id or both lat and lng")
        total = sum(r.workers for r in self.roles)
        if total < 2:
            raise ValueError("A team request is for two or more people — post a normal job for one")
        if total > 200:
            raise ValueError("At most 200 people in one request")
        return self
