import { Suspense } from "react";
import type { Metadata } from "next";
import { SongDetailScreen } from "@/components/screens/SongDetailScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Song" };

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ id }) => <SongDetailScreen id={id} />)}</Suspense>;
}
