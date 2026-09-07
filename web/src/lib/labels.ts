import type { JobStatus, VerificationLevel } from "./types";
import { tp, type TP } from "./i18n";

export const STATUS_LABEL: Record<JobStatus, TP> = {
  draft: tp("Draft", "Rasimu"),
  requested: tp("Requested", "Imeombwa"),
  matching: tp("Finding workers", "Kutafuta wafanyakazi"),
  bidding: tp("Taking bids", "Inapokea bei"),
  worker_selected: tp("Worker selected", "Mfanyakazi amechaguliwa"),
  worker_en_route: tp("On the way", "Njiani"),
  arrived: tp("Arrived", "Amefika"),
  in_progress: tp("In progress", "Inaendelea"),
  completed: tp("Completed", "Imekamilika"),
  payment_pending: tp("Awaiting payment", "Inasubiri malipo"),
  paid: tp("Paid", "Imelipwa"),
  disputed: tp("Disputed", "Kuna mgogoro"),
  cancelled: tp("Cancelled", "Imesitishwa"),
};

/** The five states a customer watches on the tracking timeline, in order. */
export const TRACKED: JobStatus[] = [
  "worker_selected",
  "worker_en_route",
  "arrived",
  "in_progress",
  "completed",
];

export const NEXT_WORKER_ACTION: Partial<Record<JobStatus, { next: JobStatus; label: TP }>> = {
  worker_selected: { next: "worker_en_route", label: tp("Start the trip", "Anza safari") },
  worker_en_route: { next: "arrived", label: tp("Mark as arrived", "Weka amefika") },
  arrived: { next: "in_progress", label: tp("Start the job", "Anza kazi") },
  in_progress: { next: "completed", label: tp("Complete the job", "Kamilisha kazi") },
};

export const VERIFICATION_LABEL: Record<VerificationLevel, TP> = {
  account_verified: tp("Account verified", "Akaunti imethibitishwa"),
  identity_verified: tp("ID verified", "ID imethibitishwa"),
  skill_verified: tp("Skill verified", "Ujuzi umethibitishwa"),
  trusted_worker: tp("Trusted worker", "Mfanyakazi wa kuaminika"),
};

/** Colour family for a status pill. */
export function statusTone(
  status: JobStatus,
): "brand" | "accent" | "success" | "danger" {
  if (status === "paid" || status === "completed") return "success";
  if (status === "cancelled" || status === "disputed") return "danger";
  if (status === "bidding" || status === "matching") return "accent";
  return "brand";
}

export function serviceName(
  s: { name_en: string; name_sw: string },
  lang: string,
): string {
  return lang === "sw" ? s.name_sw : s.name_en;
}
