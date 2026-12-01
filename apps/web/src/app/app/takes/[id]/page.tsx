import { Suspense } from "react";
import type { Metadata } from "next";
import { TakeReviewScreen } from "@/components/screens/TakeReviewScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Take review" };

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ id }) => <TakeReviewScreen id={id} />)}</Suspense>;
}
