/** MIDI numbers for the keyboard strip in "Knows your voice": C3 to C6. */
const KEYS_FROM = 48;
const KEYS_TO = 84;
const REACH = { low: 57, high: 76 }; // A3–E5
const COMFORT = { low: 60, high: 72 }; // C4–C5
const BLACK = new Set([1, 3, 6, 8, 10]);

/*
 * A looping G-major phrase inside the comfortable band; each note lights its key in turn.
 * The `key-lit` keyframe in globals.css is shaped for exactly 16 steps (one step = 6.25% of the loop),
 * so keep MELODY at 16 notes or update the keyframe with it.
 */
const MELODY = [67, 71, 69, 67, 64, 66, 67, 62, 64, 67, 69, 72, 71, 69, 66, 62];
const STEP = 0.42; // seconds per note
const LOOP = MELODY.length * STEP;

function Lit({ midi }: { midi: number }) {
  return MELODY.map((m, i) =>
    m === midi ? (
      <span
        key={i}
        className="animate-key-lit pointer-events-none absolute inset-0 flex items-end justify-center rounded-[inherit] pb-2 opacity-0"
        style={{ animationDuration: `${LOOP}s`, animationDelay: `${(i * STEP).toFixed(2)}s` }}
      >
        <span className="absolute inset-0 rounded-[inherit] bg-[var(--sm-key-white)] opacity-35" />
        <span className="relative size-1.5 rounded-full bg-[var(--sm-key-white)] sm:size-2" />
      </span>
    ) : null,
  );
}

/** Three-octave strip (C3–C6) with the comfortable and reachable bands marked, playing a short melody on loop. */
export function RangeKeyboard() {
  const whites: number[] = [];
  for (let m = KEYS_FROM; m <= KEYS_TO; m++) if (!BLACK.has(m % 12)) whites.push(m);
  const blacks: { midi: number; left: number }[] = [];
  whites.forEach((m, i) => {
    if (m + 1 <= KEYS_TO && BLACK.has((m + 1) % 12)) blacks.push({ midi: m + 1, left: i + 1 });
  });
  const keyW = 100 / whites.length;
  const band = (m: number) => (m >= COMFORT.low && m <= COMFORT.high ? "comfort" : m >= REACH.low && m <= REACH.high ? "reach" : "none");
  const whiteBg = { comfort: "bg-[var(--sm-key-comfort-b)]", reach: "bg-[var(--sm-key-range)]", none: "bg-[var(--sm-key-white)]" };
  const blackBg = { comfort: "bg-[var(--sm-key-comfort-black)]", reach: "bg-[var(--sm-key-range-black)]", none: "bg-[var(--sm-key-black)]" };
  const names: Record<number, string> = { 48: "C3", 60: "C4", 72: "C5", 84: "C6" };

  return (
    <div className="motion-always" role="img" aria-label="Vocal range on a keyboard: comfortable C4 to C5, reachable A3 to E5">
      <div className="relative flex h-28 overflow-hidden rounded-lg border border-line-strong sm:h-36">
        {whites.map((m) => (
          <div key={m} className={`relative h-full flex-1 border-r border-line-strong last:border-r-0 ${whiteBg[band(m)]}`}>
            <Lit midi={m} />
          </div>
        ))}
        {blacks.map((b) => (
          <div
            key={b.midi}
            className={`absolute top-0 h-[58%] rounded-b-sm ${blackBg[band(b.midi)]}`}
            style={{ left: `${(b.left - 0.32) * keyW}%`, width: `${keyW * 0.64}%` }}
          >
            <Lit midi={b.midi} />
          </div>
        ))}
      </div>
      <div className="relative mt-2 h-4 font-mono text-[10px] text-faint tabular-nums sm:text-xs">
        {whites.map((m, i) =>
          names[m] ? (
            <span key={m} className="absolute -translate-x-1/2 first:translate-x-0 last:-translate-x-full" style={{ left: `${(i + 0.5) * keyW}%` }}>
              {names[m]}
            </span>
          ) : null,
        )}
      </div>
    </div>
  );
}
