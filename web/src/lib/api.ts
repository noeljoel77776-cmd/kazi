"use client";

import type {
  Billing,
  CancelReason,
  TeamRequest,
  Spending,
  HistoryPage,
  Address,
  AssistResult,
  AuditEntry,
  Bid,
  CitizenshipDocument,
  IdentityStatus,
  Job,
  Media,
  Notification,
  Offer,
  Payment,
  PaymentMethod,
  PaymentQuote,
  Place,
  Registration,
  Review,
  Service,
  Tokens,
  User,
  VerificationRequest,
  Worker,
} from "./types";

export const BASE =
  process.env.NEXT_PUBLIC_API_URL ?? "http://127.0.0.1:4000/api/v1";

const ACCESS_KEY = "kazi.access";
const REFRESH_KEY = "kazi.refresh";

export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
    this.name = "ApiError";
  }
}

export const tokens = {
  get access() {
    if (typeof window === "undefined") return null;
    return window.localStorage.getItem(ACCESS_KEY);
  },
  get refresh() {
    if (typeof window === "undefined") return null;
    return window.localStorage.getItem(REFRESH_KEY);
  },
  save(pair: Tokens) {
    window.localStorage.setItem(ACCESS_KEY, pair.access_token);
    window.localStorage.setItem(REFRESH_KEY, pair.refresh_token);
  },
  clear() {
    window.localStorage.removeItem(ACCESS_KEY);
    window.localStorage.removeItem(REFRESH_KEY);
  },
};

async function refreshAccess(): Promise<boolean> {
  const refresh = tokens.refresh;
  if (!refresh) return false;
  const res = await fetch(`${BASE}/auth/refresh`, {
    method: "POST",
    headers: { "content-type": "application/json", "x-kazi-client": "web" },
    body: JSON.stringify({ refresh_token: refresh }),
  });
  if (!res.ok) {
    tokens.clear();
    if (res.status === 403 && res.headers.get("x-kazi-closed") === "web") webClosed();
    return false;
  }
  tokens.save((await res.json()) as Tokens);
  return true;
}

/** Signs out of the website and goes home, once, when the web is closed. */
let closing = false;
/** True once the site has learned it is closed and is on its way home. */
export function webClosing() {
  return closing;
}
export function webClosed() {
  if (typeof window === "undefined" || closing) return;
  closing = true;
  tokens.clear();
  window.dispatchEvent(new Event("kazi:web-closed"));
  if (window.location.pathname !== "/") window.location.assign("/");
  else window.location.reload();
}

export async function request<T>(
  path: string,
  init: RequestInit = {},
  retry = true,
): Promise<T> {
  const access = tokens.access;
  const res = await fetch(`${BASE}${path}`, {
    ...init,
    headers: {
      "content-type": "application/json",
      "accept-language": currentLang(),
      // Lets the API apply the website's own switch (the apps have theirs).
      "x-kazi-client": "web",
      ...(access ? { authorization: `Bearer ${access}` } : {}),
      ...init.headers,
    },
  });

  // The website has been switched off: whoever this is, they are signed out
  // here and sent to the home page (see FeaturesProvider). Staff never get
  // this answer, so the console stays reachable.
  if (res.status === 403 && res.headers.get("x-kazi-closed") === "web") {
    webClosed();
  }

  // One transparent refresh attempt, then give up and let the caller sign in.
  if (res.status === 401 && retry && (await refreshAccess())) {
    return request<T>(path, init, false);
  }

  if (!res.ok) {
    let detail = res.statusText;
    try {
      const body = await res.json();
      detail = typeof body.detail === "string" ? body.detail : Array.isArray(body.detail) ? fieldErrors(body.detail) : detail;
    } catch {
      /* non-JSON error body */
    }
    throw new ApiError(res.status, detail);
  }

  if (res.status === 204) return undefined as T;
  return (await res.json()) as T;
}

/**
 * A media path from the API turned into something `<img src>` can load.
 *
 * The API returns paths, not absolute URLs, because only the client knows
 * which backend it is talking to. The signature is already in the path.
 */
