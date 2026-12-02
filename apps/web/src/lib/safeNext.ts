const BASE = "http://same.site";

/** `?next=` reduced to a path on this site, so it can't send people to another one. */
export function safeNext(next?: string): string {
  if (!next?.startsWith("/")) return "/app";
  let u: URL;
  try {
    // Read the way browsers do: "/\\evil.com" and "/<tab>/evil.com" are other sites.
    u = new URL(next, BASE);
  } catch {
    return "/app";
  }
  const path = `${u.pathname}${u.search}${u.hash}`;
  return u.origin === BASE && !path.startsWith("//") ? path : "/app";
}
