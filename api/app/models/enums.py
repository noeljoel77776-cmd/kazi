from enum import StrEnum


class Role(StrEnum):
    CUSTOMER = "customer"
    WORKER = "worker"
    AGENT = "agent"
    ADMIN = "admin"


class AccountStatus(StrEnum):
    ACTIVE = "active"
    SUSPENDED = "suspended"
    PENDING_REVIEW = "pending_review"
    DELETED = "deleted"


class JobMode(StrEnum):
    INSTANT = "instant"
    BID = "bid"


class JobStatus(StrEnum):
    DRAFT = "draft"
    REQUESTED = "requested"
    MATCHING = "matching"
    BIDDING = "bidding"
    WORKER_SELECTED = "worker_selected"
    WORKER_EN_ROUTE = "worker_en_route"
    ARRIVED = "arrived"
    IN_PROGRESS = "in_progress"
    COMPLETED = "completed"
    PAYMENT_PENDING = "payment_pending"
    PAID = "paid"
    DISPUTED = "disputed"
    CANCELLED = "cancelled"


#: Legal forward transitions. Anything not listed here is rejected by the service
#: layer, so a job can never skip from `requested` straight to `paid`.
JOB_TRANSITIONS: dict[JobStatus, set[JobStatus]] = {
    JobStatus.DRAFT: {JobStatus.REQUESTED, JobStatus.CANCELLED},
    JobStatus.REQUESTED: {JobStatus.MATCHING, JobStatus.BIDDING, JobStatus.CANCELLED},
    JobStatus.MATCHING: {JobStatus.WORKER_SELECTED, JobStatus.CANCELLED},
    JobStatus.BIDDING: {JobStatus.WORKER_SELECTED, JobStatus.CANCELLED},
    # A no-show going back to MATCHING/BIDDING is not a user-facing move: the
    # dispatcher does it directly (dispatch.reassign_if_no_show), so it is not
    # listed here where /status could reach it.
    JobStatus.WORKER_SELECTED: {JobStatus.WORKER_EN_ROUTE, JobStatus.CANCELLED},
    JobStatus.WORKER_EN_ROUTE: {JobStatus.ARRIVED, JobStatus.CANCELLED},
    JobStatus.ARRIVED: {JobStatus.IN_PROGRESS, JobStatus.CANCELLED},
    JobStatus.IN_PROGRESS: {JobStatus.COMPLETED, JobStatus.DISPUTED},
    JobStatus.COMPLETED: {JobStatus.PAYMENT_PENDING, JobStatus.DISPUTED},
    JobStatus.PAYMENT_PENDING: {JobStatus.PAID, JobStatus.DISPUTED},
    JobStatus.PAID: {JobStatus.DISPUTED},
    JobStatus.DISPUTED: {JobStatus.PAID, JobStatus.CANCELLED},
    JobStatus.CANCELLED: set(),
}


class WorkerAvailability(StrEnum):
    AVAILABLE = "available"
    BUSY = "busy"
    OFFLINE = "offline"


class VerificationLevel(StrEnum):
    ACCOUNT_VERIFIED = "account_verified"
    IDENTITY_VERIFIED = "identity_verified"
    SKILL_VERIFIED = "skill_verified"
    TRUSTED_WORKER = "trusted_worker"


#: Ordering used when deciding whether a new approval is an upgrade.
VERIFICATION_ORDER = [
    VerificationLevel.ACCOUNT_VERIFIED,
    VerificationLevel.IDENTITY_VERIFIED,
    VerificationLevel.SKILL_VERIFIED,
    VerificationLevel.TRUSTED_WORKER,
]


class VerificationStatus(StrEnum):
    PENDING = "pending"
    APPROVED = "approved"
    REJECTED = "rejected"
    INFO_REQUESTED = "info_requested"


class OfferStatus(StrEnum):
    """One dispatch attempt to one worker."""

    OFFERED = "offered"
    ACCEPTED = "accepted"
    DECLINED = "declined"
    EXPIRED = "expired"
    CANCELLED = "cancelled"


#: How long a worker has to answer before the job moves to the next candidate.
OFFER_TTL_SECONDS = 45

#: A customer who picks a worker themselves is asking that person, not the
#: nearest free hand, so the worker gets longer to see the request and answer.
HIRE_REQUEST_TTL_SECONDS = 600


class BidStatus(StrEnum):
    SUBMITTED = "submitted"
    #: The customer has countered; the ball is with the worker.
    COUNTERED = "countered"
    #: The worker has countered back; the ball is with the customer.
    REVISED = "revised"
    ACCEPTED = "accepted"
    REJECTED = "rejected"
    WITHDRAWN = "withdrawn"


#: Bids still in play — either side may act on them.
OPEN_BID_STATUSES = {
    BidStatus.SUBMITTED,
    BidStatus.COUNTERED,
    BidStatus.REVISED,
}


class PaymentStatus(StrEnum):
    INITIATED = "initiated"
    AUTHORIZED = "authorized"
    HELD = "held"
    CAPTURED = "captured"
    SETTLED = "settled"
    REFUNDED = "refunded"
    FAILED = "failed"


class PaymentMethodType(StrEnum):
    MOBILE_MONEY = "mobile_money"
    CARD = "card"
    BANK_TRANSFER = "bank_transfer"
    CASH = "cash"


class DisputeStatus(StrEnum):
    OPEN = "open"
    UNDER_REVIEW = "under_review"
    ESCALATED = "escalated"
    RESOLVED = "resolved"
    REJECTED = "rejected"


class ComplaintStatus(StrEnum):
    OPEN = "open"
    UNDER_REVIEW = "under_review"
    RESOLVED = "resolved"
    DISMISSED = "dismissed"


class ReviewStatus(StrEnum):
    PUBLISHED = "published"
    FLAGGED = "flagged"
    HIDDEN = "hidden"


class AuthProvider(StrEnum):
    """Third-party identity providers a person may sign in with."""

    APPLE = "apple"
    GOOGLE = "google"


class NotificationChannel(StrEnum):
    PUSH = "push"
    SMS = "sms"
    EMAIL = "email"
    IN_APP = "in_app"


class NotificationStatus(StrEnum):
    QUEUED = "queued"
    SENT = "sent"
    FAILED = "failed"
    READ = "read"


class MediaKind(StrEnum):
    """
    What an uploaded object is for, which decides who may ever see it.

    The kind is fixed at upload and never changes, so a document submitted for
    an identity check cannot later be re-labelled as a public profile picture.
    """

    #: A photo of the work to be done, shown to anyone who can see the job.
    JOB_PHOTO = "job_photo"
    #: An identity or skill document. Only its owner and staff ever see it.
    VERIFICATION_DOCUMENT = "verification_document"
    #: A profile picture, shown wherever the person is shown.
    AVATAR = "avatar"


class IdentityStatus(StrEnum):
    """
    Where an account stands with the registration check.

    Every customer and worker registers with a document showing Tanzanian
    citizenship and the place they live. Until an administrator approves that,
    the account can look around but cannot hire or work.
    """

    #: Signed in, but has not yet sent a document and a home location.
    UNSUBMITTED = "unsubmitted"
    #: Sent, waiting for an administrator.
    PENDING = "pending"
    APPROVED = "approved"
    #: Sent back with a reason; the person may submit again.
    REJECTED = "rejected"


class CitizenshipDocument(StrEnum):
    """Documents accepted as proof of Tanzanian citizenship."""

    NATIONAL_ID = "national_id"
    PASSPORT = "passport"
    VOTER_ID = "voter_id"
    BIRTH_CERTIFICATE = "birth_certificate"
