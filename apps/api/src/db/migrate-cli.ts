/** `npm run db:migrate -w api`: applies pending migrations to DATABASE_URL (apps/api/.env or env). */
import pg from 'pg';
import { migrate } from './migrate.ts';

try {
  process.loadEnvFile('.env');
} catch {
  // no .env
}
if (!process.env.DATABASE_URL) {
  console.error('DATABASE_URL is not set.');
  process.exit(1);
}
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL });
try {
  const applied = await migrate(pool);
  if (!applied.length) console.log('[db] up to date');
} finally {
  await pool.end();
}
