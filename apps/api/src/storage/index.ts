import type { Config } from '../config.ts';
import { MEDIA_ROUTE_PREFIX } from './storage.ts';
import type { AudioStorage } from './storage.ts';
import { LocalDiskStorage } from './local.ts';
import { S3Storage } from './s3.ts';

export * from './storage.ts';
export { LocalDiskStorage } from './local.ts';
export { S3Storage } from './s3.ts';

/** STORAGE=local|s3 → the AudioStorage the server uses. */
export function createStorage(config: Pick<Config, 'storage' | 'publicBaseUrl'>): AudioStorage {
  const servedBaseUrl = `${config.publicBaseUrl}${MEDIA_ROUTE_PREFIX.replace(/\/$/, '')}`;
  const s = config.storage;
  if (s.kind === 's3') return new S3Storage({ ...s, servedBaseUrl });
  return new LocalDiskStorage(s.dir, servedBaseUrl);
}
