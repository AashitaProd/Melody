import { Suspense } from "react";
import type { Metadata } from "next";
import { ShayariDetailScreen } from "@/components/screens/ShayariDetailScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Shayari" };

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ id }) => <ShayariDetailScreen id={id} />)}</Suspense>;
}
