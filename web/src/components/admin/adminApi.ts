"use client";

import { download, request } from "@/lib/api";
import type { JobStatus, Registration, Review, User, Worker } from "@/lib/types";

/* Shapes returned by the admin console endpoints (api/app/api/v1/admin_console.py). */

export interface Person {
  id: string;
  name: string;
  phone: string | null;
  initials: string;
}

export interface Page<T> {
  total: number;
  items: T[];
}

export type AdminUser = User & {
  created_at: string;
  jobs_posted: number;
  jobs_worked: number;
  worker_id: string | null;
};

export interface AdminJobRow {
  id: string;
  reference: string;
  task: string;
  service: string;
  status: JobStatus;
  mode: string;
  price: number;
  customer: Person | null;
  worker: Person | null;
  area: string;
  created_at: string;
}

export interface AuditRow {
  id: string;
  action: string;
  entity_type: string;
  entity_id: string;
  metadata: Record<string, unknown> | null;
  actor_id: string | null;
  actor_name: string;
  created_at: string;
}

export interface Overview {
  window_days: number;
  kpis: Record<string, number>;
  previous: Record<string, number>;
  attention: Record<string, number>;
  trend: { date: string; jobs: number; gmv: number; revenue: number; signups: number }[];
  by_service: { service: string; jobs: number }[];
  by_status: Record<string, number>;
  fee_rate: number;
}

export interface PersonDetail {
  user: AdminUser;
  worker: Worker | null;
  registration: Registration | null;
  jobs: AdminJobRow[];
  spent: number;
  earned: number;
  reviews: Review[];
  complaints: number;
  active_sessions: number;
  addresses: { id: string; label: string; line1: string; lat: number; lng: number; is_default: boolean }[];
  history: AuditRow[];
}

export type AdminWorker = Worker & {
  phone: string | null;
  account_status: string;
  identity_status: string;
  service_radius_km: number;
  created_at: string;
};

export interface PaymentRow {
  id: string;
  job_id: string;
  reference: string;
  task: string;
  customer: Person | null;
  worker: Person | null;
  amount: number;
  fee: number;
  payout: number;
  total: number;
  status: string;
  provider: string;
  provider_ref: string | null;
  failure_reason: string | null;
  created_at: string;
  captured_at: string | null;
  refunded_at: string | null;
}

export interface JobDetail {
  job: Omit<import("@/lib/types").Job, "events"> & {
    customer_phone: string | null;
    worker_phone: string | null;
    events: { status: JobStatus; note: string | null; created_at: string; actor_name: string | null }[];
  };
  offers: { id: string; worker: string; status: string; direct: boolean; price: number; distance_km: number; offered_at: string; responded_at: string | null; reason: string | null }[];
  bids: { id: string; worker: string; amount: number; status: string; rounds: number; created_at: string }[];
  payment: PaymentRow | null;
  disputes: { id: string; reason: string; status: string; resolution: string | null; created_at: string }[];
  messages: { sender: string; body: string; created_at: string }[];
  can_cancel: boolean;
  can_request_worker: boolean;
}

export interface PayoutRow {
  id: string;
  amount: number;
  worker: Person | null;
  job_reference: string;
  task: string;
  created_at: string;
  settled_at: string | null;
}

export interface ComplaintRow {
  id: string;
  job_id: string | null;
  category: string;
  body: string;
  status: string;
  reporter: Person | null;
  subject: Person | null;
  created_at: string;
  resolved_at: string | null;
}

export interface DisputeRow {
  id: string;
  reason: string;
  status: string;
  resolution: string | null;
  refund_amount: number | null;
  created_at: string;
  opened_by: Person | null;
  job: AdminJobRow | null;
  payment: { status: string; total: number } | null;
}

export type AdminReview = Review & {
  status: string;
  subject_name: string;
  moderation_score: number | null;
  moderation_note: string | null;
};

export interface FraudRow {
  id: string;
  score: number;
  signals: string[];
  job_id: string | null;
  subject: Person | null;
  subject_status: string | null;
  created_at: string;
}

export interface TaskRow {
  id: string;
  name_en: string;
  name_sw: string;
  typical_duration: string;
  price_min: number;
  price_max: number;
  active: boolean;
  sort_order: number;
}

