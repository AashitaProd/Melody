import { useLayoutEffect, type RefObject } from "react";

/** Pauses a sound when its page is left: Next keeps left pages alive, hidden, and their sound would go on. */
export function useStopSound(audio: RefObject<HTMLAudioElement | null>) {
  useLayoutEffect(() => {
    const el = audio.current;
    return () => el?.pause();
  }, [audio]);
}
