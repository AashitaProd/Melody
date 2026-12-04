"use client";

import { useState, type FormEvent } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowLeft, Check, Loader2 } from "lucide-react";
import { api } from "@/lib/api";
import { signIn, useMe, useToken } from "@/lib/data";
import { InlineError } from "@/components/ApiState";
import { Logo } from "@/components/brand";
import { ThemeToggle } from "@/components/ThemeToggle";
import { Button } from "@/components/ui";

type Mode = "login" | "signup";

/** Only same-site paths, so `?next=` can't send people to another origin. */
function safeNext(next?: string) {
  return next && next.startsWith("/") && !next.startsWith("//") ? next : "/app";
}

const inputClass =
  "mt-2 h-13 w-full rounded-[14px] border-[1.5px] border-transparent bg-card px-4 text-base text-fg transition-colors placeholder:text-faint hover:bg-card-hover focus:border-accent focus:bg-card focus:outline-none";

const KEPT = ["Songs you find and make", "Every take and its score", "Your vocal range", "Your practice plan"];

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
      signIn(auth);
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
    <div className="grid min-h-dvh lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)]">
      {/* Left: what an account keeps (wide screens only) */}
      <aside className="hidden flex-col justify-between bg-card px-10 py-8 lg:flex xl:px-14">
        <Logo byline />
        <div className="max-w-sm">
          <h2 className="text-4xl leading-[1.08] font-bold tracking-[-0.03em] text-balance">Your songs and takes on any device.</h2>
          <ul className="mt-8 space-y-3.5">
            {KEPT.map((k) => (
              <li key={k} className="flex items-center gap-3">
                <Check className="size-5 shrink-0 text-accent" aria-hidden /> {k}
              </li>
            ))}
          </ul>
        </div>
        <p className="max-w-sm text-sm text-muted">
          Your voice recording is used for coaching, and for songs in your own voice only when you choose that. Delete it anytime from your profile.
        </p>
      </aside>

      {/* Right: the form */}
      <div className="flex flex-col">
        <header className="flex items-center justify-between gap-4 px-4 py-5 sm:px-8">
          <span className="lg:invisible">
            <Logo byline />
          </span>
          <div className="flex items-center gap-2 sm:gap-4">
            <Link href="/app" className="inline-flex min-h-11 items-center gap-1.5 rounded-lg text-sm text-muted transition-colors hover:text-fg">
              <ArrowLeft className="size-4" /> Continue as guest
            </Link>
            <ThemeToggle />
          </div>
        </header>

        <main className="flex flex-1 items-start justify-center px-4 pt-6 pb-16 sm:px-8 lg:items-center lg:pt-0">
          <div className="w-full max-w-sm">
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
      </div>
    </div>
  );
}
