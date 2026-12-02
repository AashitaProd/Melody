"use client";

import { useCallback, useEffect, useRef } from "react";
import type { PitchFrame } from "@/lib/audio/mic";
import { useMicPitch } from "@/lib/audio/useMicPitch";

/**
 * `useMicPitch` that can be closed, or left, while the browser is still asking for permission: a mic that
 * opens after that is released straight away.
 */
export function useVoiceMic(onFrame: (f: PitchFrame) => void) {
  const mic = useMicPitch(onFrame);
  const { start, stop } = mic;
  const wanted = useRef(false);
  const opening = useRef<Promise<boolean> | null>(null);

  /** True once the mic is live and still wanted. */
  const open = useCallback(async (): Promise<boolean> => {
    wanted.current = true;
    opening.current ??= start().finally(() => {
      opening.current = null;
    });
    const ok = await opening.current;
    if (!wanted.current) {
      stop();
      return false;
    }
    return ok;
  }, [start, stop]);

  const close = useCallback(() => {
    wanted.current = false;
    // While opening, `open` above does it: stopping now would lose track of the stream.
    if (!opening.current) stop();
  }, [stop]);

  useEffect(
    () => () => {
      wanted.current = false;
    },
    [],
  );

  return { ...mic, open, close };
}