export function mediaSrc(url: string): string {
  return `${BASE}${url}`;
}

/**
 * Uploads one file and returns the reference to submit with a job or a
 * verification request.
 *
 * Not routed through `request`, which sets a JSON content type: a multipart
 * body needs the boundary the browser generates, so the header is left off
 * deliberately and the browser fills it in.
 */
export async function uploadMedia(
  file: File,
  kind: Media["kind"],
  retry = true,
): Promise<Media> {
  const form = new FormData();
  form.append("file", file);
  form.append("kind", kind);

  const access = tokens.access;
  const res = await fetch(`${BASE}/media`, {
    method: "POST",
    body: form,
    headers: { "accept-language": currentLang(), ...(access ? { authorization: `Bearer ${access}` } : {}) },
  });

  if (res.status === 401 && retry && (await refreshAccess())) {
    return uploadMedia(file, kind, false);
  }
  if (!res.ok) {
    let detail = res.statusText;
    try {
      const body = await res.json();
      detail = typeof body.detail === "string" ? body.detail : Array.isArray(body.detail) ? fieldErrors(body.detail) : detail;
    } catch {
      /* non-JSON error body */
    }
    throw new ApiError(res.status, detail);
  }
  return (await res.json()) as Media;
}

const post = <T,>(path: string, body?: unknown) =>
  request<T>(path, { method: "POST", body: body ? JSON.stringify(body) : undefined });

const patch = <T,>(path: string, body?: unknown) =>
  request<T>(path, { method: "PATCH", body: body ? JSON.stringify(body) : undefined });