export interface ServiceRow {
  id: string;
  slug: string;
  name_en: string;
  name_sw: string;
  icon_path: string;
  base_price: number;
  active: boolean;
  sort_order: number;
  jobs: number;
  workers: number;
  tasks: TaskRow[];
}

export interface Rules {
  platform_fee_rate: number;
  hire_request_minutes: number;
  offer_seconds: number;
  max_dispatch_km: number;
  bid_invite_limit: number;
  notice: string;
  notice_tone: "info" | "warning" | "danger";
}

export interface PlanRow {
  user_id: string;
  name: string;
  phone: string | null;
  option: "per_job" | "plan";
  state: "per_job" | "trial" | "trial_cancelling" | "active" | "cancelling" | "renewal_due" | "lapsed" | "ended";
  plan: string | null;
  cycle: "week" | "month" | null;
  price: number | null;
  started_at: string | null;
  renews_or_ends_at: string | null;
  paid_total: number;
}

export interface PlanPrices {
  plus_weekly_price: number;
  plus_monthly_price: number;
  pro_weekly_price: number;
  pro_monthly_price: number;
  plan_trial_days: number;
  platform_fee_rate: number;
}

export interface PlansPage extends Page<PlanRow> {
  summary: {
    workers: number;
    workers_on_plan: number;
    customers: number;
    customers_on_plan: number;
    in_trial: number;
    cancelling: number;
    monthly_recurring: number;
    revenue_30d: number;
  };
  prices: PlanPrices;
}

export type StaffRow = AdminUser & { has_password: boolean; locked: boolean };

export type Segment = "all" | "customers" | "workers" | "workers_online" | "unverified" | "pending" | "staff";

const qs = (params: Record<string, string | number | boolean | undefined | null>) => {
  const s = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) if (v !== undefined && v !== null && v !== "") s.set(k, String(v));
  const out = s.toString();
  return out ? `?${out}` : "";
};

const send = <T,>(path: string, method: string, body?: unknown) =>
  request<T>(path, { method, body: body === undefined ? undefined : JSON.stringify(body) });

