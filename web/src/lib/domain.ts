/**
 * KAZI domain model.
 *
 * Mirrors the platform specification so the customer app, the worker app, and
 * the agent/admin panels can share one vocabulary. The customer prototype only
 * exercises a subset of these states; the rest are declared so nothing has to
 * be renamed later.
 */

export type Role = "customer" | "worker" | "agent" | "admin";

export type JobMode = "instant" | "bid";

/** Full platform lifecycle. The customer tracking timeline shows states 5–9. */
export const JOB_STATUS = [
  "draft",
  "requested",
  "matching",
  "bidding",
  "worker_selected",
  "worker_en_route",
  "arrived",
  "in_progress",
  "completed",
  "payment_pending",
  "paid",
  "disputed",
  "cancelled",
] as const;
export type JobStatus = (typeof JOB_STATUS)[number];

/** The five states the customer sees on the tracking screen, in order. */
export const TRACKED_STATUSES: JobStatus[] = [
  "worker_selected",
  "worker_en_route",
  "arrived",
  "in_progress",
  "completed",
];

export type WorkerAvailability = "available" | "busy" | "offline";

export const VERIFICATION_LEVELS = [
  "account_verified",
  "identity_verified",
  "skill_verified",
  "trusted_worker",
] as const;
export type VerificationLevel = (typeof VERIFICATION_LEVELS)[number];

/** Service categories, as specified. Used by the UI and by the AI classifier. */
export const SERVICES = [
  "Gardening",
  "Cleaning",
  "Carpentry",
  "Plumbing",
  "Electrical",
  "Painting",
  "Moving",
  "Furniture Assembly",
  "Landscaping",
  "Construction Assistance",
  "Appliance Repair",
  "Car Washing",
  "Handyman",
  "General Labor",
  "Other",
] as const;
export type Service = (typeof SERVICES)[number];

export const RATING_CATEGORIES = [
  "quality",
  "professionalism",
  "punctuality",
  "communication",
  "value",
] as const;
export type RatingCategory = (typeof RATING_CATEGORIES)[number];

export interface Reputation {
  rating: number;
  completedJobs: number;
  completionRate: number;
  onTimeRate: number;
  repeatCustomerRate: number;
  cancellationRate: number;
  complaintRate: number;
}

/**
 * The public shape of a worker. Identity documents and identity numbers are
 * deliberately absent — they are never sent to a customer client.
 */
export interface Worker {
  id: string;
  name: string;
  initials: string;
  headline: string;
  services: Service[];
  verification: VerificationLevel | null;
  availability: WorkerAvailability;
  rating: number;
  completedJobs: number;
  distanceKm: number;
  quotedPrice: number;
  etaMinutes: number | null;
  lat: number;
  lng: number;
}

export interface Bid {
  id: string;
  workerId: string;
  amount: number;
  estimatedDuration: string;
  message: string;
  bestMatch: boolean;
}

export interface Job {
  id: string;
  customerId: string;
  mode: JobMode;
  status: JobStatus;
  description: string;
  service: Service;
  task: string;
  estimatedDuration: string;
  budgetMin: number;
  budgetMax: number;
  addressLabel: string;
  scheduledFor: string;
  workerId: string | null;
  agreedPrice: number | null;
}

export const CURRENCY = { code: "TZS", display: "TSh" } as const;

/** TSh formatting — always grouped, never with decimals. */
export function tsh(amount: number): string {
  return `${CURRENCY.display} ${Math.round(amount).toLocaleString("en-US")}`;
}

/** Platform commission on a completed job. */
export const PLATFORM_FEE_RATE = 0.08;

export function platformFee(amount: number): number {
  return Math.round(amount * PLATFORM_FEE_RATE);
}
