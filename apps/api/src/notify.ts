/**
 * Push messages, as the rest of the API sees them. The sending itself is in push.ts, the only file
 * that imports web-push: the website bundles app.ts and jobs.ts (apps/web/src/app/api), and must not
 * pull in web-push with them.
 */
import type { Song } from './shared.ts';

/** What a browser's service worker gets (apps/web/public/sw.js shows it). */
export interface PushMessage {
  title: string;
  body: string;
  /** Page to open when the notification is tapped: a path on the website. */
  url: string;
  /** A newer message with the same tag replaces the older one on the device. */
  tag?: string;
}

export interface Notifier {
  /** The VAPID public key browsers subscribe with (base64url). */
  readonly publicKey: string;
  /** Sends to all of the user's browsers. Never throws; returns how many took the message. */
  send(userId: string, message: PushMessage): Promise<number>;
}

/**
 * Push services of the browsers people use: Chrome, Android, Samsung and Opera (FCM), Firefox
 * (Mozilla), Safari and iPhone (Apple) and Edge (Windows). The server posts to the endpoint it is
 * given, so any other address is refused: it could point into the server's own network.
 */
const PUSH_HOSTS = ['fcm.googleapis.com', 'android.googleapis.com', 'push.services.mozilla.com', 'push.apple.com', 'notify.windows.com'];

export function isPushEndpoint(endpoint: string): boolean {
  let url: URL;
  try {
    url = new URL(endpoint);
  } catch {
    return false;
  }
  if (url.protocol !== 'https:' || url.port || url.username || url.password) return false;
  const host = url.hostname.toLowerCase();
  return PUSH_HOSTS.some((h) => host === h || host.endsWith(`.${h}`));
}

/** The website page for a song (like songHref in apps/web/src/lib/songs.ts). */
const songPage = (song: Pick<Song, 'id' | 'source' | 'catalog'>) =>
  song.source === 'catalog' && song.catalog ? `/app/catalog/${encodeURIComponent(song.catalog.videoId)}` : `/app/songs/${encodeURIComponent(song.id)}`;

const named = (song: Pick<Song, 'title'>) => (song.title.trim() ? `“${song.title.trim()}”` : 'Your song');

export const messages = {
  songReady: (song: Pick<Song, 'id' | 'title' | 'source' | 'catalog'>): PushMessage => ({
    title: 'Your song is ready',
    body: `${named(song)} is ready to sing.`,
    url: songPage(song),
    tag: song.id,
  }),
  songFailed: (song: Pick<Song, 'id' | 'title'>): PushMessage => ({
    title: 'Your song could not be made',
    body: `${named(song)} didn’t finish. Open it to try again.`,
    url: `/app/songs/${encodeURIComponent(song.id)}/generating`,
    tag: song.id,
  }),
  /** `reason` is the import's own message, written for users (jobs.ts ImportTask). */
  importFailed: (song: Pick<Song, 'id' | 'title' | 'source' | 'catalog'>, reason: string): PushMessage => ({
    title: 'Your song could not be downloaded',
    body: `${named(song)}: ${reason}`.slice(0, 240),
    url: songPage(song),
    tag: song.id,
  }),
  test: (): PushMessage => ({
    title: 'Notifications are on',
    body: 'We’ll tell you here when your songs are ready.',
    url: '/app/settings',
    tag: 'test',
  }),
};
