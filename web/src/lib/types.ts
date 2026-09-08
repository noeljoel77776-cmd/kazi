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
  status: "active" | "suspended" | "deactivated";
  suspended_reason: string | null;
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

export interface Worker {
  id: string;
  user_id: string;
  name: string;
  initials: string;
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
  photos: string[];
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
