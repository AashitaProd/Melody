"use client";

import { Check, CloudOff, History, Loader2, Plus, TriangleAlert } from "lucide-react";
import { useSaveStatus } from "@/lib/ideas";
import { useAccountToken } from "@/lib/data";
import { Button, LinkButton, cx } from "@/components/ui";

/** Where the idea being written is kept. */
export function SaveNote({ id, className }: { id: string; className?: string }) {
  const status = useSaveStatus(id);
  const signedIn = useAccountToken() !== null;
  const note = {
    account: { icon: Check, text: "Saved" },
    saving: { icon: Loader2, text: "Saving…" },
    device: signedIn ? { icon: CloudOff, text: "Saved on this device for now" } : { icon: Check, text: "Saved on this device" },
    unsaved: { icon: TriangleAlert, text: "Can't save: this browser's storage is full or blocked. Keep this page open." },
  };
  const n = status && note[status];
  return (
    <p role="status" className={cx("flex min-h-5 items-center gap-1.5 text-[13px]", status === "unsaved" ? "text-warning" : "text-muted", className)}>
      {n && (
        <>
          <n.icon className={cx("size-3.5 shrink-0", status === "saving" && "animate-spin")} aria-hidden /> {n.text}
        </>
      )}
    </p>
  );
}

/** Above the idea: is it saved, the history, and starting over. */
export function IdeaBar({ id, canStartNew, onNew }: { id: string; canStartNew: boolean; onNew: () => void }) {
  const started = useSaveStatus(id) !== null;
  return (
    <div className="mb-3 flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
      <SaveNote id={id} />
      <div className="-mr-3 ml-auto flex">
        {started && (
          <Button variant="ghost" className="px-3!" disabled={!canStartNew} onClick={onNew}>
            <Plus className="size-4" aria-hidden /> New idea
          </Button>
        )}
        <LinkButton href="/app/create/history" variant="ghost" className="px-3!">
          <History className="size-4" aria-hidden /> History
        </LinkButton>
      </div>
    </div>
  );
}
