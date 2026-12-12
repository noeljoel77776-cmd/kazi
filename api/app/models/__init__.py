"""SQLAlchemy models for the KAZI platform."""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import (
    ARRAY,
    Boolean,
    DateTime,
    Enum as SAEnum,
    Float,
    ForeignKey,
    Index,
    Integer,
    JSON,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy import func
from sqlalchemy.orm import Mapped, foreign, mapped_column, relationship

from app.db.base import Base, TimestampMixin
from app.models.enums import (
    AuthProvider,
    AccountStatus,
    CitizenshipDocument,
    IdentityStatus,
    BidStatus,
    ComplaintStatus,
    DisputeStatus,
    JobMode,
    JobStatus,
    MediaKind,
    OfferStatus,
    NotificationChannel,
    NotificationStatus,
    PaymentMethodType,
    PaymentStatus,
    ReviewStatus,
    Role,
    VerificationLevel,
    VerificationStatus,
    WorkerAvailability,
)


def _id() -> str:
    return uuid.uuid4().hex


def _now() -> datetime:
    """Timezone-aware default.

    The columns are `DateTime(timezone=True)`, so a naive `datetime.now()`
    produces objects that cannot be compared with the aware values loaded back
    from Postgres.
    """
    return datetime.now(UTC)


def pk() -> Mapped[str]:
    return mapped_column(String(32), primary_key=True, default=_id)


def enum_col(py_enum: type, name: str):
    """Native Postgres enum backed by the StrEnum values."""
    return SAEnum(py_enum, name=name, values_callable=lambda e: [m.value for m in e])


# ---------------------------------------------------------------------------
# Identity
# ---------------------------------------------------------------------------


class User(Base, TimestampMixin):
    __tablename__ = "users"

    id: Mapped[str] = pk()
    #: Nullable since Apple and Google sign-in create an account before a
    #: number is known. Still the identity for phone sign-in, and still
    #: required before someone can be contacted about a job.
    phone: Mapped[str | None] = mapped_column(
        String(24), unique=True, index=True, nullable=True
    )
    email: Mapped[str | None] = mapped_column(String(255), unique=True, nullable=True)
    full_name: Mapped[str] = mapped_column(String(160))
    roles: Mapped[list[str]] = mapped_column(ARRAY(String(16)), default=lambda: [Role.CUSTOMER.value])
    status: Mapped[AccountStatus] = mapped_column(
        enum_col(AccountStatus, "account_status"), default=AccountStatus.ACTIVE
    )
    phone_verified: Mapped[bool] = mapped_column(Boolean, default=False)

    #: Null until the person says why they are here. The app asks once, after
    #: the first sign-in, and routes them accordingly. Stored rather than
    #: inferred so the question survives a reinstall and is never asked twice.
    onboarded_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    #: Set only for staff. A customer signs in with a phone code; an
    #: administrator needs a credential that works from a desk, without waiting
    #: on an SMS to a handset that may not be theirs.
    password_hash: Mapped[str | None] = mapped_column(String(255), nullable=True)
    #: Consecutive failed password attempts, reset on success.
    failed_logins: Mapped[int] = mapped_column(Integer, default=0)
    #: Set when the count crosses the limit. A password is guessable in a way a
    #: one-time code is not, so this surface needs its own brake.
    locked_until: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    locale: Mapped[str] = mapped_column(String(5), default="en")
    suspended_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    #: The registration check — citizenship document and home location,
    #: approved by an administrator. Denormalised from the latest
    #: `AccountVerification` so every guarded request reads one column.
    identity_status: Mapped[IdentityStatus] = mapped_column(
        enum_col(IdentityStatus, "identity_status"),
        default=IdentityStatus.UNSUBMITTED,
        index=True,
    )
    #: The administrator's reason, shown to the person when they are rejected.
    identity_note: Mapped[str | None] = mapped_column(Text, nullable=True)
    #: Who they said they are when registering: "hire" (a task provider) or
    #: "work" (a worker). Steers where the app sends them; it grants nothing —
    #: becoming a worker still means building a profile once approved.
    intent: Mapped[str | None] = mapped_column(String(8), nullable=True)

    #: Profile picture. Nullable because nobody is made to supply one, and the
    #: clients fall back to initials, which are always available.
    #: `use_alter` because the reference runs both ways — an asset belongs to a
    #: user — and a plain pair of constraints would be a cycle to create.
    avatar_media_id: Mapped[str | None] = mapped_column(
        ForeignKey("media_assets.id", ondelete="SET NULL", use_alter=True),
        nullable=True,
    )

    worker_profile: Mapped[WorkerProfile | None] = relationship(
        back_populates="user", uselist=False, cascade="all, delete-orphan"
    )
    addresses: Mapped[list[Address]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )
    payment_methods: Mapped[list[PaymentMethod]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )

    @property
    def initials(self) -> str:
        parts = [p for p in self.full_name.split() if p]
        return "".join(p[0] for p in parts[:2]).upper() or "?"

    def has_role(self, role: Role) -> bool:
        return role.value in (self.roles or [])


class AccountVerification(Base):
    """
    One registration submission: a citizenship document and a home location.

    Kept as a history rather than overwritten, so a rejected submission and the
    reason for it are still there when the person tries again.
    """

    __tablename__ = "account_verifications"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    document_type: Mapped[CitizenshipDocument] = mapped_column(
        enum_col(CitizenshipDocument, "citizenship_document")
    )
    document_media_id: Mapped[str] = mapped_column(ForeignKey("media_assets.id"))
    #: Optional: the number printed on the document, to speed up the check.
    document_number: Mapped[str | None] = mapped_column(String(64), nullable=True)
    #: "hire" or "work", as chosen on the first registration step.
    intent: Mapped[str] = mapped_column(String(8), default="hire")
    lat: Mapped[float] = mapped_column(Float)
    lng: Mapped[float] = mapped_column(Float)
    #: Reported by the device, in metres. A pin dropped by hand far from the
    #: GPS fix is worth a second look, so both are kept.
    accuracy_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    gps_lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    gps_lng: Mapped[float | None] = mapped_column(Float, nullable=True)
    place_label: Mapped[str | None] = mapped_column(String(255), nullable=True)
    status: Mapped[IdentityStatus] = mapped_column(
        enum_col(IdentityStatus, "identity_status"), default=IdentityStatus.PENDING, index=True
    )
    reviewer_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    review_note: Mapped[str | None] = mapped_column(Text, nullable=True)
    submitted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    user: Mapped[User] = relationship(foreign_keys=[user_id])


class SocialIdentity(Base):
    """
    An Apple or Google account that may sign in as this user.

    Separate from `users` because one person can attach both, and because the
    provider's subject is the only stable key — an Apple user can hide their
    email, and a Google user can change theirs.
    """

    __tablename__ = "social_identities"
    __table_args__ = (UniqueConstraint("provider", "subject", name="uq_social_provider_subject"),)

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    provider: Mapped[AuthProvider] = mapped_column(enum_col(AuthProvider, "auth_provider"))
    #: The provider's `sub` claim. Stable for the life of the account.
    subject: Mapped[str] = mapped_column(String(255), index=True)
    email: Mapped[str | None] = mapped_column(String(255), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    user: Mapped[User] = relationship()


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token_hash: Mapped[str] = mapped_column(String(128), unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class OtpCode(Base):
    """Short-lived SMS codes. Only a hash of the code is stored."""

    __tablename__ = "otp_codes"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    code_hash: Mapped[str] = mapped_column(String(128))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    consumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Device(Base):
    __tablename__ = "devices"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    push_token: Mapped[str] = mapped_column(String(255), unique=True)
    platform: Mapped[str] = mapped_column(String(16))
    last_seen_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Address(Base):
    __tablename__ = "addresses"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    label: Mapped[str] = mapped_column(String(80))
    line1: Mapped[str] = mapped_column(String(255))
    ward: Mapped[str | None] = mapped_column(String(120), nullable=True)
    city: Mapped[str] = mapped_column(String(120), default="Dar es Salaam")
    lat: Mapped[float] = mapped_column(Float)
    lng: Mapped[float] = mapped_column(Float)
    is_default: Mapped[bool] = mapped_column(Boolean, default=False)

    user: Mapped[User] = relationship(back_populates="addresses")


# ---------------------------------------------------------------------------
# Worker marketplace
# ---------------------------------------------------------------------------


class Service(Base):
    __tablename__ = "services"

    id: Mapped[str] = pk()
    slug: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    name_en: Mapped[str] = mapped_column(String(80))
    name_sw: Mapped[str] = mapped_column(String(80))
    icon_path: Mapped[str] = mapped_column(Text)
    base_price: Mapped[int] = mapped_column(Integer)
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)

    tasks: Mapped[list[ServiceTask]] = relationship(
        back_populates="service", cascade="all, delete-orphan", lazy="selectin"
    )


class ServiceTask(Base):
    """
    A common job within a service, with the typical time and price it takes.

    Most customers are not posting something unusual — they want the grass cut
    or a tap fixed. Picking from this list is faster than describing it, and it
    gives the price estimate a grounded starting point.
    """

    __tablename__ = "service_tasks"

    id: Mapped[str] = pk()
    service_id: Mapped[str] = mapped_column(
        ForeignKey("services.id", ondelete="CASCADE"), index=True
    )
    name_en: Mapped[str] = mapped_column(String(120))
    name_sw: Mapped[str] = mapped_column(String(120))
    typical_duration: Mapped[str] = mapped_column(String(48))
    price_min: Mapped[int] = mapped_column(Integer)
    price_max: Mapped[int] = mapped_column(Integer)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    active: Mapped[bool] = mapped_column(Boolean, default=True)

    service: Mapped[Service] = relationship(back_populates="tasks")


class WorkerProfile(Base, TimestampMixin):
    __tablename__ = "worker_profiles"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), unique=True, index=True
    )
    headline: Mapped[str] = mapped_column(String(160))
    bio: Mapped[str | None] = mapped_column(Text, nullable=True)
    availability: Mapped[WorkerAvailability] = mapped_column(
        enum_col(WorkerAvailability, "worker_availability"),
        default=WorkerAvailability.OFFLINE,
        index=True,
    )
    verification: Mapped[VerificationLevel | None] = mapped_column(
        enum_col(VerificationLevel, "verification_level"), nullable=True
    )
    service_radius_km: Mapped[float] = mapped_column(Float, default=10.0)
    base_lat: Mapped[float] = mapped_column(Float)
    base_lng: Mapped[float] = mapped_column(Float)
    current_lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    current_lng: Mapped[float | None] = mapped_column(Float, nullable=True)
    location_updated_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    #: The last time this worker's app asked for requests waiting on them —
    #: both apps ask every few seconds while open. It is the only evidence the
    #: person can see an offer right now; `availability` is a switch that may
    #: have been flipped days ago and left on.
    listening_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    # Denormalised reputation, recomputed when a job completes or a review lands.
    rating: Mapped[float] = mapped_column(Float, default=0.0)
    rating_count: Mapped[int] = mapped_column(Integer, default=0)
    completed_jobs: Mapped[int] = mapped_column(Integer, default=0)
    completion_rate: Mapped[float] = mapped_column(Float, default=1.0)
    on_time_rate: Mapped[float] = mapped_column(Float, default=1.0)
    repeat_customer_rate: Mapped[float] = mapped_column(Float, default=0.0)
    cancellation_rate: Mapped[float] = mapped_column(Float, default=0.0)
    #: Jobs they accepted and never turned up for. The reliability rate is
    #: worked out from this and completed jobs, so it can also recover.
    no_show_count: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    #: A staff member's "KAZI Team" profile, for jobs they fulfil with people
    #: they trust. Never listed, matched or dispatched to.
    is_team: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    complaint_rate: Mapped[float] = mapped_column(Float, default=0.0)

    user: Mapped[User] = relationship(back_populates="worker_profile")
    skills: Mapped[list[WorkerSkill]] = relationship(
        back_populates="worker", cascade="all, delete-orphan", lazy="selectin"
    )
    price_items: Mapped[list[WorkerPriceItem]] = relationship(
        back_populates="worker", cascade="all, delete-orphan", lazy="selectin"
    )

    #: How long a published position is treated as where someone actually is.
    #: Beyond it the base location is used instead: a fix from last week is not
    #: evidence of being nearby, and ranking on one puts a worker at the top of
    #: a list for a place they left days ago.
    POSITION_FRESH_FOR = timedelta(minutes=20)

    #: How recently someone must have been heard from to read as "active now".
    #: Shorter than the position window, because presence is a claim about this
    #: moment while a position only has to be roughly right.
    ACTIVE_WITHIN = timedelta(minutes=6)

    @property
    def position_is_live(self) -> bool:
        if self.current_lat is None or self.location_updated_at is None:
            return False
        return datetime.now(UTC) - self.location_updated_at <= self.POSITION_FRESH_FOR

    @property
    def lat(self) -> float:
        return self.current_lat if self.position_is_live else self.base_lat

    @property
    def lng(self) -> float:
        return self.current_lng if self.position_is_live else self.base_lng

    @property
    def presence(self) -> str:
        """
        What to tell a customer about this worker right now.

        `availability` alone is a switch someone flipped, possibly days ago and
        possibly before closing the app — so "available" on its own cannot mean
        "here now". Recency is what separates the two.
        """
        if self.availability is WorkerAvailability.BUSY:
            return "on_a_job"
        if self.availability is not WorkerAvailability.AVAILABLE:
            return "offline"
        # Heard from lately: a location from the phone, or an open app (the
        # website included) listening for job requests.
        now = datetime.now(UTC)
        for seen in (self.location_updated_at, self.listening_at):
            if seen is not None and now - seen <= self.ACTIVE_WITHIN:
                return "active"
        return "available"


