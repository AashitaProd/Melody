import { Suspense } from "react";
import type { Metadata } from "next";
import { GeneratingScreen } from "@/components/screens/GeneratingScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Creating music" };

export default function Page({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ job?: string | string[] }> }) {
  return (
    <Suspense fallback={<PageSkeleton />}>
      {Promise.all([params, searchParams]).then(([{ id }, sp]) => (
        <GeneratingScreen id={id} jobId={typeof sp.job === "string" ? sp.job : undefined} />
      ))}
    </Suspense>
  );
}
