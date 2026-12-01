import { Suspense } from "react";
import type { Metadata } from "next";
import { LyricsEditorScreen } from "@/components/screens/LyricsEditorScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Edit lyrics" };

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ id }) => <LyricsEditorScreen id={id} />)}</Suspense>;
}