export const api = {
  // auth
  startPhone: (phone: string, full_name?: string) =>
    post<{ sent: boolean; expires_in_seconds: number; dev_code: string | null }>(
      "/auth/phone/start",
      { phone, full_name },
    ),
  verifyPhone: (phone: string, code: string) =>
    post<Tokens>("/auth/phone/verify", { phone, code }),
  passwordSignIn: (email: string, password: string) =>
    post<Tokens>("/auth/password", { email, password }),
  logout: () => post<void>("/auth/logout", { refresh_token: tokens.refresh }),
  me: () => request<User>("/auth/me"),
  updateMe: (
    patch: Partial<Pick<User, "full_name" | "email" | "locale">> & {
      /** An id to set the picture, or an explicit null to remove it. */
      avatar_media_id?: string | null;
    },
  ) => request<User>("/me", { method: "PATCH", body: JSON.stringify(patch) }),

  // media
  upload: uploadMedia,
  deleteMedia: (id: string) => request<void>(`/media/${id}`, { method: "DELETE" }),

  // catalogue
  services: () => request<Service[]>("/services"),

  // geo
  reverseGeocode: (lat: number, lng: number) =>
    request<Place>(`/geo/reverse?lat=${lat}&lng=${lng}`),

  // workers
  workers: (params: {
    lat?: number;
    lng?: number;
    service?: string;
    verified_only?: boolean;
  } = {}) => {
    const q = new URLSearchParams();
    for (const [k, v] of Object.entries(params)) {
      if (v !== undefined) q.set(k, String(v));
    }
    const qs = q.toString();
    return request<Worker[]>(`/workers${qs ? `?${qs}` : ""}`);
  },
  worker: (id: string) => request<Worker>(`/workers/${id}`),
  workerReviews: (id: string) => request<Review[]>(`/workers/${id}/reviews`),

  // addresses and payment
  addresses: () => request<Address[]>("/me/addresses"),
  createAddress: (body: Omit<Address, "id">) => post<Address>("/me/addresses", body),
  paymentMethods: () => request<PaymentMethod[]>("/me/payment-methods"),
  addPaymentMethod: (body: {
    type: string;
    label: string;
    masked_ref: string;
    is_default?: boolean;
  }) => post<PaymentMethod>("/me/payment-methods", body),

  // jobs
  assist: (description: string) => post<AssistResult>("/jobs/assist", { description }),
  createJob: (body: Record<string, unknown>) => post<Job>("/jobs", body),
  jobs: (role: "customer" | "worker" = "customer", active?: boolean) => {
    const q = new URLSearchParams({ role });
    if (active !== undefined) q.set("active", String(active));
    return request<Job[]>(`/jobs?${q}`);
  },
  /** Finished jobs, filtered, sorted and paged by the server. */
  jobHistory: (params: Record<string, string>, offset = 0, limit = 20) =>
    request<HistoryPage>(
      `/jobs/history?${new URLSearchParams({ ...params, offset: String(offset), limit: String(limit) })}`,
    ),
  openJobs: () => request<Job[]>("/jobs/open"),
  teamRequest: (id: string) => request<TeamRequest>(`/team-requests/${id}`),
  createTeamRequest: (body: Record<string, unknown>) => post<{ id: string }>("/team-requests", body),
  closeTeamRequest: (id: string) => post(`/team-requests/${id}/close`, {}),

  // --- registration check
  myRegistration: () => request<Registration | null>("/me/registration"),
  submitRegistration: (body: {
    intent: "hire" | "work";
    document_type: CitizenshipDocument;
    document_media_id: string;
    document_number?: string;
    lat: number;
    lng: number;
    gps_lat: number;
    gps_lng: number;
    accuracy_m?: number;
    place_label?: string;
  }) => post<User>("/me/registration", body),
  registrations: (status: IdentityStatus = "pending") =>
    request<Registration[]>(`/admin/registrations?status=${status}`),
  approveRegistration: (id: string) => post<Registration>(`/admin/registrations/${id}/approve`, {}),
  rejectRegistration: (id: string, reason: string) =>
    post<Registration>(`/admin/registrations/${id}/reject`, { reason }),

  // --- working on KAZI
  myWorker: () => request<Worker | null>("/workers/me"),
  earnings: () => request<Earnings>("/workers/me/earnings"),
  spending: () => request<Spending>("/me/spending"),
  billing: () => request<Billing>("/me/billing"),
  subscribe: (payment_method_id: string, cycle: "week" | "month") =>
    post<Billing>("/me/billing/subscribe", { payment_method_id, cycle }),
  cancelPlan: () => post<Billing>("/me/billing/cancel"),
  resumePlan: () => post<Billing>("/me/billing/resume"),
  saveWorkerProfile: (body: {
    headline: string;
    bio?: string;
    base_lat: number;
    base_lng: number;
    service_radius_km: number;
    service_slugs: string[];
  }) => post<Worker>("/workers/me/profile", body),
  /** Changes only what is passed: headline, about text, travel distance. */
  editWorkerProfile: (body: { headline?: string; bio?: string; service_radius_km?: number }) =>
    patch<Worker>("/workers/me/profile", body),
  /** The full set of services offered; new ones start unverified. */
  setSkills: (service_slugs: string[]) =>
    request<Worker>("/workers/me/skills", { method: "PUT", body: JSON.stringify({ service_slugs }) }),
  setAvailability: (availability: "available" | "offline") =>
    request<Worker>("/workers/me/availability", {
      method: "PATCH",
      body: JSON.stringify({ availability }),
    }),
  job: (id: string) => request<Job>(`/jobs/${id}`),
  matches: (id: string) => request<Worker[]>(`/jobs/${id}/matches`),
  setStatus: (id: string, status: string, note?: string) =>
    post<Job>(`/jobs/${id}/status`, { status, note }),
  cancelReasons: (id: string) => request<CancelReason[]>(`/jobs/${id}/cancel-reasons`),
  /** `reason` is a code from cancelReasons; `note` is required for "other". */
  cancelJob: (id: string, reason: string, note?: string) =>
    post<Job>(`/jobs/${id}/cancel`, { reason, ...(note ? { note } : {}) }),
  assign: (jobId: string, workerId: string) =>
    post<Job>(`/jobs/${jobId}/assign/${workerId}`),

  // dispatch offers
  offer: (jobId: string) => request<Offer | null>(`/jobs/${jobId}/offer`),
  myOffers: () => request<Offer[]>("/jobs/offers/mine"),
  acceptOffer: (jobId: string) => post<Job>(`/jobs/${jobId}/offer/accept`),
  declineOffer: (jobId: string, reason?: string) =>
    post<Offer | null>(`/jobs/${jobId}/offer/decline`, { reason }),

  // bids
  bids: (jobId: string) => request<Bid[]>(`/jobs/${jobId}/bids`),
  submitBid: (jobId: string, body: { amount: number; estimated_duration: string; message: string }) =>
    post<Bid>(`/jobs/${jobId}/bids`, body),
  acceptBid: (jobId: string, bidId: string) =>
    post<Job>(`/jobs/${jobId}/bids/${bidId}/accept`),
  counterBid: (jobId: string, bidId: string, amount: number, note?: string) =>
    post<Bid>(`/jobs/${jobId}/bids/${bidId}/counter`, { amount, note }),
  withdrawBid: (jobId: string, bidId: string) =>
    post<Bid>(`/jobs/${jobId}/bids/${bidId}/withdraw`),

  // payment
  quote: (jobId: string) => request<PaymentQuote>(`/jobs/${jobId}/payment/quote`),
  pay: (jobId: string, payment_method_id: string) =>
    post<Payment>(`/jobs/${jobId}/payment`, { payment_method_id }),

  // reviews
  review: (jobId: string, body: Record<string, unknown>) =>
    post<Review>(`/jobs/${jobId}/reviews`, body),

  // trust
  report: (body: {
    subject_id: string;
    job_id?: string;
    category: string;
    body: string;
  }) => post<{ id: string; status: string }>("/complaints", body),
  openDispute: (jobId: string, reason: string) =>
    post<{ id: string; status: string }>(`/jobs/${jobId}/disputes`, { reason }),

  // notifications
  /** Newest first; pass the last id you have as `before` for the next page. */
  notifications: (before?: string, limit = 30) =>
    request<Notification[]>(
      `/me/notifications?${new URLSearchParams({ limit: String(limit), ...(before ? { before } : {}) })}`,
    ),
  unreadNotifications: () => request<{ unread: number }>("/me/notifications/unread"),
  markNotificationRead: (id: string) => post<void>(`/me/notifications/${id}/read`, {}),
  markAllNotificationsRead: () => post<void>("/me/notifications/read-all", {}),

  // agent + admin
  verificationQueue: () => request<VerificationRequest[]>("/agent/verifications"),
  myVerifications: () => request<VerificationRequest[]>("/workers/me/verification"),
  submitVerification: (level: string, document_refs: string[]) =>
    post<VerificationRequest>("/workers/me/verification", { level, document_refs }),
  decideVerification: (id: string, status: string, notes?: string) =>
    post<VerificationRequest>(`/agent/verifications/${id}`, { status, notes }),
  flaggedReviews: () => request<Review[]>("/agent/reviews/flagged"),
  moderateReview: (id: string, decision: "publish" | "hide") =>
    post<Review>(`/agent/reviews/${id}/${decision}`),
  disputes: () => request<Record<string, unknown>[]>("/agent/disputes"),
  fraudAlerts: () => request<Record<string, unknown>[]>("/agent/fraud-alerts"),
  analytics: () => request<Record<string, never> & AnalyticsShape>("/admin/analytics"),
  features: () => request<{ features: Record<string, boolean> }>("/platform/features"),
  setFeatures: (features: Record<string, boolean>) =>
    request<{ features: Record<string, boolean> }>("/admin/features", {
      method: "PUT",
      body: JSON.stringify({ features }),
    }),

  // --- admin actions
  setRoles: (userId: string, roles: string[]) =>
    patch<User>(`/admin/users/${userId}/roles`, { roles }),
  adminServices: () => request<Service[]>("/admin/services"),
  updateService: (
    serviceId: string,
    changes: { active?: boolean; base_price?: number },
  ) => {
    // This endpoint takes its changes as query parameters, not a body.
    const q = new URLSearchParams();
    if (changes.active !== undefined) q.set("active", String(changes.active));
    if (changes.base_price !== undefined) q.set("base_price", String(changes.base_price));
    return patch<Service>(`/admin/services/${serviceId}?${q}`);
  },
  auditLogs: (limit = 60) =>
    request<AuditEntry[]>(`/admin/audit-logs?limit=${limit}`),
  suspendUser: (userId: string, reason: string) =>
    post<{ id: string; status: string }>(`/agent/users/${userId}/suspend`, { reason }),
  reinstateUser: (userId: string) =>
    post<{ id: string; status: string }>(`/agent/users/${userId}/reinstate`),

  adminUsers: (q?: string) =>
    request<User[]>(`/admin/users${q ? `?q=${encodeURIComponent(q)}` : ""}`),
};

