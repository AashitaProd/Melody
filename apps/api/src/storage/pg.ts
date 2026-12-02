import type pg from 'pg';
import type { AudioStorage, PutOptions } from './storage.ts';
import { assertValidKey, encodeKey, keyUnderBase, MEDIA_ROUTE_PREFIX, StorageFullError } from './storage.ts';

const MB = 1024 * 1024;

/** Recordings in the `stored_audio` table, served by GET /api/media/*. For small deployments without a disk or a bucket. */
export class PgStorage implements AudioStorage {
  readonly name = 'postgres';
  constructor(
    private pool: pg.Pool,
    private servedBaseUrl: string,
    /** Space for one user's recordings, and for all of them together. Over it, put() throws StorageFullError. */
    private limits: { userBytes: number; totalBytes: number } = { userBytes: 20 * MB, totalBytes: 350 * MB },
  ) {}

  async put(key: string, bytes: Uint8Array, contentType: string, opts: PutOptions = {}) {
    assertValidKey(key);
    const userId = opts.userId ?? null;
    const c = await this.pool.connect();
    let failed = false;
    try {
      await c.query('begin');
      // One upload at a time, so parallel ones can't slip past the limits together.
      await c.query("set local lock_timeout = '8s'");
      await c.query("select pg_advisory_xact_lock(hashtext('songmate:stored_audio'))");
      // Files this upload takes the place of don't count.
      const { rows } = await c.query(
        `select coalesce(sum(octet_length(bytes)), 0)::float8 as total,
                coalesce(sum(octet_length(bytes)) filter (where user_id = $1), 0)::float8 as own
           from stored_audio where not (key = any($2::text[]))`,
        [userId, [key, ...(opts.replaces ? [opts.replaces] : [])]],
      );
      if (userId && rows[0].own + bytes.byteLength > this.limits.userBytes) throw new StorageFullError('user', this.limits.userBytes);
      if (rows[0].total + bytes.byteLength > this.limits.totalBytes) throw new StorageFullError('total', this.limits.totalBytes);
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
