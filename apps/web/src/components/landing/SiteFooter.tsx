"use client";

import { useSyncExternalStore } from "react";
import { COMPANY_LEGAL_NAME } from "@/lib/company";

const noSubscribe = () => () => {};

/**
 * The site footer holds only © and the company's name, by the owner's choice: links live in the header.
 * The year is read in the browser (the page is prerendered, so a server-side year would freeze at build time).
 */
export function SiteFooter() {
  const year = useSyncExternalStore(noSubscribe, () => new Date().getFullYear(), () => null);
  return (
    <footer className="mt-auto border-t border-line px-4 py-6 text-center text-[13px] text-muted">
      © {year}
      {COMPANY_LEGAL_NAME && ` ${COMPANY_LEGAL_NAME}`}
    </footer>
  );
}
