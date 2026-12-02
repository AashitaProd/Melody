/** `npm run db:migrate -w api`: applies pending migrations to DATABASE_URL (apps/api/.env or env). */
import pg from 'pg';
import { migrate } from './migrate.ts';

try {
  process.loadEnvFile('.env');
} catch {
  // no .env
}
// Neon: schema changes go over the direct connection, not the pooler.
const databaseUrl = process.env.DATABASE_URL_UNPOOLED || process.env.DATABASE_URL || process.env.POSTGRES_URL;
if (!databaseUrl) {
  // Builds before a database is connected still succeed; the API answers 503 until one is.
  if (process.argv.includes('--if-configured')) {
    console.log('[db] no DATABASE_URL: skipping migrations');
    process.exit(0);
  }
  console.error('DATABASE_URL is not set.');
  process.exit(1);
}
const pool = new pg.Pool({ connectionString: databaseUrl });
try {
  const applied = await migrate(pool);
  if (!applied.length) console.log('[db] up to date');
} finally {
  await pool.end();
}
