"use client";

import { useEffect } from "react";
import { useToken } from "@/lib/data";
import { syncPush } from "@/lib/push";

/** Keeps this browser's notifications with whoever is signed in: sent again on opening the app and after every sign-in or sign-out. */
export function PushSync() {
  const token = useToken();
  useEffect(() => {
    void syncPush();
  }, [token]);
  return null;
}
