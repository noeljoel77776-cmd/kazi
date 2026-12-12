"use client";

import { StaffConsole } from "@/components/admin/Console";

/** The agent console: registrations and trust & safety, without the money or settings. */
export default function AgentPage() {
  return <StaffConsole role="agent" />;
}
