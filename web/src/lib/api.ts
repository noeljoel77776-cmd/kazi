"use client";

import type {
  Address,
  AssistResult,
  AuditEntry,
  Bid,
  Job,
  Notification,
  Offer,
  Payment,
  PaymentMethod,
  PaymentQuote,
  Place,
  Review,
  Service,
  Tokens,
  User,
  Worker,
} from "./types";

const BASE =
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
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ refresh_token: refresh }),
  });
  if (!res.ok) {
    tokens.clear();
    return false;
  }
  tokens.save((await res.json()) as Tokens);
  return true;
}

async function request<T>(
  path: string,
  init: RequestInit = {},
  retry = true,
): Promise<T> {
  const access = tokens.access;
  const res = await fetch(`${BASE}${path}`, {
    ...init,
    headers: {
      "content-type": "application/json",
      ...(access ? { authorization: `Bearer ${access}` } : {}),
      ...init.headers,
    },
  });

  // One transparent refresh attempt, then give up and let the caller sign in.
  if (res.status === 401 && retry && (await refreshAccess())) {
    return request<T>(path, init, false);
  }

  if (!res.ok) {
    let detail = res.statusText;
    try {
      const body = await res.json();
      detail = typeof body.detail === "string" ? body.detail : detail;
    } catch {
      /* non-JSON error body */
    }
    throw new ApiError(res.status, detail);
  }

  if (res.status === 204) return undefined as T;
  return (await res.json()) as T;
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
  updateMe: (patch: Partial<Pick<User, "full_name" | "email" | "locale">>) =>
    request<User>("/me", { method: "PATCH", body: JSON.stringify(patch) }),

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
  openJobs: () => request<Job[]>("/jobs/open"),
  job: (id: string) => request<Job>(`/jobs/${id}`),
  matches: (id: string) => request<Worker[]>(`/jobs/${id}/matches`),
  setStatus: (id: string, status: string, note?: string) =>
    post<Job>(`/jobs/${id}/status`, { status, note }),
  cancelJob: (id: string, reason: string) => post<Job>(`/jobs/${id}/cancel`, { reason }),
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
  notifications: () => request<Notification[]>("/me/notifications"),

  // agent + admin
  verificationQueue: () => request<Record<string, unknown>[]>("/agent/verifications"),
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