export interface AnalyticsShape {
  users: number;
  workers: number;
  jobs: {
    total: number;
    recent: number;
    paid: number;
    cancelled: number;
    by_status: Record<string, number>;
  };
  gmv: number;
  platform_revenue: number;
  currency: string;
}

/** Fetches an authenticated file (a CSV export) and hands it to the browser to save. */
export async function download(path: string, filename: string): Promise<void> {
  const access = tokens.access;
  const res = await fetch(`${BASE}${path}`, {
    headers: access ? { authorization: `Bearer ${access}` } : {},
  });
  if (!res.ok) throw new ApiError(res.status, res.statusText);
  const url = URL.createObjectURL(await res.blob());
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/** A 422's field errors in words someone can act on, not "Unprocessable Content". */
const FIELD_HELP: Record<string, [string, string]> = {
  description: ["Describe the job.", "Eleza kazi."],
  task: ["Give the job a short title.", "Ipe kazi jina fupi."],
  estimated_duration: ["Say roughly how long it takes.", "Sema itachukua muda gani."],
  budget_min: ["Enter the lowest price.", "Weka bei ya chini."],
  budget_max: ["The highest price must be the same as or more than the lowest.", "Bei ya juu lazima iwe sawa au zaidi ya bei ya chini."],
  service_slug: ["Choose the kind of work.", "Chagua aina ya kazi."],
  scheduled_for: ["Choose when it should happen.", "Chagua lini ifanyike."],
  amount: ["Enter your price.", "Weka bei yako."],
  message: ["Write a short message.", "Andika ujumbe mfupi."],
  body: ["Write a message.", "Andika ujumbe."],
};

function fieldErrors(errors: { loc?: unknown[]; msg?: string }[]): string {
  const sw = currentLang() === "sw";
  const pick = (p: [string, string]) => (sw ? p[1] : p[0]);
  const lines = new Set<string>();
  for (const e of errors) {
    const field = String(e.loc?.[e.loc.length - 1] ?? "");
    const msg = String(e.msg ?? "");
    if (msg.includes("address_id") || msg.includes("lat and lng"))
      lines.add(pick(["We could not tell where the job is. Turn on location or pick a saved address.", "Hatukuweza kujua kazi iko wapi. Washa location au chagua anwani uliyohifadhi."]));
    else lines.add(FIELD_HELP[field] ? pick(FIELD_HELP[field]) : msg.replace(/^Value error, /, ""));
  }
  return lines.size ? [...lines].join(" ") : pick(["Some details are missing.", "Baadhi ya taarifa hazipo."]);
}

/** The language the site is showing, so the API answers errors in it. */
function currentLang(): string {
  if (typeof window === "undefined") return "en";
  try {
    return window.localStorage.getItem("kazi.lang") === "sw" ? "sw" : "en";
  } catch {
    return "en";
  }
}

export type Earnings = {
  earned_week: number;
  earned_month: number;
  earned_all: number;
  owed: number;
  paid_out: number;
  completed_jobs: number;
  payout_to: string | null;
  jobs: { job_id: string; task: string; date: string | null; price: number; fee: number; take_home: number; state: "owed" | "paid_out" | "refunded" | string }[];
};
