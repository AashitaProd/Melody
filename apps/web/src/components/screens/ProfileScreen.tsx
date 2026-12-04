"use client";

import { useState } from "react";
import Link from "next/link";
import { Check, Dumbbell, Mic, Settings, Trash2 } from "lucide-react";
import { midiToName, type ProgressPoint, type VoiceProfile } from "@songmate/shared";
import { api, type ApiUser, type MeResponse } from "@/lib/api";
import { keys, useAccount, useHasVoiceRecording, useProgress } from "@/lib/data";
import { invalidate, setQueryData } from "@/lib/query";
import { voiceTypeLabel } from "@/lib/songs";
import { c } from "@/lib/theme";
import { ErrorState } from "@/components/ApiState";
import { LineChart } from "@/components/charts";
import { SITE_WITHOUT_OWN_VOICE } from "@/components/catalog/available";
import { Card, LinkButton, Notice, PageHeader, PageSkeleton, Skeleton } from "@/components/ui";
import { ConfirmRow } from "@/components/voice/ConfirmRow";
import { consentUpload, useConsentUpload } from "@/components/voice/consentUpload";
import { ConsentUploadNotice } from "@/components/voice/ConsentUploadNotice";
import { Group, LinkRow, Row } from "@/components/voice/Group";
import { VoiceKeyboard } from "@/components/voice/VoiceKeyboard";
import { VoiceTestCard } from "@/components/voice/VoiceTestCard";

export function ProfileScreen() {
  const account = useAccount();
  const [deleted, setDeleted] = useState(false);

  if (!account.data) {
    if (account.error) return <ErrorState error={account.error} onRetry={account.reload} title="Couldn't load your profile" />;
    return <PageSkeleton />;
  }

  const { user, voiceProfile: profile } = account.data;

  // DELETE /api/profile/voice: the profile and its recording. Songs and takes are separate and stay.
  const remove = async () => {
    await api.deleteVoiceProfile();
    consentUpload.clear();
    setQueryData<MeResponse>(keys.me, (prev) => (prev ? { ...prev, voiceProfile: null } : prev));
    invalidate(keys.me, keys.plan);
    setDeleted(true);
  };

  return (
    <div className="animate-fade-up mx-auto max-w-2xl">
      <PageHeader title={user.isGuest ? "Guest singer" : account.name} />
      <div className="space-y-8">
        {deleted && !profile && <Notice>Your voice profile was deleted.</Notice>}
        {user.isGuest && <GuestCard />}

        {profile ? (
          <VoiceGroup profile={profile} />
        ) : (
          <>
            <ConsentUploadNotice hasOlder={false} />
            <VoiceTestCard title="No voice profile yet" />
          </>
        )}

        <Group>
          <LinkRow href="/app/coach" icon={Dumbbell} title="Daily practice" />
          <LinkRow href="/app/settings" icon={Settings} title="Settings" />
        </Group>

        <Progress user={user} />

        {profile && (
          <Group
            title="Your voice data"
            note={
              profile.consentAudioUrl
                ? "Your voice profile is used to pick keys and coach you. Your recording is used only to make songs in your voice when you choose that option."
                : "Your voice profile is used to pick keys and coach you."
            }
          >
            <ConfirmRow
              icon={Trash2}
              title="Delete voice data"
              question="This removes your voice profile, range and voice recording. Your songs and takes stay, including songs already made in your voice."
              confirmLabel="Delete"
              onConfirm={remove}
            />
          </Group>
        )}
      </div>
    </div>
  );
}

