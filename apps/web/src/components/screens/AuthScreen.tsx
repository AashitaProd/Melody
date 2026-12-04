"use client";

import { useState, type FormEvent } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Loader2 } from "lucide-react";
import { api } from "@/lib/api";
import { signIn, useMe, useToken } from "@/lib/data";
import { safeNext } from "@/lib/safeNext";
import { InlineError } from "@/components/ApiState";
import { Button } from "@/components/ui";
import { SiteHeader } from "@/components/landing/SiteHeader";
import { SiteFooter } from "@/components/landing/SiteFooter";
import { MusicScene } from "@/components/site/MusicScene";
import { SITE_NAV } from "@/lib/siteNav";

type Mode = "login" | "signup";


const inputClass =
  "mt-2 h-13 w-full rounded-[14px] border-[1.5px] border-transparent bg-card px-4 text-base text-fg transition-colors placeholder:text-faint hover:bg-card-hover focus:border-accent focus:bg-card focus:outline-none";

export function AuthScreen({ initialMode, next }: { initialMode: Mode; next?: string }) {
  const router = useRouter();
  const token = useToken();
  const me = useMe();
  const [mode, setMode] = useState<Mode>(initialMode);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  const [localError, setLocalError] = useState<string | null>(null);
  const dest = safeNext(next);
  const signedInUser = token && me.data && !me.data.user.isGuest ? me.data.user : null;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    setLocalError(null);
    const em = email.trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(em)) return setLocalError("Enter a valid email address.");
    if (password.length < 8) return setLocalError("Your password needs at least 8 characters.");
    if (mode === "signup" && displayName.trim().length > 60) return setLocalError("Keep your name under 60 characters.");
    setBusy(true);
    try {
      const auth =
        mode === "signup"
          ? await api.signup({ email: em, password, ...(displayName.trim() ? { displayName: displayName.trim() } : {}) })
          : await api.login({ email: em, password });
      signIn(auth, mode === "signup");
      router.push(dest);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  };

  const switchMode = (m: Mode) => {
    setMode(m);
    setError(null);
    setLocalError(null);
  };

  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip">
      <SiteHeader nav={SITE_NAV} />

      <main className="mx-auto grid w-full max-w-6xl flex-1 content-start gap-4 px-4 pb-16 sm:px-6 lg:grid-cols-[minmax(0,1fr)_minmax(0,24rem)] lg:content-center lg:items-center lg:gap-16 lg:py-10">
        {/* Music, almost no words: a wave band on a phone, a tall card on wide screens */}
        <div className="-mx-4 sm:-mx-6 lg:hidden">
          <MusicScene height={176} disc="sm" />
        </div>
        <div className="hidden overflow-hidden rounded-[28px] bg-card lg:block">
          <MusicScene height={540} notes />
        </div>

        {/* The form */}
        <div className="mx-auto w-full max-w-sm lg:mx-0">
          <h1 className="text-[2.125rem] leading-[1.12] font-bold tracking-[-0.03em]">{mode === "signup" ? "Create your account" : "Welcome back"}</h1>
          <p className="mt-2 text-muted">
            {mode === "signup" ? "Keep your songs, takes and voice profile on any device." : "Sign in to pick up where you left off."}
          </p>

          {signedInUser && (
            <p className="mt-5 rounded-[14px] bg-card px-4 py-3 text-sm text-muted">
              You&apos;re already signed in as <span className="font-semibold text-fg">{signedInUser.email}</span>.{" "}
              <Link href={dest} className="text-accent hover:underline">
                Go to the app
              </Link>
            </p>
          )}

          <div className="mt-7 grid grid-cols-2 gap-1 rounded-[14px] bg-card p-1" role="tablist" aria-label="Sign in or create account">
            {(["login", "signup"] as const).map((m) => (
              <button
                key={m}
                type="button"
                role="tab"
                aria-selected={mode === m}
                onClick={() => switchMode(m)}
                className={`h-11 rounded-[11px] text-sm transition-colors ${mode === m ? "bg-bg font-semibold text-fg shadow-card dark:bg-card-hover" : "text-muted hover:text-fg"}`}
              >
                {m === "login" ? "Sign in" : "Create account"}
              </button>
            ))}
          </div>

          <form onSubmit={submit} className="mt-6 space-y-5" noValidate>
            {mode === "signup" && (
              <div>
                <label htmlFor="displayName" className="text-sm font-medium">
                  Your name <span className="font-normal text-muted">(optional)</span>
                </label>
                <input id="displayName" value={displayName} onChange={(e) => setDisplayName(e.target.value)} maxLength={60} autoComplete="name" className={inputClass} />
              </div>
            )}
            <div>
              <label htmlFor="email" className="text-sm font-medium">
                Email
              </label>
              <input id="email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" required className={inputClass} />
            </div>
            <div>
              <label htmlFor="password" className="text-sm font-medium">
                Password
              </label>
              <input
                id="password"
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                autoComplete={mode === "signup" ? "new-password" : "current-password"}
                minLength={8}
                required
                className={inputClass}
              />
              {mode === "signup" && <p className="mt-1.5 text-sm text-muted">At least 8 characters.</p>}
            </div>

            {localError && <p className="text-sm text-danger" role="alert">{localError}</p>}
            {error != null && <InlineError error={error} />}

            <Button type="submit" size="lg" className="w-full" disabled={busy}>
              {busy && <Loader2 className="size-5 animate-spin" aria-hidden />}
              {mode === "signup" ? "Create account" : "Sign in"}
            </Button>
          </form>

          <p className="mt-5 text-sm text-muted">
            No account needed to try it.{" "}
            <Link href="/app" className="inline-flex min-h-11 items-center font-medium text-accent hover:underline">
              Continue as guest
            </Link>
          </p>
        </div>
      </main>

      <SiteFooter />
    </div>
  );
}
