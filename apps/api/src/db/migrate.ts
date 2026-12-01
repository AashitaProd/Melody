/**
 * Applies db/migrations/*.sql in name order, each once, inside a transaction.
 * CLI: src/db/migrate-cli.ts (`npm run db:migrate -w api`). The server also runs it on start.
 */
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import pg from 'pg';

const MIGRATIONS_DIR = join(import.meta.dirname, '..', '..', 'db', 'migrations');

export async function migrate(pool: pg.Pool, log: (msg: string) => void = console.log): Promise<string[]> {
  const client = await pool.connect();
  try {
    await client.query('create table if not exists schema_migrations (name text primary key, applied_at timestamptz not null default now())');
    const done = new Set((await client.query<{ name: string }>('select name from schema_migrations')).rows.map((r) => r.name));
    const applied: string[] = [];
    for (const name of readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith('.sql')).sort()) {
      if (done.has(name)) continue;
      await client.query('begin');
      try {
        await client.query(readFileSync(join(MIGRATIONS_DIR, name), 'utf8'));
        await client.query('insert into schema_migrations (name) values ($1)', [name]);
        await client.query('commit');
      } catch (err) {
        await client.query('rollback');
        throw new Error(`Migration ${name} failed: ${err instanceof Error ? err.message : err}`);
      }
      log(`[db] applied ${name}`);
      applied.push(name);
    }
    return applied;
  } finally {
    client.release();
  }
}
