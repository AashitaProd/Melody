import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { EMPTY_SHA256, sha256Hex, signV4 } from '../src/storage/sigv4.ts';
import { S3Storage } from '../src/storage/s3.ts';
import { LocalDiskStorage } from '../src/storage/local.ts';
import { createStorage, isValidKey } from '../src/storage/index.ts';
import { loadConfig } from '../src/config.ts';

// AWS documentation example credentials (not real).
const creds = { accessKeyId: 'AKIAIOSFODNN7EXAMPLE', secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY' };
const t0 = new Date('2013-05-24T00:00:00Z');

test('sigv4: matches the AWS S3 "GET Object" example', () => {
  const s = signV4(
    { method: 'GET', url: new URL('https://examplebucket.s3.amazonaws.com/test.txt'), headers: { Range: 'bytes=0-9' }, payloadHash: EMPTY_SHA256, region: 'us-east-1', now: t0 },
    creds,
  );
  assert.equal(s.signature, 'f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41');
  assert.equal(
    s.headers.authorization,
    'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
  );
  assert.equal(s.headers['x-amz-date'], '20130524T000000Z');
  assert.equal(s.headers.host, undefined, 'host is signed but left for fetch to send');
});

test('sigv4: matches the AWS S3 "GET Bucket (list objects)" example (query string)', () => {
  const s = signV4(
    { method: 'GET', url: new URL('https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J'), payloadHash: EMPTY_SHA256, region: 'us-east-1', now: t0 },
    creds,
  );
  assert.equal(s.signature, '34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7');
});

type Call = { url: string; method: string; headers: Record<string, string>; body?: Uint8Array };
function stubFetch(respond: (call: Call) => Response) {
  const calls: Call[] = [];
  const fetch = (async (input: URL | RequestInfo, init?: RequestInit) => {
    const call: Call = { url: String(input), method: init?.method ?? 'GET', headers: { ...(init?.headers as Record<string, string>) }, body: init?.body as Uint8Array | undefined };
    calls.push(call);
    return respond(call);
  }) as typeof globalThis.fetch;
  return { fetch, calls };
}

const r2 = (fetch: typeof globalThis.fetch, publicBaseUrl?: string) =>
  new S3Storage({
    endpoint: 'https://acct123.r2.cloudflarestorage.com/',
    region: 'auto',
    bucket: 'songmate-audio',
    accessKeyId: 'AK',
    secretAccessKey: 'SK',
    publicBaseUrl,
    servedBaseUrl: 'http://api.local/api/media',
    fetch,
    now: () => t0,
  });

test('S3Storage (R2): PUT is path-style, signed, with the body hash and content type', async () => {
  const { fetch, calls } = stubFetch(() => new Response(null, { status: 200 }));
  const bytes = new TextEncoder().encode('fake webm bytes');
  const url = await r2(fetch, 'https://audio.example.com/').put('takes/take-1-abc.webm', bytes, 'audio/webm');

  assert.equal(url, 'https://audio.example.com/takes/take-1-abc.webm');
  assert.equal(calls.length, 1);
  const c = calls[0];
  assert.equal(c.method, 'PUT');
  assert.equal(c.url, 'https://acct123.r2.cloudflarestorage.com/songmate-audio/takes/take-1-abc.webm');
  assert.equal(c.headers['content-type'], 'audio/webm');
  assert.equal(c.headers['x-amz-content-sha256'], sha256Hex(bytes));
  assert.equal(c.headers['x-amz-date'], '20130524T000000Z');
  assert.match(c.headers.authorization, /^AWS4-HMAC-SHA256 Credential=AK\/20130524\/auto\/s3\/aws4_request, SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/);
  assert.deepEqual(c.body, bytes);

  // Same request signed independently gives the same signature.
  const expected = signV4(
    { method: 'PUT', url: new URL(c.url), headers: { 'content-type': 'audio/webm' }, payloadHash: sha256Hex(bytes), region: 'auto', now: t0 },
    { accessKeyId: 'AK', secretAccessKey: 'SK' },
  );
  assert.equal(c.headers.authorization, expected.headers.authorization);
});

test('S3Storage: without a public base URL, URLs point at the API media route', async () => {
  const { fetch } = stubFetch(() => new Response(null, { status: 200 }));
  const s = r2(fetch);
  const url = await s.put('takes/t.ogg', new Uint8Array([1]), 'audio/ogg');
  assert.equal(url, 'http://api.local/api/media/takes/t.ogg');
  assert.equal(s.keyForUrl(url), 'takes/t.ogg');
  assert.equal(s.keyForUrl('https://elsewhere.example/takes/t.ogg'), undefined);
});

test('S3Storage: GET returns bytes + content type, 404 → undefined; DELETE tolerates 404', async () => {
  const { fetch, calls } = stubFetch((c) => {
    if (c.method === 'GET' && c.url.endsWith('/missing.webm')) return new Response('<Error><Code>NoSuchKey</Code></Error>', { status: 404 });
    if (c.method === 'GET') return new Response(new Uint8Array([7, 8, 9]), { status: 200, headers: { 'content-type': 'audio/webm' } });
    return new Response(null, { status: c.url.endsWith('/gone.webm') ? 404 : 204 });
  });
  const s = r2(fetch);
  const got = await s.get('takes/a.webm');
  assert.deepEqual([...got!.bytes], [7, 8, 9]);
  assert.equal(got!.contentType, 'audio/webm');
  assert.equal(await s.get('takes/missing.webm'), undefined);
  await s.delete('takes/a.webm');
  await s.delete('takes/gone.webm');
  assert.deepEqual(
    calls.map((c) => c.method),
    ['GET', 'GET', 'DELETE', 'DELETE'],
  );
  assert.equal(calls[0].headers['x-amz-content-sha256'], EMPTY_SHA256);
  assert.equal(calls[0].headers['content-type'], undefined);
});

test('S3Storage: errors surface the S3 error code; AWS mode uses virtual-hosted URLs', async () => {
  const { fetch, calls } = stubFetch(() => new Response('<Error><Code>AccessDenied</Code></Error>', { status: 403 }));
  const aws = new S3Storage({ region: 'eu-west-1', bucket: 'my-bucket', accessKeyId: 'AK', secretAccessKey: 'SK', servedBaseUrl: 'http://x/api/media', fetch, now: () => t0 });
  await assert.rejects(aws.put('takes/a.wav', new Uint8Array([1]), 'audio/wav'), /HTTP 403 AccessDenied/);
  assert.equal(calls[0].url, 'https://my-bucket.s3.eu-west-1.amazonaws.com/takes/a.wav');
  assert.match(calls[0].headers.authorization, /\/eu-west-1\/s3\/aws4_request/);
});

test('storage keys reject traversal and odd characters', async () => {
  for (const k of ['takes/a.webm', 'a', 'takes/take-1_x.m4a']) assert.ok(isValidKey(k), k);
  for (const k of ['', '../etc/passwd', 'takes/../x', '/abs', 'takes//x', '.hidden', 'takes/a b', 'takes/%2e%2e']) assert.ok(!isValidKey(k), k);
  const { fetch, calls } = stubFetch(() => new Response(null));
  await assert.rejects(r2(fetch).put('../x', new Uint8Array([1]), 'audio/wav'), /Invalid storage key/);
  assert.equal(calls.length, 0);
});

test('LocalDiskStorage: put/get/delete round trip under its directory', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'songmate-storage-'));
  try {
    const s = new LocalDiskStorage(dir, 'http://localhost:8787/api/media');
    const url = await s.put('takes/take-9.m4a', new Uint8Array([1, 2, 3]), 'audio/mp4');
    assert.equal(url, 'http://localhost:8787/api/media/takes/take-9.m4a');
    assert.deepEqual([...(await readFile(join(dir, 'takes', 'take-9.m4a')))], [1, 2, 3]);
    const got = await s.get('takes/take-9.m4a');
    assert.equal(got!.contentType, 'audio/mp4');
    assert.deepEqual([...got!.bytes], [1, 2, 3]);
    assert.equal(s.keyForUrl(url), 'takes/take-9.m4a');
    await s.delete('takes/take-9.m4a');
    assert.equal(await s.get('takes/take-9.m4a'), undefined);
    await s.delete('takes/take-9.m4a'); // missing is fine
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('config: STORAGE=s3 for R2, and fallback to local when credentials are missing', () => {
  const r2cfg = loadConfig({
    STORAGE: 's3',
    S3_ENDPOINT: 'https://acct.r2.cloudflarestorage.com',
    S3_BUCKET: 'b',
    S3_ACCESS_KEY_ID: 'k',
    S3_SECRET_ACCESS_KEY: 's',
    S3_PUBLIC_BASE_URL: 'https://pub.r2.dev/',
  });
  assert.deepEqual(r2cfg.storage, { kind: 's3', endpoint: 'https://acct.r2.cloudflarestorage.com', region: 'auto', bucket: 'b', accessKeyId: 'k', secretAccessKey: 's', publicBaseUrl: 'https://pub.r2.dev' });
  assert.equal(createStorage(r2cfg).name, 's3');
  assert.equal(loadConfig({ STORAGE: 's3', S3_BUCKET: 'b' }).storage.kind, 'local');
  const local = loadConfig({ STORAGE_DIR: '/tmp/x', MAX_AUDIO_MB: '2' });
  assert.deepEqual(local.storage, { kind: 'local', dir: '/tmp/x' });
  assert.equal(local.maxAudioBytes, 2 * 1024 * 1024);
});
