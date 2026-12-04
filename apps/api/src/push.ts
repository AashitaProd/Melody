/**
 * Web push (the notifications an installed website shows, like an app). The only file that imports
 * web-push: see notify.ts.
 *
 * Messages are signed with a VAPID key pair. It comes from VAPID_PUBLIC_KEY and VAPID_PRIVATE_KEY, or
 * else is made on the first start and kept in the database (app_settings), so it stays the same
 * across restarts and deploys: browsers subscribed with one key can't be reached with another.
 */
import webpush from 'web-push';
import type { Notifier, PushMessage } from './notify.ts';
import type { Repo } from './repo.ts';

export interface VapidKeys {
  publicKey: string;
  privateKey: string;
}

/** How one message is handed to a push service (web-push's sendNotification; tests pass their own). */
export type PushSend = (subscription: webpush.PushSubscription, payload: string, options: webpush.RequestOptions) => Promise<unknown>;

const KEYS_SETTING = 'vapid_keys';
const DEFAULT_SUBJECT = 'https://melody.aashita.ai';
/** A message nobody's phone took within a day is old news. */
const TTL_SECONDS = 24 * 60 * 60;
const SEND_TIMEOUT_MS = 10_000;

/**
 * Who push services can contact about this sender: VAPID_SUBJECT, else the public address if it is
 * https, else the live site. Apple refuses localhost.
 */
export function vapidSubject(env: NodeJS.ProcessEnv = process.env): string {
  if (env.VAPID_SUBJECT) return env.VAPID_SUBJECT;
  const base = env.PUBLIC_BASE_URL?.replace(/\/+$/, '');
  if (base?.startsWith('https://') && !/^https:\/\/(localhost|127\.|\[::1\])/.test(base)) return base;
  return DEFAULT_SUBJECT;
}

/** True when the pair can sign a message (right lengths, base64url). */
function usable(keys: Partial<VapidKeys> | undefined, subject: string): keys is VapidKeys {
  if (typeof keys?.publicKey !== 'string' || typeof keys.privateKey !== 'string') return false;
  try {
    webpush.getVapidHeaders('https://fcm.googleapis.com', subject, keys.publicKey, keys.privateKey, 'aes128gcm');
    return true;
  } catch {
    return false;
  }
}

export class PushNotifier implements Notifier {
  private constructor(
    private repo: Repo,
    private keys: VapidKeys,
    private subject: string,
    private sendOne: PushSend,
  ) {}

  /** Keys from `env` (VAPID_PUBLIC_KEY and VAPID_PRIVATE_KEY) if set, else the stored ones, made the first time. */
  static async open(repo: Repo, opts: { env?: NodeJS.ProcessEnv; send?: PushSend } = {}): Promise<PushNotifier> {
    const env = opts.env ?? process.env;
    const subject = vapidSubject(env);
    let keys: VapidKeys | undefined;
    if (env.VAPID_PUBLIC_KEY || env.VAPID_PRIVATE_KEY) {
      const given = { publicKey: env.VAPID_PUBLIC_KEY, privateKey: env.VAPID_PRIVATE_KEY };
      if (usable(given, subject)) keys = given;
      else console.warn('[push] VAPID_PUBLIC_KEY / VAPID_PRIVATE_KEY are not a usable pair; using the stored keys.');
    }
    if (!keys) {
      const stored = (await repo.getSetting(KEYS_SETTING)) as Partial<VapidKeys> | undefined;
      keys = usable(stored, subject) ? stored : undefined;
      if (!keys) {
        // Two servers starting at once: the first insert wins and both use it.
        const made = (await repo.initSetting(KEYS_SETTING, webpush.generateVAPIDKeys())) as Partial<VapidKeys>;
        if (!usable(made, subject)) throw new Error('[push] The stored VAPID keys are not usable. Delete app_settings row vapid_keys to make new ones.');
        keys = made;
      }
    }
    return new PushNotifier(repo, keys, subject, opts.send ?? ((sub, payload, options) => webpush.sendNotification(sub, payload, options)));
  }

  get publicKey() {
    return this.keys.publicKey;
  }

  async send(userId: string, message: PushMessage): Promise<number> {
    let subs;
    try {
      subs = await this.repo.listPushSubscriptions(userId);
    } catch (err) {
      console.warn('[push] could not read subscriptions:', err instanceof Error ? err.message : err);
      return 0;
    }
    const payload = JSON.stringify(message);
    const sent = await Promise.all(
      subs.map(async (s) => {
        try {
          await this.sendOne({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, {
            vapidDetails: { subject: this.subject, ...this.keys },
            TTL: TTL_SECONDS,
            urgency: 'high',
            timeout: SEND_TIMEOUT_MS,
          });
          return 1;
        } catch (err) {
          const status = (err as { statusCode?: number }).statusCode;
          // 404/410: the browser unsubscribed or was reset. (Not 403: Apple also sends it for a fault in our signature.)
          if (status === 404 || status === 410) {
            await this.repo.deletePushSubscription(s.endpoint).catch(() => {});
          } else {
            console.warn(`[push] ${new URL(s.endpoint).host} refused a message (${status ?? 'no answer'}):`, err instanceof Error ? err.message : err);
          }
          return 0;
        }
      }),
    );
    return sent.reduce<number>((a, b) => a + b, 0);
  }
}
