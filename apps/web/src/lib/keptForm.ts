/**
 * The unfinished song of the Create form, kept in this tab so it survives a reload. It belongs to
 * whoever typed it, so lib/data drops it when the account changes, whatever page is open.
 */
const KEY = "songmate:web:create:v1";
const listeners = new Set<() => void>();
let drops = 0;

/** `null` forgets it. */
export function writeKeptForm(value: unknown) {
  try {
    if (value) sessionStorage.setItem(KEY, JSON.stringify(value));
    else sessionStorage.removeItem(KEY);
  } catch {
    // Storage full or blocked: the form still survives visiting other pages.
  }
}

export function readKeptForm(): unknown {
  try {
    return JSON.parse(sessionStorage.getItem(KEY) ?? "null");
  } catch {
    return null;
  }
}

/** The account changed: forget the form here and on any open Create page. */
export function dropKeptForm() {
  writeKeptForm(null);
  drops++;
  for (const l of listeners) l();
}

export function onKeptFormDropped(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** How often the form was dropped, for useSyncExternalStore. */
export const keptFormDrops = () => drops;