class WorkerSkill(Base):
    __tablename__ = "worker_skills"
    __table_args__ = (UniqueConstraint("worker_id", "service_id", name="uq_worker_service"),)

    id: Mapped[str] = pk()
    worker_id: Mapped[str] = mapped_column(
        ForeignKey("worker_profiles.id", ondelete="CASCADE"), index=True
    )
    service_id: Mapped[str] = mapped_column(ForeignKey("services.id", ondelete="CASCADE"))
    verified: Mapped[bool] = mapped_column(Boolean, default=False)

    worker: Mapped[WorkerProfile] = relationship(back_populates="skills")
    service: Mapped[Service] = relationship(lazy="joined")


class WorkerPriceItem(Base):
    __tablename__ = "worker_price_items"

    id: Mapped[str] = pk()
    worker_id: Mapped[str] = mapped_column(
        ForeignKey("worker_profiles.id", ondelete="CASCADE"), index=True
    )
    service_id: Mapped[str] = mapped_column(ForeignKey("services.id"))
    label: Mapped[str] = mapped_column(String(160))
    amount: Mapped[int] = mapped_column(Integer)
    unit: Mapped[str] = mapped_column(String(32), default="job")

    worker: Mapped[WorkerProfile] = relationship(back_populates="price_items")


class VerificationRequest(Base):
    """Identity documents sit behind this record and never reach a customer client."""

    __tablename__ = "verification_requests"

    id: Mapped[str] = pk()
    worker_id: Mapped[str] = mapped_column(
        ForeignKey("worker_profiles.id", ondelete="CASCADE"), index=True
    )
    level: Mapped[VerificationLevel] = mapped_column(enum_col(VerificationLevel, "verification_level"))
    status: Mapped[VerificationStatus] = mapped_column(
        enum_col(VerificationStatus, "verification_status"),
        default=VerificationStatus.PENDING,
        index=True,
    )
    document_refs: Mapped[list[str]] = mapped_column(ARRAY(Text), default=list)
    reviewer_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    review_notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    submitted_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


