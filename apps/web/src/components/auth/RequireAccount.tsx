"use client";

import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { accountToken } from "@/lib/api";
import { useAccountToken } from "@/lib/data";
import { PageSkeleton } from "@/components/ui";

/**
 * The app is for signed-in people: without an account (no session, or only this browser's guest)
 * it goes to the sign-in page, which brings them back here afterwards. Signing out lands there too.
 */
export function RequireAccount({ children }: { children: React.ReactNode }) {
  const token = useAccountToken();
  const router = useRouter();

  useEffect(() => {
    // The live value: while hydrating, `token` is still the server's (always null).
    if (accountToken()) return;
    const here = `${window.location.pathname}${window.location.search}`;
    router.replace(`/signin?next=${encodeURIComponent(here)}`);
  }, [token, router]);

  if (!token)
    return (
      <div className="mx-auto w-full max-w-6xl px-4 pt-10 sm:px-6 lg:px-10">
        <PageSkeleton />
      </div>
    );
  return children;
}
