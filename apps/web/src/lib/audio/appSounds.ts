"use client";

/**
 * Every sound the app plays, so the mic can hear only the person: while something listens
 * (speaking an idea), nothing plays. `<audio>` and `<video>` elements are found in the page (also
 * on pages Next keeps alive, hidden); Web Audio players register a stop with `onSilence`.
 */
const stoppers = new Set<() => void>();
let holds = 0;

/** `stop` runs whenever the app's sounds are silenced. Returns the unregister. */
export function onSilence(stop: () => void): () => void {
  stoppers.add(stop);
  return () => stoppers.delete(stop);
}

/** Pauses every sound playing now. Nothing starts again by itself. */
export function silenceAppSounds() {
  if (typeof document === "undefined") return;
  document.querySelectorAll<HTMLMediaElement>("audio, video").forEach((el) => {
    if (!el.paused) el.pause();
  });
  for (const stop of [...stoppers]) {
    try {
      stop();
    } catch {
      // one broken player must not keep the others playing
    }
  }
}

/** A sound started while held (`play` doesn't bubble, so this listens on the way down). */
function blockPlay(e: Event) {
  const el = e.target;
  if (el instanceof HTMLMediaElement) el.pause();
}

/** Silences the app's sounds and keeps `<audio>`/`<video>` from starting until the returned release runs. */
export function holdAppSounds(): () => void {
  silenceAppSounds();
  if (typeof document === "undefined") return () => {};
  if (holds++ === 0) document.addEventListener("play", blockPlay, true);
  let released = false;
  return () => {
    if (released) return;
    released = true;
    if (--holds === 0) document.removeEventListener("play", blockPlay, true);
  };
}