# ---------------------------------------------------------------------------
# Jobs
# ---------------------------------------------------------------------------


class Job(Base, TimestampMixin):
    __tablename__ = "jobs"
    __table_args__ = (
        Index("ix_jobs_customer_status", "customer_id", "status"),
        Index("ix_jobs_worker_status", "worker_id", "status"),
    )

    id: Mapped[str] = pk()
    reference: Mapped[str] = mapped_column(String(16), unique=True, index=True)
    customer_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    worker_id: Mapped[str | None] = mapped_column(
        ForeignKey("worker_profiles.id"), nullable=True, index=True
    )
    service_id: Mapped[str] = mapped_column(ForeignKey("services.id"))
    address_id: Mapped[str] = mapped_column(ForeignKey("addresses.id"))

    mode: Mapped[JobMode] = mapped_column(enum_col(JobMode, "job_mode"))
    status: Mapped[JobStatus] = mapped_column(
        enum_col(JobStatus, "job_status"), default=JobStatus.DRAFT, index=True
    )
    description: Mapped[str] = mapped_column(Text)
    task: Mapped[str] = mapped_column(String(120))
    estimated_duration: Mapped[str] = mapped_column(String(48))
    budget_min: Mapped[int] = mapped_column(Integer)
    budget_max: Mapped[int] = mapped_column(Integer)
    agreed_price: Mapped[int | None] = mapped_column(Integer, nullable=True)
    scheduled_for: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    photos: Mapped[list[str]] = mapped_column(ARRAY(Text), default=list)

    #: Raw KAZI Assist output, kept for audit and for tuning the classifier.
    assist_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)

    accepted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    en_route_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    arrived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    cancelled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    cancel_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    #: The listed reason picked (services/cancel_reasons.py); null before the
    #: list existed, and for staff cancellations.
    cancel_code: Mapped[str | None] = mapped_column(String(32), nullable=True)
    #: "customer", "worker" or "staff".
    cancelled_by: Mapped[str | None] = mapped_column(String(16), nullable=True)
    #: Team jobs only: who is going — [{"name", "phone", "lead"}].
    crew: Mapped[list | None] = mapped_column(JSON, nullable=True)
    #: A place in a team request (JobGroup): which kind of work, which place.
    group_id: Mapped[str | None] = mapped_column(
        ForeignKey("job_groups.id", ondelete="SET NULL"), nullable=True, index=True
    )
    group_role: Mapped[int | None] = mapped_column(Integer, nullable=True)
    group_slot: Mapped[int | None] = mapped_column(Integer, nullable=True)

    customer: Mapped[User] = relationship(foreign_keys=[customer_id], lazy="joined")
    worker: Mapped[WorkerProfile | None] = relationship(foreign_keys=[worker_id], lazy="joined")
    service: Mapped[Service] = relationship(lazy="joined")
    address: Mapped[Address] = relationship(lazy="joined")
    bids: Mapped[list[Bid]] = relationship(
        back_populates="job", cascade="all, delete-orphan", lazy="selectin"
    )
    events: Mapped[list[JobEvent]] = relationship(
        back_populates="job", cascade="all, delete-orphan", lazy="selectin"
    )
    payment: Mapped[Payment | None] = relationship(
        back_populates="job", uselist=False, cascade="all, delete-orphan", lazy="selectin"
    )
    offers: Mapped[list[JobOffer]] = relationship(
        back_populates="job", cascade="all, delete-orphan", lazy="selectin"
    )
    #: The uploads behind `photos`. A job keeps its photos as an ordered list
    #: of ids rather than a child table — the order is the customer's and the
    #: list is short — so the join is written by hand against the array. Read
    #: only: `photos` is the record, and this is the way to see it.
    photo_assets: Mapped[list[MediaAsset]] = relationship(
        "MediaAsset",
        primaryjoin=lambda: foreign(MediaAsset.id) == func.any(Job.photos),
        viewonly=True,
        lazy="selectin",
    )


