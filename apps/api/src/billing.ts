/**
 * Billing rules. PLAN.md §2: "Freemium: free daily song credits + paid plan (more songs, voice model, HD export)".
 * No payment provider yet (PLAN.md week 4); the plan only changes in the database.
 *
 * - Creating a song (POST /api/songs/draft) costs SONG_CREDIT_COST on the free plan, nothing on Pro.
 * - The charge is made once per song, atomically with saving it (Repo.createDraftSong). Edits, section
 *   rewrites and (re)generating the song's music are free. Deleting a song does not refund it.
 * - Free credits top up to FREE_DAILY_CREDITS at 00:00 UTC (a top-up, not an accumulation: a larger
 *   balance is kept as is).
 * - While billing is off (BILLING_ENABLED unset, the default) everything is free: songs cost 0 and nobody is
 *   blocked. Charges and the credit ledger still work the same way, so switching it on needs no migration.
 */
import { HttpError } from './errors.ts';

export const FREE_DAILY_CREDITS = 3;
export const SONG_CREDIT_COST = 1;

export type Plan = 'free' | 'pro';

let enabled = false;
/** Whether credits are enforced (config.billingEnabled, set once at startup; tests switch it on). */
export const billingEnabled = (): boolean => enabled;
export function setBillingEnabled(on: boolean): void {
  enabled = on;
}

/** The billing day (UTC calendar date, YYYY-MM-DD) that `now` falls in. */
export const billingDay = (now: Date): string => now.toISOString().slice(0, 10);

/** When the next daily top-up happens (next 00:00 UTC). */
export function nextTopUpAt(now: Date): string {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1)).toISOString();
}

/** The balance after the daily top-up for `day`. `creditsDay` is the day the stored balance belongs to. */
export function effectiveCredits(stored: { songCredits: number; creditsDay: string }, day: string): number {
  return stored.creditsDay < day ? Math.max(stored.songCredits, FREE_DAILY_CREDITS) : stored.songCredits;
}

/** What creating one song costs on this plan. */
export const songCost = (plan: Plan): number => (!enabled || plan === 'pro' ? 0 : SONG_CREDIT_COST);

/** `billing` on GET /api/me and `details` of the 402 out_of_credits error. */
export interface BillingInfo {
  plan: Plan;
  /** False while everything is free (BILLING_ENABLED off): clients should hide credit counts and upgrade prompts. */
  enabled: boolean;
  /** Credits left right now (after today's top-up). Pro doesn't spend them. */
  songCredits: number;
  /** Creating songs spends no credits (Pro, or billing off). */
  unlimited: boolean;
  /** What one new song costs on this plan (0 on Pro). */
  songCost: number;
  /** Whether POST /api/songs/draft would be allowed right now. */
  canCreateSong: boolean;
  dailyFreeCredits: number;
  /** Next top-up (ISO, 00:00 UTC). */
  creditsResetAt: string;
}

export function billingInfo(user: { plan: Plan; songCredits: number; creditsDay: string }, now: Date): BillingInfo {
  const songCredits = effectiveCredits(user, billingDay(now));
  const cost = songCost(user.plan);
  return {
    plan: user.plan,
    enabled,
    songCredits,
    unlimited: !enabled || user.plan === 'pro',
    songCost: cost,
    canCreateSong: songCredits >= cost,
    dailyFreeCredits: FREE_DAILY_CREDITS,
    creditsResetAt: nextTopUpAt(now),
  };
}

/** 402 for a free user with no credits left. `details` is the current BillingInfo. */
export function outOfCreditsError(info: BillingInfo): HttpError {
  return new HttpError(
    402,
    'out_of_credits',
    "You've used your free song credits for today. New ones arrive at midnight UTC, or upgrade to Pro.",
    info,
  );
}

/** Thrown by Repo.createDraftSong when the balance can't cover the song (nothing is saved). */
export class OutOfCreditsError extends Error {
  constructor() {
    super('Not enough song credits.');
    this.name = 'OutOfCreditsError';
  }
}

/** Idempotency-Key header: 1–200 visible ASCII characters (e.g. a UUID). */
export const IDEMPOTENCY_KEY = /^[\x21-\x7e]{1,200}$/;
