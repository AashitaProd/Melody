/** The SongMate API (apps/api) on the website's own address. Needs DATABASE_URL (or POSTGRES_URL). */
import { after, connection } from "next/server";
import { createServerlessApp } from "api/src/serverless.ts";

let app: ReturnType<typeof createServerlessApp> | undefined;

async function handle(request: Request): Promise<Response> {
  await connection();
  const databaseUrl = process.env.DATABASE_URL || process.env.POSTGRES_URL;
  if (!databaseUrl) {
    return Response.json({ error: { code: "no_database", message: "SongMate is still being set up. Please try again later." } }, { status: 503 });
  }
  const host = process.env.VERCEL_ENV === "production" ? process.env.VERCEL_PROJECT_PRODUCTION_URL : process.env.VERCEL_URL;
  app ??= createServerlessApp({
    databaseUrl,
    publicBaseUrl: host ? `https://${host}` : new URL(request.url).origin,
    background: (work) => after(() => work),
  });
  // A plain Request: Next hands over a wrapped one that Hono can't copy (it does when a body has no Content-Length, as on Vercel).
  const init: RequestInit & { duplex: "half" } = { method: request.method, headers: request.headers, body: request.body, signal: request.signal, duplex: "half" };
  return app.fetch(new Request(request.url, init));
}

export { handle as GET, handle as POST, handle as PUT, handle as PATCH, handle as DELETE, handle as OPTIONS };
