"use client";

import { useState } from "react";
import Link from "next/link";
import { Check, Dumbbell, Mic, Settings, Trash2 } from "lucide-react";
import { midiToName, type ProgressPoint, type VoiceProfile } from "@songmate/shared";
import { api, type ApiUser, type MeResponse } from "@/lib/api";
import { keys, useAccount, useHasVoiceRecording, useProgress } from "@/lib/data";
import { invalidate, setQueryData } from "@/lib/query";
import { formatDate, voiceTypeLabel } from "@/lib/songs";
import { c } from "@/lib/theme";
import { ErrorState } from "@/components/ApiState";
import { LineChart } from "@/components/charts";
import { SITE_WITHOUT_OWN_VOICE } from "@/components/catalog/available";
import { PianoRange } from "@/components/PianoRange";
import { Card, EmptyState, LinkButton, Notice, PageHeader, PageSkeleton, Skeleton } from "@/components/ui";
import { ConfirmRow } from "@/components/voice/ConfirmRow";
import { consentUpload, useConsentUpload } from "@/components/voice/consentUpload";
import { ConsentUploadNotice } from "@/components/voice/ConsentUploadNotice";
import { Group, LinkRow, Row } from "@/components/voice/Group";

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
      <PageHeader
        title={user.isGuest ? "Guest singer" : account.name}
        sub={profile ? `${voiceTypeLabel(profile)} · ${midiToName(profile.lowestMidi)}–${midiToName(profile.highestMidi)}` : undefined}
      />
      <div className="space-y-8">
        {deleted && !profile && <Notice>Your voice profile was deleted.</Notice>}
        {user.isGuest && <GuestCard />}

        {profile ? (
          <VoiceGroup profile={profile} />
        ) : (
          <>
            <ConsentUploadNotice hasOlder={false} />
            <EmptyState
              icon={<Mic className="size-6" />}
              title="No voice profile yet"
              body="Take the 1-minute voice test so SongMate can pick keys, parts and exercises for your voice."
              action={<LinkButton href="/app/voice-test">Take voice test</LinkButton>}
            />
          </>
        )}

        <Group>
          <LinkRow href="/app/coach" icon={Dumbbell} title="Daily practice" sub="Warm-ups and exercises from your coach" />
          <LinkRow href="/app/settings" icon={Settings} title="Settings" sub="Account and appearance" />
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
  const span = profile.highestMidi - profile.lowestMidi;
  return (
    <section>
      <div className="mb-3 flex items-center justify-between gap-4">
        <h2 className="text-xl font-bold tracking-tight">Your voice</h2>
        <Link href="/app/voice-test" className="-my-2 inline-flex min-h-11 items-center font-semibold text-accent hover:underline">
          Retake test
        </Link>
      </div>
      <ConsentUploadNotice hasOlder={recorded} className="mb-3" />
      <Card className="divide-y divide-line overflow-hidden">
        <div className="p-5">
          <p className="text-[2rem] leading-tight font-bold tracking-[-0.03em]">{voiceTypeLabel(profile)}</p>
          <p className="mt-1 text-sm text-muted tabular-nums">
            {span} semitones · comfort zone {midiToName(profile.comfortLowMidi)}–{midiToName(profile.comfortHighMidi)}
          </p>
          <div className="mt-5">
            <PianoRange low={profile.lowestMidi} high={profile.highestMidi} comfortLow={profile.comfortLowMidi} comfortHigh={profile.comfortHighMidi} />
          </div>
          <p className="mt-3 text-[13px] text-muted">Updated {formatDate(profile.updatedAt)}</p>
        </div>
        {recorded ? (
          <Row icon={Mic} title={SITE_WITHOUT_OWN_VOICE ? "Voice recording" : "Own voice"} sub={SITE_WITHOUT_OWN_VOICE ? "Saved to your profile" : "Songs can be sung in your voice"} trailing={<span className="inline-flex shrink-0 items-center gap-1.5 text-sm font-medium text-success"><Check className="size-4" aria-hidden /> Recorded</span>} />
        ) : upload === "uploading" || upload === "failed" ? (
          <Row icon={Mic} title="Own voice" sub={upload === "uploading" ? "Saving…" : "Not saved yet"} />
        ) : (
          <LinkRow href="/app/voice-test" icon={Mic} title="Record your voice" sub={SITE_WITHOUT_OWN_VOICE ? "Keep it with your voice profile" : "So songs can be sung in your voice"} />
        )}
      </Card>
    </section>
  );
}

function GuestCard() {
  return (
    <Card className="p-5">
      <p className="font-semibold">You&apos;re using SongMate as a guest</p>
      <p className="mt-0.5 text-sm text-muted">Create an account to keep your songs, takes and voice profile.</p>
      <div className="mt-4 flex gap-2">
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
        <h2 className="text-xl font-bold tracking-tight">Progress</h2>
        <span className="text-[13px] text-muted">Last 14 days</span>
      </div>
      {q.loading ? (
        <Skeleton className="h-40" />
      ) : q.error ? (
        <ErrorState error={q.error} onRetry={q.reload} title="Couldn't load your progress" />
      ) : !first || !last ? (
        <Card className="p-5 text-sm text-muted">
          No practice yet.{" "}
          <Link href="/app/library" className="font-semibold text-accent hover:underline">
            Pick a song to sing
          </Link>
        </Card>
      ) : (
        <Card className="p-5">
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
      <p className="text-2xl font-bold tracking-tight tabular-nums">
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
