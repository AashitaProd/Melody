/**
 * "Sign in with Google": the website gets an ID token from Google's button (Google Identity
 * Services) and sends it here. The token is a JWT signed by Google (RS256); this checks the
 * signature against Google's published keys and that it was made for our client id.
 */
import { createPublicKey, verify, type JsonWebKey, type KeyObject } from 'node:crypto';

export interface GoogleIdentity {
  /** Google's id for the person: stays the same if their email changes. */
  sub: string;
  email: string;
  name?: string;
}

export class InvalidGoogleTokenError extends Error {}

const CERTS_URL = 'https://www.googleapis.com/oauth2/v3/certs';
const ISSUERS = new Set(['accounts.google.com', 'https://accounts.google.com']);
/** Clocks differ a little. */
const SKEW_MS = 60_000;
/** An unknown key id refetches the keys, but not more often than this. */
const REFETCH_MS = 60_000;

type Certs = { keys: (JsonWebKey & { kid?: string })[]; maxAgeMs?: number };

async function fetchGoogleCerts(): Promise<Certs> {
  const res = await fetch(CERTS_URL, { signal: AbortSignal.timeout(10_000) });
  if (!res.ok) throw new Error(`Google keys: HTTP ${res.status}`);
  const maxAge = /max-age=(\d+)/.exec(res.headers.get('cache-control') ?? '')?.[1];
  return { keys: ((await res.json()) as Certs).keys, maxAgeMs: maxAge ? Number(maxAge) * 1000 : undefined };
}

const json = (part: string) => JSON.parse(Buffer.from(part, 'base64url').toString('utf8')) as Record<string, unknown>;

export class GoogleVerifier {
  private keys = new Map<string, KeyObject>();
  private until = 0;
  private fetchedAt = 0;

  constructor(
    readonly clientId: string,
    private opts: { fetchCerts?: () => Promise<Certs>; now?: () => number } = {},
  ) {}

  private now() {
    return this.opts.now?.() ?? Date.now();
  }

  private async key(kid: string): Promise<KeyObject | undefined> {
    const t = this.now();
    const stale = t >= this.until;
    if (stale || (!this.keys.has(kid) && t - this.fetchedAt >= REFETCH_MS)) {
      const certs = await (this.opts.fetchCerts ?? fetchGoogleCerts)();
      this.keys = new Map(certs.keys.filter((k) => k.kid).map((k) => [k.kid!, createPublicKey({ key: k, format: 'jwk' })]));
      this.fetchedAt = t;
      this.until = t + (certs.maxAgeMs ?? 3_600_000);
    }
    return this.keys.get(kid);
  }

  /** The person the token is about. Throws InvalidGoogleTokenError when it isn't a good token for us. */
  async verify(idToken: string): Promise<GoogleIdentity> {
    const parts = idToken.split('.');
    if (parts.length !== 3) throw new InvalidGoogleTokenError('Not a Google sign-in token.');
    let header: Record<string, unknown>;
    let claims: Record<string, unknown>;
    try {
      header = json(parts[0]);
      claims = json(parts[1]);
    } catch {
      throw new InvalidGoogleTokenError('Not a Google sign-in token.');
    }
    if (header.alg !== 'RS256' || typeof header.kid !== 'string') throw new InvalidGoogleTokenError('Not a Google sign-in token.');
    const key = await this.key(header.kid);
    if (!key) throw new InvalidGoogleTokenError('Google sign-in token signed with an unknown key.');
    const signed = verify('RSA-SHA256', Buffer.from(`${parts[0]}.${parts[1]}`), key, Buffer.from(parts[2], 'base64url'));
    if (!signed) throw new InvalidGoogleTokenError('Google sign-in token has a bad signature.');

    const t = this.now();
    if (!ISSUERS.has(String(claims.iss))) throw new InvalidGoogleTokenError('Google sign-in token from someone else.');
    const aud = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
    if (!aud.includes(this.clientId)) throw new InvalidGoogleTokenError('Google sign-in token made for another app.');
    if (typeof claims.exp !== 'number' || claims.exp * 1000 + SKEW_MS < t) throw new InvalidGoogleTokenError('Google sign-in token has expired.');
    if (typeof claims.iat === 'number' && claims.iat * 1000 - SKEW_MS > t) throw new InvalidGoogleTokenError('Google sign-in token from the future.');
    if (typeof claims.sub !== 'string' || !claims.sub) throw new InvalidGoogleTokenError('Google sign-in token without a person.');
    if (typeof claims.email !== 'string' || !claims.email) throw new InvalidGoogleTokenError('Your Google account has no email address.');
    if (claims.email_verified !== true && claims.email_verified !== 'true') throw new InvalidGoogleTokenError('Your Google email address is not verified yet.');
    const name = typeof claims.name === 'string' && claims.name.trim() ? claims.name.trim().slice(0, 60) : undefined;
    return { sub: claims.sub, email: claims.email.trim().toLowerCase(), ...(name ? { name } : {}) };
  }
}
