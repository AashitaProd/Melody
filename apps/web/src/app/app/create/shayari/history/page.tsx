import { Suspense } from "react";
import type { Metadata } from "next";
import { HistoryScreen } from "@/components/screens/HistoryScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Shayari history" };

type Params = { view?: string | string[] };

/** `?view=archived` opens the Archived tab. */
export default function Page({ searchParams }: { searchParams: Promise<Params> }) {
  return (
    <Suspense fallback={<PageSkeleton />}>
      {searchParams.then((sp) => <HistoryScreen kind="shayari" view={sp.view === "archived" ? "archived" : "recent"} />)}
    </Suspense>
  );
}
