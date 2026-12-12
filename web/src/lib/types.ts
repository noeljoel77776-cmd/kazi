/** Mirrors the FastAPI response schemas. Keep in step with app/schemas. */

export type JobStatus =
  | "draft"
  | "requested"
  | "matching"
  | "bidding"
  | "worker_selected"
  | "worker_en_route"
  | "arrived"
  | "in_progress"
  | "completed"
  | "payment_pending"
  | "paid"
  | "disputed"
  | "cancelled";

export type JobMode = "instant" | "bid";

export type VerificationLevel =
  | "account_verified"
  | "identity_verified"
  | "skill_verified"
  | "trusted_worker";

export type WorkerAvailability = "available" | "busy" | "offline";

export interface Tokens {
  access_token: string;
  refresh_token: string;
  token_type: string;
  expires_in: number;
}

export interface User {
  id: string;
  /** Null on an account created through Apple or Google that has no number yet. */
  phone: string | null;
  full_name: string;
  email: string | null;
  roles: string[];
  locale: string;
  phone_verified: boolean;
  initials: string;
  status: "active" | "suspended" | "pending_review" | "deleted";
  suspended_reason: string | null;
  /** Signed and short-lived. Null when they have not set a picture. */
  avatar_url: string | null;
  /**
   * The registration check. Anything but "approved" means the account can
   * browse but not hire or work; staff are exempt.
   */
  identity_status: IdentityStatus;
  /** Why a registration was rejected. */
  identity_note: string | null;
  /** Chosen at registration: "hire" (task provider) or "work" (worker). */
  intent: "hire" | "work" | null;
}

export type IdentityStatus = "unsubmitted" | "pending" | "approved" | "rejected";

export type CitizenshipDocument = "national_id" | "passport" | "voter_id" | "birth_certificate";

/** One registration submission: citizenship document and home location. */
export interface Registration {
  id: string;
  user_id: string;
  intent: "hire" | "work";
  document_type: CitizenshipDocument;
  document_number: string | null;
  lat: number;
  lng: number;
  gps_lat: number | null;
  gps_lng: number | null;
  accuracy_m: number | null;
  place_label: string | null;
  status: IdentityStatus;
  review_note: string | null;
  submitted_at: string;
  decided_at: string | null;
  document_url: string | null;
  document_content_type: string | null;
  user_name: string | null;
  user_phone: string | null;
}

/**
 * An uploaded photo or document.
 *
 * `url` is a path under the API root, signed and good for a few minutes. It
 * comes fresh with every response that carries it, so it is rendered, never
 * stored.
 */
export interface Media {
  id: string;
  kind: "job_photo" | "verification_document" | "avatar";
  content_type: string;
  byte_size: number;
  url: string;
}

export interface Address {
  id: string;
  label: string;
  line1: string;
  ward: string | null;
  city: string;
  lat: number;
  lng: number;
  is_default: boolean;
}

export interface ServiceTask {
  id: string;
  name_en: string;
  name_sw: string;
  typical_duration: string;
  price_min: number;
  price_max: number;
}

/** A GPS position with a human-readable name. */
export interface Place {
  label: string;
  ward: string | null;
  city: string;
  lat: number;
  lng: number;
  /** False when the geocoder was unreachable and `label` is coordinates. */
  resolved: boolean;
}

export interface Service {
  id: string;
  slug: string;
  name_en: string;
  name_sw: string;
  icon_path: string;
  base_price: number;
  active: boolean;
  tasks: ServiceTask[];
}

export type OfferStatus =
  | "offered"
  | "accepted"
  | "declined"
  | "expired"
  | "cancelled";