class JobGroup(Base):
    """
    A customer asking for several people at once. Each place is an ordinary
    Job with `group_id` set, so bids, tracking, payment and ratings work per
    person exactly as for a single job.
    """

    __tablename__ = "job_groups"

    id: Mapped[str] = pk()
    reference: Mapped[str] = mapped_column(String(16), unique=True)
    customer_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    title: Mapped[str] = mapped_column(String(120))
    description: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class JobEvent(Base):
    __tablename__ = "job_events"

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    status: Mapped[JobStatus] = mapped_column(enum_col(JobStatus, "job_status"))
    actor_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    job: Mapped[Job] = relationship(back_populates="events")


class Bid(Base):
    __tablename__ = "bids"
    __table_args__ = (UniqueConstraint("job_id", "worker_user_id", name="uq_bid_job_worker"),)

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    worker_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    amount: Mapped[int] = mapped_column(Integer)
    estimated_duration: Mapped[str] = mapped_column(String(48))
    message: Mapped[str] = mapped_column(Text)
    status: Mapped[BidStatus] = mapped_column(
        enum_col(BidStatus, "bid_status"), default=BidStatus.SUBMITTED
    )
    #: Matching-engine score at submission; drives the "best match" badge.
    match_score: Mapped[float] = mapped_column(Float, default=0.0)
    #: What the customer last offered, when they countered. Haggling is normal
    #: here, so a bid is a conversation rather than a single number.
    counter_amount: Mapped[int | None] = mapped_column(Integer, nullable=True)
    counter_note: Mapped[str | None] = mapped_column(Text, nullable=True)
    rounds: Mapped[int] = mapped_column(Integer, default=0)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_now, onupdate=_now
    )
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    job: Mapped[Job] = relationship(back_populates="bids")
    worker_user: Mapped[User] = relationship(lazy="joined")
    messages: Mapped[list[BidMessage]] = relationship(
        back_populates="bid", cascade="all, delete-orphan", lazy="selectin"
    )


