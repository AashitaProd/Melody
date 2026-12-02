import type pg from 'pg';
import type { AudioStorage } from './storage.ts';
import { assertValidKey, encodeKey, keyUnderBase } from './storage.ts';

/** Recordings in the `stored_audio` table, served by GET /api/media/*. For small deployments without a disk or a bucket. */
export class PgStorage implements AudioStorage {
  readonly name = 'postgres';
  constructor(
    private pool: pg.Pool,
    private servedBaseUrl: string,
  ) {}

  async put(key: string, bytes: Uint8Array, contentType: string) {
    assertValidKey(key);
    await this.pool.query(
      `insert into stored_audio (key, content_type, bytes) values ($1, $2, $3)
       on conflict (key) do update set content_type = excluded.content_type, bytes = excluded.bytes`,
      [key, contentType, Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength)],
    );
    return `${this.servedBaseUrl.replace(/\/+$/, '')}/${encodeKey(key)}`;
  }

  async get(key: string) {
    const { rows } = await this.pool.query('select content_type, bytes from stored_audio where key = $1', [key]);
    return rows[0] ? { bytes: new Uint8Array(rows[0].bytes), contentType: rows[0].content_type as string } : undefined;
  }

  async delete(key: string) {
    await this.pool.query('delete from stored_audio where key = $1', [key]);
  }

  keyForUrl(url: string) {
    return keyUnderBase(this.servedBaseUrl, url);
  }
}
