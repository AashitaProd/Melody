"use client";

import { useState } from "react";
import { Check, Loader2, LogIn, LogOut, Moon, RotateCcw, Sun, UserPlus } from "lucide-react";
import type { BillingInfo } from "@/lib/api";
import { creditsResetLabel, signOut, useAccount } from "@/lib/data";
import { localPrefs } from "@/lib/store";
import { recordings } from "@/lib/recordings";
import { ErrorState } from "@/components/ApiState";
import { useTheme } from "@/components/ThemeToggle";
import { Button, Card, LinkButton, Notice, PageHeader, PageSkeleton, cx } from "@/components/ui";

const PRO_PERKS = ["Unlimited songs", "Studio-quality AI voices & stems", "Full coach plan + weekly reports", "Download songs and takes"];

export function SettingsScreen() {
  const account = useAccount();
  const [signingOut, setSigningOut] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);

  if (!account.data) {
    if (account.error) return <ErrorState error={account.error} onRetry={account.reload} title="Couldn't load your account" />;
    return <PageSkeleton />;
  }

  const { user } = account.data;
  // While billing is off (the default) SongMate is free: no plan, credits or upgrade UI.
  const billing = account.billingEnabled ? account.billing : null;

  return (
    <div className="animate-fade-up">
      <PageHeader eyebrow="Settings" title={billing ? "Plan & account" : "Account"} />

      {msg && <Notice className="mb-6">{msg}</Notice>}

      <div className={cx("grid items-start gap-6", billing ? "lg:grid-cols-[minmax(0,1fr)_22rem]" : "max-w-3xl")}>
        <Card className="divide-y divide-line">
          <section className="p-5 sm:p-6">
            <h2 className="text-sm font-semibold">Account</h2>
            {user.isGuest ? (
              <>
                <p className="mt-1 max-w-prose text-sm text-muted">
                  You&apos;re singing as a guest on a shared demo account. Create an account to keep your own songs, takes and voice profile.
                </p>
                <div className="mt-4 flex flex-wrap gap-2">
                  <LinkButton href="/signin?mode=signup&next=/app/settings" size="sm">
                    <UserPlus className="size-4" /> Create account
                  </LinkButton>
                  <LinkButton href="/signin?next=/app/settings" variant="secondary" size="sm">
                    <LogIn className="size-4" /> Sign in
                  </LinkButton>
                </div>
              </>
            ) : (
              <div className="mt-3 flex items-center justify-between gap-3">
                <div className="min-w-0">
                  {/* TODO(api): no endpoint to change the display name yet, so it's read-only. */}
                  <p className="truncate font-medium">{user.displayName || user.email}</p>
                  <p className="truncate text-sm text-muted">{user.email}</p>
                </div>
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={signingOut}
                  onClick={async () => {
                    setSigningOut(true);
                    await signOut();
                    setSigningOut(false);
                    setMsg("Signed out. You're back on the guest account.");
                  }}
                >
                  {signingOut ? <Loader2 className="size-4 animate-spin" /> : <LogOut className="size-4" />} Sign out
                </Button>
              </div>
            )}
          </section>

          {billing ? (
            <CreditsSection billing={billing} />
          ) : (
            <p className="px-5 py-4 text-sm text-muted sm:px-6">SongMate is free right now. Create as many songs as you like.</p>
          )}

          <section className="flex flex-col gap-4 p-5 sm:flex-row sm:items-center sm:justify-between sm:p-6">
            <div>
              <h2 id="appearance-label" className="text-sm font-semibold">
                Appearance
              </h2>
              <p className="mt-1 text-sm text-muted">Saved in this browser.</p>
            </div>
            <ThemeChoice />
          </section>

          <section className="p-5 sm:p-6">
            <h2 className="text-sm font-semibold">This browser</h2>
            <p className="mt-1 max-w-prose text-sm text-muted">
              The last key you sang each song in is remembered in this browser. Your songs, take recordings, scores and voice profile are saved to your account.
            </p>
            <Button
              variant="danger"
              size="sm"
              className="mt-4"
              onClick={() => {
                recordings.clear();
                localPrefs.reset();
                setMsg("Local recordings and preferences cleared.");
              }}
            >
              <RotateCcw className="size-4" /> Clear local data
            </Button>
          </section>
        </Card>

        {billing && <ProCard pro={billing.plan === "pro"} />}
      </div>
    </div>
  );
}

/** Plan and credit balance. Only shown while billing is on. */
function CreditsSection({ billing }: { billing: BillingInfo }) {
  const resetAt = creditsResetLabel(billing.creditsResetAt);
  const pro = billing.plan === "pro";
  return (
    <section className="flex items-baseline justify-between gap-4 p-5 sm:p-6">
      <div>
        <h2 className="text-sm font-semibold">{pro ? "SongMate Pro" : "Free plan"}</h2>
        <p className="mt-1 text-sm text-muted">
          {pro || billing.unlimited
            ? "Unlimited songs."
            : `${billing.dailyFreeCredits} free songs a day${resetAt ? `, next top-up ${resetAt}` : ""}.`}
        </p>
      </div>
      <p className="shrink-0 text-right">
        {pro || billing.unlimited ? (
          <span className="text-sm font-medium">Unlimited</span>
        ) : (
          <>
            <span className="font-mono text-2xl font-medium tabular-nums">{billing.songCredits}</span>
            <span className="ml-1.5 text-sm text-muted">left</span>
          </>
        )}
      </p>
    </section>
  );
}

/** What Pro adds. Payments aren't integrated yet, so there is no price and the button is disabled. */
function ProCard({ pro }: { pro: boolean }) {
  return (
    <Card className="p-5 sm:p-6">
      <p className="text-xs text-muted">SongMate Pro</p>
      <h2 className="mt-1 font-display text-2xl font-semibold tracking-tight">Sing without limits</h2>
      <ul className="mt-5 space-y-2.5 border-t border-line pt-5">
        {PRO_PERKS.map((p) => (
          <li key={p} className="flex items-start gap-2.5 text-sm">
            <Check className="mt-0.5 size-4 shrink-0 text-success" strokeWidth={2} />
            {p}
          </li>
        ))}
      </ul>
      {pro ? (
        <p className="mt-6 text-sm font-medium text-success">You&apos;re on Pro.</p>
      ) : (
        // No checkout yet (payments aren't integrated): the plan only changes on the server.
        <Button className="mt-6 w-full" disabled>
          Upgrade to Pro (coming soon)
        </Button>
      )}
    </Card>
  );
}

const THEMES = [
  { value: "light", label: "Light", icon: Sun },
  { value: "dark", label: "Dark", icon: Moon },
] as const;

/** Light/Dark segmented control; shares state with the nav toggle. */
function ThemeChoice() {
  const [theme, setTheme] = useTheme();
  return (
    <div role="radiogroup" aria-labelledby="appearance-label" className="inline-flex shrink-0 self-start rounded-lg border border-line p-0.5 sm:self-auto">
      {THEMES.map(({ value, label, icon: Icon }) => {
        const on = theme === value;
        return (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={on}
            onClick={() => setTheme(value)}
            className={cx(
              "inline-flex h-8 items-center gap-1.5 rounded-md px-3 text-sm font-medium transition-colors duration-150",
              on ? "bg-fg/[0.07] text-fg" : "text-muted hover:text-fg",
            )}
          >
            <Icon className="size-4" strokeWidth={1.75} />
            {label}
          </button>
        );
      })}
    </div>
  );
}