class BidMessage(Base):
    """One turn in a price negotiation, kept so both sides see the history."""

    __tablename__ = "bid_messages"

    id: Mapped[str] = pk()
    bid_id: Mapped[str] = mapped_column(ForeignKey("bids.id", ondelete="CASCADE"), index=True)
    author_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    #: "customer" or "worker" — who moved, without needing to resolve the user.
    author_role: Mapped[str] = mapped_column(String(16))
    amount: Mapped[int] = mapped_column(Integer)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    bid: Mapped[Bid] = relationship(back_populates="messages")


class JobOffer(Base):
    """
    A dispatch attempt: this job, offered to this worker, for this long.

    Instant jobs are not browsed — the matching engine ranks candidates and the
    job is offered to them one at a time, so the customer waits for an answer
    rather than choosing from a list.
    """

    __tablename__ = "job_offers"
    __table_args__ = (UniqueConstraint("job_id", "worker_id", name="uq_offer_job_worker"),)

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    worker_id: Mapped[str] = mapped_column(
        ForeignKey("worker_profiles.id", ondelete="CASCADE"), index=True
    )
    status: Mapped[OfferStatus] = mapped_column(
        enum_col(OfferStatus, "offer_status"), default=OfferStatus.OFFERED, index=True
    )
    #: Position in the ranked candidate list, 0 being the best match.
    rank: Mapped[int] = mapped_column(Integer, default=0)
    match_score: Mapped[float] = mapped_column(Float, default=0.0)
    quoted_price: Mapped[int] = mapped_column(Integer)
    distance_km: Mapped[float] = mapped_column(Float, default=0.0)
    eta_minutes: Mapped[int] = mapped_column(Integer, default=0)
    offered_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    responded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    decline_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    #: The customer chose this worker by name — a hire request, not dispatch.
    direct: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")

    job: Mapped[Job] = relationship(back_populates="offers")
    worker: Mapped[WorkerProfile] = relationship(lazy="joined")


