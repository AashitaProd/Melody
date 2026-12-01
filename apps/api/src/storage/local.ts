import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { dirname, join, resolve, sep } from 'node:path';
import { randomUUID } from 'node:crypto';
import type { AudioStorage } from './storage.ts';
import { assertValidKey, contentTypeForKey, encodeKey, keyUnderBase } from './storage.ts';

/**
 * Files under `dir` (STORAGE_DIR, default apps/api/data/uploads, gitignored), served by the API at
 * `<servedBaseUrl>/<key>` (GET /api/media/*). The content type comes from the key's extension.
 */
export class LocalDiskStorage implements AudioStorage {
  readonly name = 'local';
  private root: string;

  constructor(
    dir: string,
    private servedBaseUrl: string,
  ) {
    this.root = resolve(dir);
  }

  private path(key: string): string {
    assertValidKey(key);
    const p = join(this.root, ...key.split('/'));
    if (!p.startsWith(this.root + sep)) throw new Error(`Invalid storage key: ${JSON.stringify(key)}`);
    return p;
  }

  async put(key: string, bytes: Uint8Array, _contentType: string) {
    const p = this.path(key);
    await mkdir(dirname(p), { recursive: true });
    // Write then rename, so a reader never sees a half-written file.
    const tmp = `${p}.${randomUUID()}.tmp`;
    await writeFile(tmp, bytes);
    await rename(tmp, p);
    return `${this.servedBaseUrl.replace(/\/+$/, '')}/${encodeKey(key)}`;
  }

  async get(key: string) {
    try {
      const buf = await readFile(this.path(key));
      return { bytes: new Uint8Array(buf.buffer, buf.byteOffset, buf.byteLength), contentType: contentTypeForKey(key) };
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'ENOENT' || (err as NodeJS.ErrnoException).code === 'EISDIR') return undefined;
      throw err;
    }
  }

  async delete(key: string) {
    await rm(this.path(key), { force: true });
  }

  keyForUrl(url: string) {
    return keyUnderBase(this.servedBaseUrl, url);
  }
}
