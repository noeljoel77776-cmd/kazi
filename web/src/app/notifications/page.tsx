"use client";

import { NotificationList } from "@/components/Notifications";
import { Card, PageHeader } from "@/components/ui";
import { useT } from "@/lib/session";

export default function NotificationsPage() {
  const t = useT();
  return (
    <div className="flex flex-col gap-5">
      <PageHeader
        title={t(["Notifications", "Taarifa"] as const)}
        subtitle={t([
          "Job requests, offers, payments and messages — newest first.",
          "Maombi ya kazi, bei, malipo na ujumbe — mpya kwanza.",
        ] as const)}
      />
      <Card className="overflow-hidden py-3">
        <NotificationList />
      </Card>
    </div>
  );
}