class Message(Base):
    __tablename__ = "messages"

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    sender_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    body: Mapped[str] = mapped_column(Text)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    sender: Mapped[User] = relationship(lazy="joined")


# ---------------------------------------------------------------------------
# Payments
# ---------------------------------------------------------------------------


class PaymentMethod(Base):
    __tablename__ = "payment_methods"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    type: Mapped[PaymentMethodType] = mapped_column(enum_col(PaymentMethodType, "payment_method_type"))
    label: Mapped[str] = mapped_column(String(80))
    #: Masked handle only — a full instrument number is never stored.
    masked_ref: Mapped[str] = mapped_column(String(48))
    provider: Mapped[str] = mapped_column(String(48))
    is_default: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    user: Mapped[User] = relationship(back_populates="payment_methods")


class Payment(Base, TimestampMixin):
    __tablename__ = "payments"

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(
        ForeignKey("jobs.id", ondelete="CASCADE"), unique=True, index=True
    )
    payment_method_id: Mapped[str | None] = mapped_column(
        ForeignKey("payment_methods.id", ondelete="SET NULL"), nullable=True
    )
    status: Mapped[PaymentStatus] = mapped_column(
        enum_col(PaymentStatus, "payment_status"), default=PaymentStatus.INITIATED, index=True
    )
    currency: Mapped[str] = mapped_column(String(3), default="TZS")
    amount: Mapped[int] = mapped_column(Integer)
    #: KAZI's whole take: the customer's service fee plus the worker's commission.
    platform_fee: Mapped[int] = mapped_column(Integer)
    #: The part of platform_fee the customer paid on top of the job price
    #: (zero on KAZI Plus). The rest was taken from the worker's pay.
    customer_fee: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    worker_payout: Mapped[int] = mapped_column(Integer)
    provider: Mapped[str] = mapped_column(String(48))
    provider_ref: Mapped[str | None] = mapped_column(String(128), nullable=True)
    failure_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    authorized_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    captured_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    refunded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    job: Mapped[Job] = relationship(back_populates="payment")
    transactions: Mapped[list[PaymentTransaction]] = relationship(
        back_populates="payment", cascade="all, delete-orphan", lazy="selectin"
    )


