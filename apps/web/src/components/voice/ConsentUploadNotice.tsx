"use client";

import Link from "next/link";
import { Loader2 } from "lucide-react";
import { Notice } from "@/components/ui";
import { consentUpload, useConsentUpload } from "./consentUpload";

const action = "-my-2 inline-flex min-h-11 items-center font-semibold text-accent hover:underline";

/** What happened to the voice test's recording, with a way to fix it. Shows nothing when all is well. */
export function ConsentUploadNotice({ hasOlder, className }: { hasOlder: boolean; className?: string }) {
  const status = useConsentUpload();
  if (status === "idle") return null;
  if (status === "uploading")
    return (
      <p role="status" className={`flex items-center gap-2 text-[13px] text-muted ${className ?? ""}`}>
        <Loader2 className="size-3.5 animate-spin" aria-hidden /> Saving your voice recording…
      </p>
    );
  return (
    <Notice tone="warn" className={className}>
      {status === "noProfile" ? (
        <p>Your voice recording wasn&apos;t saved, because your voice profile is no longer on your account. Take the voice test again.</p>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
          <p>
            Your profile is saved, but we couldn&apos;t save your voice recording.
            {hasOlder && " Your earlier recording is still there."}
          </p>
          {status === "failed" ? (
            <button type="button" onClick={() => void consentUpload.retry()} className={action}>
              Retry
            </button>
          ) : (
            <Link href="/app/voice-test" className={action}>
              Record again
            </Link>
          )}
        </div>
      )}
    </Notice>
  );
}
