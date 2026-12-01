"use client";

import { useState } from "react";
import Link from "next/link";
import { BarChart3, Loader2, LogIn, LogOut, Mic, RefreshCw, Settings, ShieldCheck, Trash2, UserPlus } from "lucide-react";
import { midiToName, VOICE_TYPE_RANGES } from "@songmate/shared";
import { api, type ApiUser, type MeResponse } from "@/lib/api";
import { keys, signOut, useAccount, useProgress, useTakes } from "@/lib/data";
import { invalidate, setQueryData } from "@/lib/query";
import { recordings } from "@/lib/recordings";
import { ErrorState, InlineError } from "@/components/ApiState";
import { formatDate, scoreColor, voiceTypeLabel } from "@/lib/songs";
import { BarChart, LineChart } from "@/components/charts";
import { PianoRange } from "@/components/PianoRange";
import { Button, Card, EmptyState, LinkButton, Notice, PageHeader, PageSkeleton, Skeleton } from "@/components/ui";
import { c } from "@/lib/theme";

export function ProfileScreen() {
  const account = useAccount();
  const takesQ = useTakes();
  const progressQ = useProgress();
  const [deleted, setDeleted] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [removing, setRemoving] = useState(false);
  const [removeError, setRemoveError] = useState<unknown>(null);

  if (!account.data) {
    if (account.error) return <ErrorState error={account.error} onRetry={account.reload} title="Couldn't load your profile" />;
    return <PageSkeleton />;
  }

  const { user, voiceProfile: profile } = account.data;
  const takeCount = takesQ.data?.length;

  const header = (
    <PageHeader
      title={user.isGuest ? "Guest singer" : account.name}
      sub={
        [
          // The plan only means something while billing is on.
          account.billingEnabled ? (account.plan === "pro" ? "SongMate Pro" : "Free plan") : null,
          takeCount != null ? `${takeCount} take${takeCount === 1 ? "" : "s"} sung` : null,
        ]
          .filter(Boolean)
          .join(" · ") || undefined
      }
      action={
        <LinkButton href="/app/settings" variant="secondary" size="sm">
          <Settings className="size-4" /> Settings
        </LinkButton>
      }
    />
  );

  if (!profile) {
    return (
      <div className="animate-fade-up">
        {header}
        {deleted && (
          <Notice className="mb-6">
            <ShieldCheck className="mr-1 inline size-4 text-success" /> Your voice profile was deleted.
          </Notice>
        )}
        <EmptyState
          icon={<Mic className="size-6" />}
          title="No voice profile yet"
          body="A two-minute voice test finds your range and voice type so songs land in the right key."
          action={<LinkButton href="/app/voice-test">Take the voice test</LinkButton>}
        />
        <AccountCard user={user} className="mt-6" />
      </div>
    );
  }

  // DELETE /api/profile/voice. Recordings only ever live in this tab (no upload endpoint yet).
  const remove = async () => {
    setRemoving(true);
    setRemoveError(null);
    try {
      await api.deleteVoiceProfile();
      recordings.clear();
      setQueryData<MeResponse>(keys.me, (prev) => (prev ? { ...prev, voiceProfile: null } : prev));
      invalidate(keys.me, keys.plan);
      setDeleted(true);
      setConfirming(false);
    } catch (err) {
      setRemoveError(err);
    } finally {
      setRemoving(false);
    }
  };

  const span = profile.highestMidi - profile.lowestMidi;
  const vt = VOICE_TYPE_RANGES[profile.voiceType];
  const progress = progressQ.data ?? [];
  const first = progress[0];
  const last = progress.at(-1);
  const totalMin = progress.reduce((a, p) => a + p.minutes, 0);
  const rangeGrowth = first && last ? last.rangeSemitones - first.rangeSemitones : null;

  return (
    <div className="animate-fade-up space-y-6">
      {header}

      {/* Voice hero */}
      <Card className="p-6 sm:p-8">
        <div className="flex flex-col gap-6 md:flex-row md:items-center md:justify-between">
          <div>
            <p className="text-xs text-muted">Your voice</p>
            <h2 className="mt-1 font-display text-5xl font-bold tracking-tight">{voiceTypeLabel(profile)}</h2>
            <p className="mt-2 text-muted">
              Range{" "}
              <span className="font-mono text-fg tabular-nums">
                {midiToName(profile.lowestMidi)}–{midiToName(profile.highestMidi)}
              </span>{" "}
              · <span className="font-mono tabular-nums">{span}</span> semitones (<span className="font-mono tabular-nums">{(span / 12).toFixed(1)}</span> octaves)
            </p>
            <p className="text-sm text-faint">
              Comfortable{" "}
              <span className="font-mono tabular-nums">
                {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
              </span>{" "}
              · typical {vt.label.toLowerCase()} range{" "}
              <span className="font-mono tabular-nums">
                {midiToName(vt.low)}–{midiToName(vt.high)}
              </span>
            </p>
          </div>
          <div className="flex gap-2">
            <LinkButton href="/app/voice-test" variant="secondary">
              <RefreshCw className="size-4" /> Retake voice test
            </LinkButton>
          </div>
        </div>
        <div className="mt-6 overflow-x-auto">
          <div className="min-w-[520px]">
            <PianoRange low={profile.lowestMidi} high={profile.highestMidi} comfortLow={profile.comfortLowMidi} comfortHigh={profile.comfortHighMidi} />
          </div>
        </div>
        <p className="mt-2 text-xs text-faint">Updated {formatDate(profile.updatedAt)}</p>
      </Card>

      {/* Stat tiles */}
      <div className="grid grid-cols-2 gap-px overflow-hidden rounded-xl border border-line bg-line lg:grid-cols-4">
        <Stat label="Pitch accuracy" value={`${profile.accuracy}`} unit="/100" color={scoreColor(profile.accuracy)} />
        <Stat label="Stability" value={`${profile.stability}`} unit="/100" color={scoreColor(profile.stability)} />
        <Stat label="Streak" value={`${user.streakDays}`} unit=" days" />
        <Stat label="Range growth" value={rangeGrowth == null ? "–" : `${rangeGrowth >= 0 ? "+" : ""}${rangeGrowth}`} unit=" st / 2 wks" />
      </div>

      {/* Charts (GET /api/progress?days=14 only returns days with takes) */}
      {progressQ.loading ? (
        <div className="grid gap-6 lg:grid-cols-2">
          <Skeleton className="h-64" />
          <Skeleton className="h-64" />
        </div>
      ) : progressQ.error ? (
        <ErrorState error={progressQ.error} onRetry={progressQ.reload} title="Couldn't load your progress" />
      ) : progress.length < 2 || !last ? (
        <EmptyState
          icon={<BarChart3 className="size-6" />}
          title={progress.length ? "One day of practice so far" : "No practice in the last 14 days"}
          body="Sing a few takes on different days and your accuracy, minutes and range trends show up here."
          action={<LinkButton href="/app/library">Pick a song to sing</LinkButton>}
        />
      ) : (
        <div className="grid gap-6 lg:grid-cols-2">
          <Card className="p-5 sm:p-6">
            <div className="mb-3 flex items-end justify-between">
              <div>
                <h3 className="font-semibold">Pitch accuracy</h3>
                <p className="text-xs text-muted">Last 14 days</p>
              </div>
              <p className="font-mono text-2xl font-semibold tabular-nums">
                {last.accuracy}
                <span className="text-sm font-medium text-muted">/100</span>
              </p>
            </div>
            <LineChart data={progress} value={(p) => p.accuracy} unit="" label="Pitch accuracy" color={c.accent2} />
          </Card>
          <Card className="p-5 sm:p-6">
            <div className="mb-3 flex items-end justify-between">
              <div>
                <h3 className="font-semibold">Practice minutes</h3>
                <p className="text-xs text-muted">Last 14 days</p>
              </div>
              <p className="font-mono text-2xl font-semibold tabular-nums">
                {totalMin}
                <span className="text-sm font-medium text-muted"> min</span>
              </p>
            </div>
            <BarChart data={progress} height={200} />
          </Card>
          <Card className="p-5 sm:p-6 lg:col-span-2">
            <div className="mb-3 flex items-end justify-between">
              <div>
                <h3 className="font-semibold">Vocal range</h3>
                <p className="text-xs text-muted">Semitones you can sing comfortably</p>
              </div>
              <p className="font-mono text-2xl font-semibold tabular-nums">
                {last.rangeSemitones}
                <span className="text-sm font-medium text-muted"> st</span>
              </p>
            </div>
            <LineChart data={progress} value={(p) => p.rangeSemitones} unit=" st" label="Vocal range" color={c.accent3} height={160} />
          </Card>
        </div>
      )}

      {/* Privacy */}
      <Card className="p-5 sm:p-6">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex gap-3">
            <ShieldCheck className="mt-0.5 size-5 shrink-0 text-success" />
            <div>
              <p className="font-semibold">Your voice data</p>
              <p className="text-sm text-muted">
                {profile.consentVerified ? "Consent verified. " : ""}Your voice profile is used only to pick keys and coach you. It&apos;s never used to clone your voice.{" "}
                <Link href="/app/settings" className="text-accent hover:underline">
                  Manage
                </Link>
              </p>
            </div>
          </div>
          {!confirming && (
            <Button variant="danger" size="sm" onClick={() => setConfirming(true)} className="shrink-0">
              <Trash2 className="size-4" /> Delete my voice data
            </Button>
          )}
        </div>
        {confirming && (
          <div className="mt-5 border-t border-line pt-4">
            <p className="text-sm">Delete your voice profile from your SongMate account and any recordings kept in this browser? Your songs and scores stay.</p>
            {removeError != null && <InlineError error={removeError} className="mt-3" />}
            <div className="mt-3 flex flex-wrap gap-2">
              <Button variant="danger" size="sm" onClick={() => void remove()} disabled={removing}>
                {removing ? <Loader2 className="size-4 animate-spin" /> : <Trash2 className="size-4" />} Yes, delete it
              </Button>
              <Button variant="ghost" size="sm" onClick={() => setConfirming(false)} disabled={removing}>
                Cancel
              </Button>
            </div>
          </div>
        )}
      </Card>

      <AccountCard user={user} />
    </div>
  );
}

/** Signed-in account with sign out, or sign in / create account for the shared guest user. */
function AccountCard({ user, className }: { user: ApiUser; className?: string }) {
  const [busy, setBusy] = useState(false);
  if (user.isGuest)
    return (
      <Card className={`p-5 sm:p-6 ${className ?? ""}`}>
        <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <p className="font-semibold">You&apos;re singing as a guest</p>
            <p className="text-sm text-muted">Guest mode is a shared demo account. Create an account to keep your own songs, takes and voice profile.</p>
          </div>
          <div className="flex shrink-0 gap-2">
            <LinkButton href="/signin?next=/app/profile" variant="secondary" size="sm">
              <LogIn className="size-4" /> Sign in
            </LinkButton>
            <LinkButton href="/signin?mode=signup&next=/app/profile" size="sm">
              <UserPlus className="size-4" /> Create account
            </LinkButton>
          </div>
        </div>
      </Card>
    );
  return (
    <Card className={`p-5 sm:p-6 ${className ?? ""}`}>
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <p className="font-semibold">Signed in</p>
          <p className="text-sm text-muted">{user.email}</p>
        </div>
        <Button
          variant="secondary"
          size="sm"
          disabled={busy}
          onClick={async () => {
            setBusy(true);
            await signOut();
            setBusy(false);
          }}
        >
          {busy ? <Loader2 className="size-4 animate-spin" /> : <LogOut className="size-4" />} Sign out
        </Button>
      </div>
    </Card>
  );
}

function Stat({ label, value, unit, color }: { label: string; value: string; unit: string; color?: string }) {
  return (
    <div className="bg-card p-4 sm:p-5">
      <p className="text-xs text-muted">{label}</p>
      <p className="mt-1 font-mono text-2xl font-semibold tabular-nums sm:text-3xl" style={color ? { color } : undefined}>
        {value}
        <span className="font-sans text-sm font-medium text-muted">{unit}</span>
      </p>
    </div>
  );
}