export const admin = {
  overview: (days = 30) => request<Overview>(`/admin/overview${qs({ days })}`),
  queues: () => request<Overview["attention"]>("/admin/queues"),

  people: (p: { q?: string; role?: string; account?: string; identity?: string; days?: string; limit?: number; offset?: number }) =>
    request<Page<AdminUser>>(`/admin/people${qs(p)}`),
  person: (id: string) => request<PersonDetail>(`/admin/people/${id}`),
  editPerson: (id: string, body: { full_name?: string; email?: string; locale?: string }) => send<AdminUser>(`/admin/people/${id}`, "PATCH", body),
  suspend: (id: string, reason: string) => send(`/admin/people/${id}/suspend`, "POST", { reason }),
  reinstate: (id: string) => send(`/admin/people/${id}/reinstate`, "POST"),
  revokeVerification: (id: string, reason: string) => send(`/admin/people/${id}/revoke-verification`, "POST", { reason }),
  signOut: (id: string) => send<{ sessions_revoked: number }>(`/admin/people/${id}/sign-out`, "POST"),
  message: (id: string, title: string, body: string, sms = false) => send(`/admin/people/${id}/message`, "POST", { title, body, sms }),
  closeAccount: (id: string) => send(`/admin/people/${id}`, "DELETE"),
  setRoles: (id: string, roles: string[]) => send<User>(`/admin/users/${id}/roles`, "PATCH", { roles }),

  workers: (p: { q?: string; availability?: string; verification?: string; service?: string; limit?: number; offset?: number }) =>
    request<Page<AdminWorker>>(`/admin/workers${qs(p)}`),
  editWorker: (id: string, body: { verification?: string; availability?: "offline"; headline?: string }) => send(`/admin/workers/${id}`, "PATCH", body),

  jobs: (p: { q?: string; status?: string; stuck?: boolean; service?: string; mode?: string; days?: string; limit?: number; offset?: number }) => request<Page<AdminJobRow>>(`/admin/jobs${qs(p)}`),
  job: (id: string) => request<JobDetail>(`/admin/jobs/${id}`),
  cancelJob: (id: string, reason: string) => send(`/admin/jobs/${id}/cancel`, "POST", { reason }),
  requestWorker: (id: string, worker_id: string) => send<{ requested: string }>(`/admin/jobs/${id}/request-worker`, "POST", { worker_id }),
  noteJob: (id: string, note: string) => send(`/admin/jobs/${id}/note`, "POST", { note }),

  payments: (p: { status?: string; q?: string; provider?: string; days?: string; limit?: number; offset?: number }) =>
    request<Page<PaymentRow> & { totals: { gmv: number; revenue: number; refunded: number } }>(`/admin/payments${qs(p)}`),
  refund: (jobId: string) => send(`/admin/payments/${jobId}/refund`, "POST"),
  payouts: (state: "pending" | "settled") => request<{ owed: number; items: PayoutRow[] }>(`/admin/payouts${qs({ state })}`),
  settle: (ids: string[]) => send<{ settled: number; total: number }>(`/admin/payouts/settle`, "POST", { ids }),

  complaints: (state: "open" | "closed" | "all") => request<ComplaintRow[]>(`/admin/complaints${qs({ state })}`),
  decideComplaint: (id: string, status: string, note: string) => send(`/admin/complaints/${id}`, "POST", { status, note }),
  disputes: (state: "open" | "closed") => request<DisputeRow[]>(`/admin/disputes${qs({ state })}`),
  decideDispute: (id: string, status: string, resolution: string, refund: boolean) => send(`/admin/disputes/${id}`, "POST", { status, resolution, refund }),
  reviews: (p: { status?: string; max_rating?: number }) => request<AdminReview[]>(`/admin/reviews${qs(p)}`),
  moderate: (id: string, decision: "publish" | "hide") => send(`/admin/reviews/${id}/${decision}`, "POST"),
  fraud: (reviewed: boolean) => request<FraudRow[]>(`/admin/fraud-alerts${qs({ reviewed })}`),
  fraudReviewed: (id: string) => send(`/admin/fraud-alerts/${id}/reviewed`, "POST"),

  catalog: () => request<ServiceRow[]>(`/admin/catalog`),
  addService: (body: { name_en: string; name_sw: string; base_price: number; slug?: string }) => send<ServiceRow>(`/admin/catalog`, "POST", body),
  editService: (id: string, body: Partial<Pick<ServiceRow, "name_en" | "name_sw" | "base_price" | "active" | "sort_order" | "icon_path">>) =>
    send<ServiceRow>(`/admin/catalog/${id}`, "PUT", body),
  addTask: (serviceId: string, body: Omit<TaskRow, "id" | "sort_order">) => send<ServiceRow>(`/admin/catalog/${serviceId}/tasks`, "POST", body),
  editTask: (id: string, body: Partial<Omit<TaskRow, "id">>) => send<ServiceRow>(`/admin/tasks/${id}`, "PUT", body),

  audience: (segment: Segment) => request<{ count: number }>(`/admin/broadcast/audience${qs({ segment })}`),
  broadcast: (body: { segment: Segment; title: string; body: string; sms: boolean }) => send<{ sent: number }>(`/admin/broadcast`, "POST", body),
  broadcasts: () => request<AuditRow[]>(`/admin/broadcasts`),

  rules: () => request<{ rules: Rules; limits: Record<string, [number, number]> }>(`/admin/rules`),
  subscriptions: (p: { who: "workers" | "customers"; option?: string; q?: string; limit?: number; offset?: number }) =>
    request<PlansPage>(`/admin/subscriptions${qs(p)}`),
  saveRules: (body: Partial<Rules> | Partial<PlanPrices>) => send<{ rules: Rules }>(`/admin/rules`, "PUT", body),

  staff: () => request<StaffRow[]>(`/admin/staff`),
  addStaff: (body: { full_name: string; email: string; password: string; role: "agent" | "admin" }) => send(`/admin/staff`, "POST", body),
  resetPassword: (id: string, password: string) => send(`/admin/staff/${id}/password`, "POST", { password }),
  removeStaff: (id: string) => send(`/admin/staff/${id}`, "DELETE"),

  activity: (p: { q?: string; entity_type?: string; staff_only?: boolean; actor?: string; days?: string; limit?: number; offset?: number }) =>
    request<Page<AuditRow>>(`/admin/activity${qs(p)}`),
  export: (kind: "users" | "workers" | "jobs" | "payments" | "payouts" | "activity") =>
    download(`/admin/export/${kind}`, `kazi-${kind}-${new Date().toISOString().slice(0, 10)}.csv`),
};


