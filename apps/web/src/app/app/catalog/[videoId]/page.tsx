import { Suspense } from "react";
import type { Metadata } from "next";
import { CatalogSongScreen } from "@/components/screens/CatalogSongScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Sing this song" };

export default function Page({ params }: { params: Promise<{ videoId: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ videoId }) => <CatalogSongScreen videoId={videoId} />)}</Suspense>;
}
