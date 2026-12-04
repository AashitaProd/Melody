import { Suspense } from "react";
import type { Metadata } from "next";
import { RunNotesScreen } from "@/components/screens/NotesScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Notes" };

export default function Page({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ output?: string | string[] }> }) {
  return (
    <Suspense fallback={<PageSkeleton />}>
      {Promise.all([params, searchParams]).then(([{ id }, { output }]) => (
        <RunNotesScreen id={id} output={typeof output === "string" ? output : "midi"} />
      ))}
    </Suspense>
  );
}
