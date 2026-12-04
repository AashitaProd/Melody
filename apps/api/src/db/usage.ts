import type pg from 'pg';

/** Adds `amount` to a counter that starts over `windowMs` after its first use. Returns the new count. */
export async function countUse(db: pg.Pool | pg.PoolClient, key: string, amount: number, windowMs: number): Promise<number> {
  const { rows } = await db.query(
    `insert into usage_counters as u (key, used, expires_at) values ($1, $2, now() + $3 * interval '1 millisecond')
     on conflict (key) do update set
       used = case when u.expires_at <= now() then excluded.used else u.used + excluded.used end,
       expires_at = case when u.expires_at <= now() then excluded.expires_at else u.expires_at end
     returning used`,
    [key, amount, windowMs],
  );
  return Number(rows[0].used);
}