class PaymentTransaction(Base):
    __tablename__ = "payment_transactions"

    id: Mapped[str] = pk()
    payment_id: Mapped[str] = mapped_column(ForeignKey("payments.id", ondelete="CASCADE"), index=True)
    status: Mapped[PaymentStatus] = mapped_column(enum_col(PaymentStatus, "payment_status"))
    amount: Mapped[int] = mapped_column(Integer)
    provider_ref: Mapped[str | None] = mapped_column(String(128), nullable=True)
    payload: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    payment: Mapped[Payment] = relationship(back_populates="transactions")


class Settlement(Base):
    __tablename__ = "settlements"

    id: Mapped[str] = pk()
    payment_id: Mapped[str] = mapped_column(
        ForeignKey("payments.id", ondelete="CASCADE"), unique=True
    )
    worker_id: Mapped[str] = mapped_column(ForeignKey("worker_profiles.id"), index=True)
    amount: Mapped[int] = mapped_column(Integer)
    settled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


# ---------------------------------------------------------------------------
# Trust and safety
# ---------------------------------------------------------------------------


class Review(Base):
    __tablename__ = "reviews"
    __table_args__ = (UniqueConstraint("job_id", "author_id", name="uq_review_job_author"),)

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    author_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    subject_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    rating: Mapped[int] = mapped_column(Integer)
    quality: Mapped[int | None] = mapped_column(Integer, nullable=True)
    professionalism: Mapped[int | None] = mapped_column(Integer, nullable=True)
    punctuality: Mapped[int | None] = mapped_column(Integer, nullable=True)
    communication: Mapped[int | None] = mapped_column(Integer, nullable=True)
    value: Mapped[int | None] = mapped_column(Integer, nullable=True)
    comment: Mapped[str | None] = mapped_column(Text, nullable=True)
    status: Mapped[ReviewStatus] = mapped_column(
        enum_col(ReviewStatus, "review_status"), default=ReviewStatus.PUBLISHED
    )
    #: AI moderation score, 0-1. Anything flagged is decided by a human agent.
    moderation_score: Mapped[float | None] = mapped_column(Float, nullable=True)
    moderation_note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    author: Mapped[User] = relationship(foreign_keys=[author_id], lazy="joined")


