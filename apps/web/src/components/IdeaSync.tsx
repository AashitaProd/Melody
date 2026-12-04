"use client";

import { useEffect } from "react";
import { syncNow } from "@/lib/ideas";

/** Sends ideas written offline as soon as the app is opened, on whichever page. */
export function IdeaSync() {
  useEffect(() => {
    void syncNow();
  }, []);
  return null;
}
