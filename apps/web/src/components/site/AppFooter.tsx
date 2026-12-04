"use client";

import { Suspense } from "react";
import { usePathname } from "next/navigation";
import { SiteFooter } from "@/components/landing/SiteFooter";

/** The site footer under app pages. Not in the sing studio, which needs the whole screen and has fixed controls. */
function AppFooterInner() {
  const path = usePathname();
  if (path?.endsWith("/sing")) return null;
  return (
    <div className="mt-16 -mb-6 lg:-mb-10">
      <SiteFooter />
    </div>
  );
}

/** The path is only known at request time on song pages, so it has its own Suspense boundary. */
export function AppFooter() {
  return (
    <Suspense fallback={null}>
      <AppFooterInner />
    </Suspense>
  );
}