class Complaint(Base):
    __tablename__ = "complaints"

    id: Mapped[str] = pk()
    job_id: Mapped[str | None] = mapped_column(ForeignKey("jobs.id"), nullable=True)
    reporter_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    subject_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    category: Mapped[str] = mapped_column(String(64))
    body: Mapped[str] = mapped_column(Text)
    status: Mapped[ComplaintStatus] = mapped_column(
        enum_col(ComplaintStatus, "complaint_status"), default=ComplaintStatus.OPEN, index=True
    )
    assignee_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    #: SOS only: where the phone was, and when the safety team took it on.
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lng: Mapped[float | None] = mapped_column(Float, nullable=True)
    acknowledged_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class Dispute(Base):
    __tablename__ = "disputes"

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    opened_by_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    reason: Mapped[str] = mapped_column(Text)
    status: Mapped[DisputeStatus] = mapped_column(
        enum_col(DisputeStatus, "dispute_status"), default=DisputeStatus.OPEN, index=True
    )
    assignee_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    resolution: Mapped[str | None] = mapped_column(Text, nullable=True)
    refund_amount: Mapped[int | None] = mapped_column(Integer, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class FraudAlert(Base):
    __tablename__ = "fraud_alerts"

    id: Mapped[str] = pk()
    subject_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    job_id: Mapped[str | None] = mapped_column(ForeignKey("jobs.id"), nullable=True)
    #: 0-1 risk score. Scoring never auto-suspends an account.
    score: Mapped[float] = mapped_column(Float)
    signals: Mapped[list[str]] = mapped_column(ARRAY(Text), default=list)
    reviewed: Mapped[bool] = mapped_column(Boolean, default=False, index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


# ---------------------------------------------------------------------------
# Platform
# ---------------------------------------------------------------------------


class Notification(Base):
    __tablename__ = "notifications"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    channel: Mapped[NotificationChannel] = mapped_column(
        enum_col(NotificationChannel, "notification_channel")
    )
    status: Mapped[NotificationStatus] = mapped_column(
        enum_col(NotificationStatus, "notification_status"), default=NotificationStatus.QUEUED
    )
    title: Mapped[str] = mapped_column(String(160))
    body: Mapped[str] = mapped_column(Text)
    data: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class CrewPayout(Base):
    """One person's share of a team job's payout, recorded by the staff member."""

    __tablename__ = "crew_payouts"

    id: Mapped[str] = pk()
    job_id: Mapped[str] = mapped_column(ForeignKey("jobs.id", ondelete="CASCADE"), index=True)
    staff_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    name: Mapped[str] = mapped_column(String(120))
    phone: Mapped[str | None] = mapped_column(String(32), nullable=True)
    amount: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Subscription(Base):
    """A plan: "plus" (customers, no service fee) or "pro" (workers, no commission), weekly or monthly."""

    __tablename__ = "subscriptions"

    id: Mapped[str] = pk()
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    plan: Mapped[str] = mapped_column(String(16))
    #: active, ended (cancelled and run out) or lapsed (a renewal failed).
    status: Mapped[str] = mapped_column(String(16))
    price: Mapped[int] = mapped_column(Integer)
    #: "week" or "month".
    cycle: Mapped[str] = mapped_column(String(8), default="month", server_default="month")
    #: In the free first period; nothing has been charged yet.
    trial: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    payment_method_id: Mapped[str | None] = mapped_column(
        ForeignKey("payment_methods.id", ondelete="SET NULL"), nullable=True
    )
    auto_renew: Mapped[bool] = mapped_column(Boolean, default=True, server_default="true")
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    current_period_end: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class SubscriptionCharge(Base):
    __tablename__ = "subscription_charges"

    id: Mapped[str] = pk()
    subscription_id: Mapped[str] = mapped_column(ForeignKey("subscriptions.id", ondelete="CASCADE"), index=True)
    amount: Mapped[int] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(16))
    provider_ref: Mapped[str | None] = mapped_column(String(128), nullable=True)
    failure_reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class AuditLog(Base):
    __tablename__ = "audit_logs"

    id: Mapped[str] = pk()
    actor_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), nullable=True, index=True)
    action: Mapped[str] = mapped_column(String(80))
    entity_type: Mapped[str] = mapped_column(String(48))
    entity_id: Mapped[str] = mapped_column(String(48))
    metadata_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    ip: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class PlatformSetting(Base):
    __tablename__ = "platform_settings"

    key: Mapped[str] = mapped_column(String(64), primary_key=True)
    value: Mapped[dict] = mapped_column(JSON)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=_now, onupdate=_now
    )


# ---------------------------------------------------------------------------
# Media
# ---------------------------------------------------------------------------


class MediaAsset(Base):
    """
    One uploaded object: a job photo, an identity document, a profile picture.

    The bytes live in a storage backend; this row is the reference everything
    else keeps. Two columns carry the whole access model. `owner_id` is who
    uploaded it, and `kind` is what it is for — together they decide who may
    ever fetch it back, which is why neither is settable after the fact.
    """

    __tablename__ = "media_assets"
    __table_args__ = (
        # An upload repeated after a dropped connection is the same file
        # twice; the checksum lets it be recognised as one.
        Index("ix_media_owner_checksum", "owner_id", "checksum"),
    )

    id: Mapped[str] = pk()
    owner_id: Mapped[str] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), index=True
    )
    kind: Mapped[MediaKind] = mapped_column(enum_col(MediaKind, "media_kind"))
    backend: Mapped[str] = mapped_column(String(32), default="local")
    storage_key: Mapped[str] = mapped_column(String(255), unique=True)
    #: Sniffed from the bytes, never the header the client sent.
    content_type: Mapped[str] = mapped_column(String(64))
    byte_size: Mapped[int] = mapped_column(Integer)
    checksum: Mapped[str] = mapped_column(String(64))

    #: Set the moment something references it — a job posted with photos, a
    #: verification request submitted with documents. An attached asset can no
    #: longer be deleted by its uploader, because the record that points at it
    #: is not theirs to edit; an unattached one that is never used is litter,
    #: and can be swept.
    attached_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    #: `foreign_keys` because users and media point at each other: this column,
    #: and the avatar a user has chosen.
    owner: Mapped[User] = relationship(foreign_keys=[owner_id])
