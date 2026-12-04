import { Suspense } from "react";
import type { Metadata } from "next";
import { ToolRunScreen } from "@/components/screens/ToolRunScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Result" };

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return <Suspense fallback={<PageSkeleton />}>{params.then(({ id }) => <ToolRunScreen id={id} />)}</Suspense>;
}