/** A single dispatch attempt: this job, offered to this worker, for this long. */
export interface Offer {
  id: string;
  job_id: string;
  worker_id: string;
  worker_name: string;
  status: OfferStatus;
  rank: number;
  quoted_price: number;
  distance_km: number;
  eta_minutes: number;
  expires_at: string;
  seconds_remaining: number;
  /** The customer chose this worker by name: a hire request, not dispatch. */
  direct: boolean;
  /** The whole answer window, for drawing the countdown as a share of it. */
  window_seconds: number;
  task: string;
  description: string;
  service_name: string;
  service_slug: string;
  estimated_duration: string | null;
  scheduled_for: string | null;
  customer_name: string;
  customer_since: string | null;
  customer_jobs: number;
  area: string;
  lat: number | null;
  lng: number | null;
  photo_count: number;
}

export interface WorkerSkill {
  service_id: string;
  slug: string;
  name_en: string;
  name_sw: string;
  verified: boolean;
}

export interface PriceItem {
  id: string;
  service_id: string;
  label: string;
  amount: number;
  unit: string;
}

/** How many jobs a worker took, finished and did not finish; how often reported. */
export interface WorkerRecord {
  taken: number;
  completed: number;
  not_completed: number;
  cancelled_by_worker: number;
  no_shows: number;
  in_progress: number;
  reports: number;
  member_since: string;
}

export interface Worker {
  /** On the worker's own profile page only. */
  record?: WorkerRecord | null;
  /**
   * "active" (available and heard from in the last few minutes), "available"
   * (switched on, not seen lately), "on_a_job" or "offline".
   */
  presence?: "active" | "available" | "on_a_job" | "offline";
  id: string;
  user_id: string;
  name: string;
  initials: string;
  avatar_url: string | null;
  headline: string;
  bio: string | null;
  verification: VerificationLevel | null;
  availability: WorkerAvailability;
  rating: number;
  rating_count: number;
  completed_jobs: number;
  completion_rate: number;
  on_time_rate: number;
  repeat_customer_rate: number;
  skills: WorkerSkill[];
  /** How far they travel for work, in km. */
  service_radius_km?: number | null;
  price_items: PriceItem[];
  lat: number;
  lng: number;
  distance_km: number | null;
  eta_minutes: number | null;
  quoted_price: number | null;
}

export interface JobEvent {
  status: JobStatus;
  note: string | null;
  created_at: string;
}

export interface Job {
  /** Once cancelled: why, and who did it. */
  cancel_reason?: string | null;
  cancelled_by?: "customer" | "worker" | "staff" | null;
  /** A place in a team request. */
  group_id?: string | null;
  group_title?: string | null;
  group_places?: number | null;
  group_places_left?: number | null;
  id: string;
  reference: string;
  status: JobStatus;
  mode: JobMode;
  description: string;
  task: string;
  service: Service;
  estimated_duration: string;
  budget_min: number;
  budget_max: number;
  agreed_price: number | null;
  scheduled_for: string;
  address: Address;
  photos: Media[];
  customer_id: string;
  customer_name: string;
  worker: Worker | null;
  bid_count: number;
  created_at: string;
  events: JobEvent[];
}

export interface BidMessage {
  author_role: "customer" | "worker";
  author_name: string;
  amount: number;
  note: string | null;
  created_at: string;
}

export interface Bid {
  id: string;
  job_id: string;
  worker_user_id: string;
  worker_name: string;
  worker_initials: string;
  worker_rating: number;
  worker_completed_jobs: number;
  worker_verification: VerificationLevel | null;
  amount: number;
  estimated_duration: string;
  message: string;
  status: string;
  match_score: number;
  best_match: boolean;
  /** The live number: whatever the last side put on the table. */
  current_amount: number;
  counter_amount: number | null;
  counter_note: string | null;
  rounds: number;
  /** Whose turn it is to move, or null once settled. */
  awaiting: "customer" | "worker" | null;
  messages: BidMessage[];
  created_at: string;
}

export interface AssistResult {
  category: string;
  task: string;
  duration: string;
  price_min: number;
  price_max: number;
  notes: string[];
  source: string;
}

export interface PaymentMethod {
  id: string;
  type: string;
  label: string;
  masked_ref: string;
  provider: string;
  is_default: boolean;
}