/* ------------------------------------------------------------------ safety */

export interface SafetyPerson extends Person {
  role: "customer" | "worker" | null;
}

export interface SafetyJob {
  id: string;
  reference: string;
  task: string;
  status: JobStatus;
  address: string | null;
  lat: number | null;
  lng: number | null;
}

export interface SafetyAlert {
  id: string;
  category: string;
  body: string;
  status: "open" | "under_review" | "resolved" | "dismissed";
  created_at: string;
  acknowledged_at: string | null;
  resolved_at: string | null;
  lat: number | null;
  lng: number | null;
  raised_by: SafetyPerson | null;
  other: SafetyPerson | null;
  handler: Person | null;
  job: SafetyJob | null;
}

export interface ActiveJob extends SafetyJob {
  customer: SafetyPerson | null;
  worker: SafetyPerson | null;
  worker_lat: number | null;
  worker_lng: number | null;
  worker_seen_at: string | null;
  worker_seen_minutes: number | null;
  arrive_by: string | null;
  late: boolean;
  accepted_at: string | null;
}

export interface SafetyDesk {
  alerts: SafetyAlert[];
  reports: SafetyAlert[];
  active_jobs: ActiveJob[];
  counts: { open_alerts: number | null; active_jobs: number; late_jobs: number; reports: number };
}

export const safety = {
  desk: (alerts: "open" | "closed") => request<SafetyDesk>(`/admin/safety?alerts=${alerts}`),
  acknowledge: (id: string) => request<{ status: string }>(`/admin/safety/${id}/acknowledge`, { method: "POST" }),
  resolve: (id: string, note: string) =>
    request<{ status: string }>(`/admin/safety/${id}/resolve`, { method: "POST", body: JSON.stringify({ note }) }),
};


/* -------------------------------------------------------------- fulfilment */

export interface OpenJob {
  id: string;
  reference: string;
  task: string;
  description: string;
  service_en: string;
  service_sw: string;
  status: "matching" | "bidding";
  mode: string;
  budget_min: number;
  budget_max: number;
  estimated_duration: string;
  address: string | null;
  lat: number | null;
  lng: number | null;
  customer_first_name: string | null;
  created_at: string;
  waiting_minutes: number;
  open_bids: number;
  you_bid: boolean;
  can_take: boolean;
}

export interface CrewMember {
  name: string;
  phone?: string | null;
  lead?: boolean;
}

export interface TeamJob {
  id: string;
  reference: string;
  task: string;
  status: JobStatus;
  agreed_price: number | null;
  address: string | null;
  lat: number | null;
  lng: number | null;
  customer: { name: string | null; phone: string | null };
  crew: CrewMember[];
  next_step: "worker_en_route" | "arrived" | "in_progress" | "completed" | null;
  paid: boolean;
  payout: number | null;
  shared: number;
}

const post = <T,>(path: string, body: unknown, method = "POST") =>
  request<T>(path, { method, body: JSON.stringify(body) });

export const fulfil = {
  open: (olderThan = 0) => request<OpenJob[]>(`/admin/fulfil/open?older_than=${olderThan}`),
  mine: () => request<TeamJob[]>("/admin/fulfil/mine"),
  take: (id: string, price: number) => post(`/admin/fulfil/${id}/take`, { price }),
  bid: (id: string, amount: number, estimated_duration: string, message: string) =>
    post(`/admin/fulfil/${id}/bid`, { amount, estimated_duration, message }),
  crew: (id: string, members: CrewMember[]) => post(`/admin/fulfil/${id}/crew`, { members }, "PUT"),
  step: (id: string, status: string) => post(`/admin/fulfil/${id}/step`, { status }),
  share: (id: string, shares: { name: string; phone?: string; amount: number }[]) =>
    post<{ shared: number; kept: number }>(`/admin/fulfil/${id}/share`, { shares }),
};
