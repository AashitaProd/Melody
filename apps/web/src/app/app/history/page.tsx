import { Suspense } from "react";
import type { Metadata } from "next";
import { HistoryScreen } from "@/components/screens/HistoryScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "History" };

type Params = { view?: string | string[]; kind?: string | string[] };

/** `?view=archived` opens the Archived tab; `?kind=lyrics|shayari` the one kind. */
export default function Page({ searchParams }: { searchParams: Promise<Params> }) {
  return (
    <Suspense fallback={<PageSkeleton />}>
      {searchParams.then((sp) => (
        <HistoryScreen view={sp.view === "archived" ? "archived" : "recent"} kind={sp.kind === "lyrics" || sp.kind === "shayari" ? sp.kind : "all"} />
      ))}
    </Suspense>
  );
}
