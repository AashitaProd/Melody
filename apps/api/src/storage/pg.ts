import type pg from 'pg';
import { countUse } from '../db/usage.ts';
import type { AudioStorage, PutOptions } from './storage.ts';
import { assertValidKey, encodeKey, keyUnderBase, MEDIA_ROUTE_PREFIX, StorageFullError } from './storage.ts';

const MB = 1024 * 1024;

export interface PgStorageLimits {
  /** Space for one user's recordings (a guest's, an account's), and for all of them together. */
  guestBytes: number;
  userBytes: number;
  totalBytes: number;
  /** All guests together: the rest of the total is kept for accounts. */
  guestsTotalBytes: number;
  /** What one user, and everyone together, may upload in 24 hours: the space of replaced recordings isn't free at once. */
  userDayBytes: number;
  totalDayBytes: number;
  /** No uploads over this database size, so a full database never stops the rest of the app. */
  databaseBytes: number;
}

/** For Neon's free plan (512 MB). */
const DEFAULT_LIMITS: PgStorageLimits = {
  guestBytes: 12 * MB,
  userBytes: 20 * MB,
  totalBytes: 260 * MB,
  guestsTotalBytes: 180 * MB,
  userDayBytes: 40 * MB,
  totalDayBytes: 150 * MB,
  databaseBytes: 460 * MB,
};

/** Recordings in the `stored_audio` table, served by GET /api/media/*. For small deployments without a disk or a bucket. */
export class PgStorage implements AudioStorage {
  readonly name = 'postgres';
  constructor(
    private pool: pg.Pool,
    private servedBaseUrl: string,
    limits: Partial<PgStorageLimits> = {},
  ) {
    this.limits = { ...DEFAULT_LIMITS, ...limits };
  }
  /** Over them, put() throws StorageFullError. */
  private limits: PgStorageLimits;

  async put(key: string, bytes: Uint8Array, contentType: string, opts: PutOptions = {}) {
    assertValidKey(key);
    const userId = opts.userId ?? null;
    const c = await this.pool.connect();
    let failed = false;
    try {
      await c.query('begin');
      // One upload at a time, so parallel ones can't slip past the limits together.
      await c.query("set local lock_timeout = '5s'; set local idle_in_transaction_session_timeout = '10s'");
      await c.query("select pg_advisory_xact_lock(hashtext('songmate:stored_audio'))");
      // Files this upload takes the place of don't count.
      const { rows } = await c.query(
        `select coalesce(sum(octet_length(bytes)), 0)::float8 as total,
                coalesce(sum(octet_length(bytes)) filter (where user_id = $1), 0)::float8 as own,
                coalesce(sum(octet_length(bytes)) filter (where user_id in (select id from users where is_guest)), 0)::float8 as guests,
                coalesce((select is_guest from users where id = $1), false) as is_guest,
                pg_database_size(current_database())::float8 as database
           from stored_audio where not (key = any($2::text[]))`,
        [userId, [key, ...(opts.replaces ? [opts.replaces] : [])]],
      );
      const { total, own, guests, is_guest: isGuest, database } = rows[0];
      const n = bytes.byteLength;
      const l = this.limits;
      const userBytes = isGuest ? l.guestBytes : l.userBytes;
      if (userId && own + n > userBytes) throw new StorageFullError('user', userBytes);
      if (total + n > l.totalBytes || (isGuest && guests + n > l.guestsTotalBytes)) throw new StorageFullError('total', l.totalBytes);
      if (database + n > l.databaseBytes) throw new StorageFullError('total', l.databaseBytes);
      const day = 24 * 3_600_000;
      if (userId && (await countUse(c, `upload:${userId}`, n, day)) > l.userDayBytes) throw new StorageFullError('day', l.userDayBytes);
      if ((await countUse(c, 'upload', n, day)) > l.totalDayBytes) throw new StorageFullError('total', l.totalDayBytes);
      await c.query(
        `insert into stored_audio (key, content_type, bytes, user_id) values ($1, $2, $3, $4)
         on conflict (key) do update set content_type = excluded.content_type, bytes = excluded.bytes, user_id = excluded.user_id`,
        [key, contentType, Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength), userId],
      );
      await c.query('commit');
    } catch (err) {
      failed = !(await c.query('rollback').then(() => true, () => false));
      throw err;
    } finally {
      c.release(failed);
    }
    return `${this.servedBaseUrl.replace(/\/+$/, '')}/${encodeKey(key)}`;
  }

  async get(key: string) {
    const { rows } = await this.pool.query('select content_type, bytes from stored_audio where key = $1', [key]);
    return rows[0] ? { bytes: new Uint8Array(rows[0].bytes), contentType: rows[0].content_type as string } : undefined;
  }

  async head(key: string) {
    const { rows } = await this.pool.query('select content_type, octet_length(bytes) as size from stored_audio where key = $1', [key]);
    return rows[0] ? { size: rows[0].size as number, contentType: rows[0].content_type as string } : undefined;
  }

  async getPart(key: string, start: number, end: number) {
    const { rows } = await this.pool.query('select substring(bytes from $2::int for $3::int) as part from stored_audio where key = $1', [key, start + 1, end - start + 1]);
    return rows[0] ? new Uint8Array(rows[0].part) : undefined;
  }

  async delete(key: string) {
    await this.pool.query('delete from stored_audio where key = $1', [key]);
  }

  /** By path: the same recording is reachable on every address of the site (production, previews). */
  keyForUrl(url: string) {
    let u: URL;
    try {
      u = new URL(url);
    } catch {
      return undefined;
    }
    return keyUnderBase(`${u.origin}${MEDIA_ROUTE_PREFIX}`, `${u.origin}${u.pathname}`);
  }
}