export interface PaymentQuote {
  amount: number;
  platform_fee: number;
  total: number;
  currency: string;
}

export interface Payment {
  id: string;
  job_id: string;
  status: string;
  currency: string;
  amount: number;
  platform_fee: number;
  worker_payout: number;
  provider: string;
  provider_ref: string | null;
  failure_reason: string | null;
  created_at: string;
}

export interface Review {
  id: string;
  job_id: string;
  author_name: string;
  subject_id: string;
  rating: number;
  comment: string | null;
  created_at: string;
}

export interface Notification {
  id: string;
  title: string;
  body: string;
  data: Record<string, unknown> | null;
  read_at: string | null;
  created_at: string;
}

/** One line of the platform's append-only record of who did what. */
export interface AuditEntry {
  id: string;
  actor_id: string | null;
  action: string;
  entity_type: string | null;
  entity_id: string | null;
  metadata: Record<string, unknown> | null;
  created_at: string;
}

/** A worker's request to be verified, as its owner and staff see it. */
export interface VerificationRequest {
  id: string;
  worker_id: string;
  worker_name: string;
  level: VerificationLevel;
  status: "pending" | "approved" | "rejected" | "info_requested";
  review_notes: string | null;
  documents: Media[];
  submitted_at: string;
  decided_at: string | null;
}

/** One page of History, plus what the filter bar shows about all of it. */
export interface HistoryPage {
  items: Job[];
  /** Jobs matching every filter, not just the ones loaded. */
  total: number;
  /** Per status chip: all, done, cancelled, disputed. */
  counts: Record<string, number>;
  /** What the matching, not-cancelled jobs came to. */
  value: number;
  /** Every service in this person's History, for the service picker. */
  services: { slug: string; name_en: string; name_sw: string }[];
  next_offset: number | null;
}

/** A listed reason for cancelling a job. */
export interface CancelReason {
  code: string;
  label_en: string;
  label_sw: string;
  /** "Something else": a few words are required. */
  needs_note: boolean;
}

/** What a customer has spent on KAZI, and what they still owe. */
export interface Spending {
  currency: string;
  total: number;
  this_month: number;
  last_month: number;
  jobs_paid: number;
  average: number;
  refunded: number;
  by_service: { slug: string; name_en: string; name_sw: string; total: number; jobs: number }[];
  by_month: { month: string; total: number }[];
  to_pay: { job_id: string; task: string; reference: string; amount: number; completed_at: string | null }[];
  to_pay_total: number;
  recent: { job_id: string; task: string; service_en: string; service_sw: string; amount: number; status: string; date: string }[];
}

/** A team request: several people, one request. */
export interface TeamRequest {
  id: string;
  reference: string;
  title: string;
  description: string;
  address: string | null;
  scheduled_for: string | null;
  places: number;
  filled: number;
  open: number;
  cancelled: number;
  roles: {
    role: number;
    task: string;
    service_slug: string;
    service_en: string;
    service_sw: string;
    budget_min: number;
    budget_max: number;
    estimated_duration: string;
    places: number;
    filled: number;
    slots: { job_id: string; slot: number; status: JobStatus; agreed_price: number | null; worker: Worker | null }[];
    offers: (Bid & { job_id: string })[];
  }[];
}

/** How someone pays KAZI: per job, or by a monthly plan (KAZI Plus / KAZI Pro). */
export interface Billing {
  role: "customer" | "worker";
  fee_rate: number;
  plan: { code: string; name: string; price: number; prices: { week: number; month: number }; break_even: number };
  trial_days: number;
  fees_last_30_days: number;
  current: {
    plan: string;
    name: string;
    price: number;
    cycle: "week" | "month";
    trial: boolean;
    auto_renew: boolean;
    renews_or_ends_at: string;
    started_at: string;
    payment_method_id: string | null;
  } | null;
  charges: { amount: number; status: "paid" | "failed"; date: string }[];
}
