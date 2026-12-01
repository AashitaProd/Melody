import type { AudioStorage } from './storage.ts';
import { assertValidKey, encodeKey, keyUnderBase } from './storage.ts';
import { EMPTY_SHA256, sha256Hex, signV4 } from './sigv4.ts';

export interface S3StorageOptions {
  /** e.g. https://<account-id>.r2.cloudflarestorage.com. Empty = AWS (https://<bucket>.s3.<region>.amazonaws.com). */
  endpoint?: string;
  region: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
  /** Public URL prefix for objects (R2 custom domain / r2.dev, CloudFront). Empty = served through the API. */
  publicBaseUrl?: string;
  /** Where the API serves objects when there is no public URL: <PUBLIC_BASE_URL>/api/media. */
  servedBaseUrl: string;
  fetch?: typeof fetch;
  now?: () => Date;
}

/**
 * S3 / Cloudflare R2 over plain fetch with SigV4 signing (no SDK). With S3_ENDPOINT set the
 * bucket goes in the path (R2, MinIO); without it, AWS virtual-hosted URLs are used.
 */
export class S3Storage implements AudioStorage {
  readonly name = 's3';
  private fetch: typeof fetch;
  private now: () => Date;
  private publicBase: string;

  constructor(private opts: S3StorageOptions) {
    this.fetch = opts.fetch ?? globalThis.fetch;
    this.now = opts.now ?? (() => new Date());
    this.publicBase = (opts.publicBaseUrl || opts.servedBaseUrl).replace(/\/+$/, '');
  }

  objectUrl(key: string): URL {
    assertValidKey(key);
    const { endpoint, bucket, region } = this.opts;
    if (endpoint) return new URL(`${endpoint.replace(/\/+$/, '')}/${encodeURIComponent(bucket)}/${encodeKey(key)}`);
    return new URL(`https://${bucket}.s3.${region}.amazonaws.com/${encodeKey(key)}`);
  }

  private async send(method: 'PUT' | 'GET' | 'DELETE', key: string, body?: Uint8Array, contentType?: string): Promise<Response> {
    const url = this.objectUrl(key);
    const signed = signV4(
      {
        method,
        url,
        headers: contentType ? { 'content-type': contentType } : {},
        payloadHash: body ? sha256Hex(body) : EMPTY_SHA256,
        region: this.opts.region,
        now: this.now(),
      },
      this.opts,
    );
    return this.fetch(url, { method, headers: signed.headers, body: body as BodyInit | undefined });
  }

  private async fail(res: Response, what: string): Promise<never> {
    const text = await res.text().catch(() => '');
    const code = /<Code>([^<]+)<\/Code>/.exec(text)?.[1];
    throw new Error(`S3 ${what} failed: HTTP ${res.status}${code ? ` ${code}` : ''}`);
  }

  async put(key: string, bytes: Uint8Array, contentType: string) {
    const res = await this.send('PUT', key, bytes, contentType);
    if (!res.ok) await this.fail(res, `PUT ${key}`);
    await res.body?.cancel();
    return `${this.publicBase}/${encodeKey(key)}`;
  }

  async get(key: string) {
    const res = await this.send('GET', key);
    if (res.status === 404) {
      await res.body?.cancel();
      return undefined;
    }
    if (!res.ok) await this.fail(res, `GET ${key}`);
    return { bytes: new Uint8Array(await res.arrayBuffer()), contentType: res.headers.get('content-type') || 'application/octet-stream' };
  }

  async delete(key: string) {
    const res = await this.send('DELETE', key);
    if (!res.ok && res.status !== 404) await this.fail(res, `DELETE ${key}`);
    await res.body?.cancel();
  }

  keyForUrl(url: string) {
    return keyUnderBase(this.publicBase, url);
  }
}
