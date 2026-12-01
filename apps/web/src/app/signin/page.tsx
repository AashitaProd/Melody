import { Suspense } from "react";
import type { Metadata } from "next";
import { AuthScreen } from "@/components/screens/AuthScreen";
import { PageSkeleton } from "@/components/ui";

export const metadata: Metadata = { title: "Sign in" };

type SP = { mode?: string | string[]; next?: string | string[] };

export default function Page({ searchParams }: { searchParams: Promise<SP> }) {
  return (
    <Suspense fallback={<PageSkeleton />}>
      {searchParams.then((sp) => (
        <AuthScreen initialMode={sp.mode === "signup" ? "signup" : "login"} next={typeof sp.next === "string" ? sp.next : undefined} />
      ))}
    </Suspense>
  );
}