function VoiceGroup({ profile }: { profile: VoiceProfile }) {
  const recorded = useHasVoiceRecording();
  const upload = useConsentUpload();
  return (
    <section>
      <div className="mb-3 flex items-center justify-between gap-4">
        <h2 className="text-xl font-bold tracking-[-0.02em]">Your voice</h2>
        <Link href="/app/voice-test" className="-my-2 inline-flex min-h-11 items-center font-semibold text-accent hover:underline">
          Retake test
        </Link>
      </div>
      <ConsentUploadNotice hasOlder={recorded} className="mb-3" />
      <Card className="divide-y divide-line overflow-hidden">
        <div className="p-5 sm:p-6">
          <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
            <p className="text-[2.5rem] leading-none font-bold tracking-[-0.04em]">{voiceTypeLabel(profile)}</p>
            <p className="text-sm text-muted tabular-nums">
              {midiToName(profile.lowestMidi)}–{midiToName(profile.highestMidi)} · comfortable {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
            </p>
          </div>
          <div className="mt-6">
            <VoiceKeyboard low={profile.lowestMidi} high={profile.highestMidi} comfortLow={profile.comfortLowMidi} comfortHigh={profile.comfortHighMidi} />
          </div>
        </div>
        {recorded ? (
          <Row icon={Mic} title={SITE_WITHOUT_OWN_VOICE ? "Voice recording" : "Own voice"} trailing={<span className="inline-flex shrink-0 items-center gap-1.5 text-sm font-medium text-success"><Check className="size-4" aria-hidden /> Recorded</span>} />
        ) : upload === "uploading" || upload === "failed" ? (
          <Row icon={Mic} title="Own voice" sub={upload === "uploading" ? "Saving…" : "Not saved yet"} />
        ) : (
          <LinkRow href="/app/voice-test" icon={Mic} title="Record your voice" />
        )}
      </Card>
    </section>
  );
}

function GuestCard() {
  return (
    <Card className="flex flex-col gap-4 p-5 sm:flex-row sm:items-center sm:justify-between sm:p-6">
      <div>
        <p className="text-lg font-bold tracking-[-0.02em]">You&apos;re a guest</p>
        <p className="mt-0.5 text-sm text-muted">Sign up to keep your songs, takes and voice.</p>
      </div>
      <div className="flex shrink-0 gap-2">
        <LinkButton href="/signin?mode=signup&next=/app/profile" variant="secondary">
          Sign up
        </LinkButton>
        <LinkButton href="/signin?next=/app/profile" variant="ghost">
          Sign in
        </LinkButton>
      </div>
    </Card>
  );
}

/** GET /api/progress?days=14 returns only the days with takes. */
function Progress({ user }: { user: ApiUser }) {
  const q = useProgress();
  const days: ProgressPoint[] = q.data ?? [];
  const first = days[0];
  const last = days.at(-1);

  return (
    <section>
      <div className="mb-3 flex items-baseline justify-between gap-4">
        <h2 className="text-xl font-bold tracking-[-0.02em]">Progress</h2>
        <span className="text-[13px] text-muted">Last 14 days</span>
      </div>
      {q.loading ? (
        <Skeleton className="h-40" />
      ) : q.error ? (
        <ErrorState error={q.error} onRetry={q.reload} title="Couldn't load your progress" />
      ) : !first || !last ? (
        <Card className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 px-5 py-3 text-sm text-muted">
          No practice yet.
          <Link href="/app/library" className="-my-1 inline-flex min-h-11 items-center font-semibold text-accent hover:underline">
            Pick a song to sing
          </Link>
        </Card>
      ) : (
        <Card className="p-5 sm:p-6">
          <div className="grid grid-cols-3 gap-3">
            <Stat label="Accuracy" value={`${last.accuracy}`} delta={days.length > 1 ? last.accuracy - first.accuracy : 0} />
            <Stat label="Minutes" value={`${days.reduce((a, p) => a + p.minutes, 0)}`} />
            <Stat label="Day streak" value={`${user.streakDays}`} />
          </div>
          {days.length > 1 && (
            <div className="mt-5">
              <LineChart data={days} value={(p) => p.accuracy} label="Accuracy" color={c.accent} height={160} />
            </div>
          )}
        </Card>
      )}
    </section>
  );
}

function Stat({ label, value, delta = 0 }: { label: string; value: string; delta?: number }) {
  return (
    <div>
      <p className="text-[13px] text-muted">{label}</p>
      <p className="text-[1.75rem] leading-tight font-bold tracking-[-0.03em] tabular-nums">
        {value}
        {delta !== 0 && (
          <span className={`ml-1.5 text-sm font-semibold tracking-normal ${delta > 0 ? "text-success" : "text-muted"}`}>
            {delta > 0 ? "+" : "−"}
            {Math.abs(delta)}
          </span>
        )}
      </p>
    </div>
  );
}
