import { midiToName } from "@songmate/shared";

const BLACK = new Set([1, 3, 6, 8, 10]);

/**
 * Piano strip highlighting a vocal range. `low`/`high` = full range,
 * `comfortLow`/`comfortHigh` = stronger inner band, `current` = the note being sung.
 */
export function PianoRange({
  low,
  high,
  comfortLow,
  comfortHigh,
  current,
  from = 36,
  to = 84,
  height = 96,
  showLabels = true,
}: {
  low?: number | null;
  high?: number | null;
  comfortLow?: number;
  comfortHigh?: number;
  current?: number | null;
  from?: number;
  to?: number;
  height?: number;
  showLabels?: boolean;
}) {
  const whites: number[] = [];
  for (let m = from; m <= to; m++) if (!BLACK.has(m % 12)) whites.push(m);
  const W = 20;
  const width = whites.length * W;
  const keyH = showLabels ? height - 18 : height;
  const inRange = (m: number) => low != null && high != null && m >= low && m <= high;
  const inComfort = (m: number) => comfortLow != null && comfortHigh != null && m >= comfortLow && m <= comfortHigh;
  const cur = current != null ? Math.round(current) : null;
  const whiteX = new Map(whites.map((m, i) => [m, i * W]));

  const fillFor = (m: number, black: boolean) => {
    if (cur === m) return "var(--sm-success)";
    if (inComfort(m)) return black ? "var(--sm-key-comfort-black)" : "var(--sm-key-comfort-b)";
    if (inRange(m)) return black ? "var(--sm-key-range-black)" : "var(--sm-key-range)";
    return black ? "var(--sm-key-black)" : "var(--sm-key-white)";
  };

  return (
    <svg viewBox={`0 0 ${width} ${height}`} className="h-auto w-full" role="img" aria-label={low != null && high != null ? `Range ${midiToName(low)} to ${midiToName(high)}` : "Piano"}>
      {whites.map((m, i) => (
        <g key={m}>
          <rect x={i * W + 0.5} y={0} width={W - 1} height={keyH} rx={3} style={{ fill: fillFor(m, false) }} className="stroke-line" strokeWidth={0.75} />
          {showLabels && m % 12 === 0 && (
            <text x={i * W + W / 2} y={height - 4} textAnchor="middle" fontSize={10} className="fill-faint font-mono">
              {midiToName(m)}
            </text>
          )}
        </g>
      ))}
      {Array.from({ length: to - from + 1 }, (_, k) => from + k)
        .filter((m) => BLACK.has(m % 12))
        .map((m) => {
          const left = whiteX.get(m - 1);
          if (left == null) return null;
          return <rect key={m} x={left + W * 0.65} y={0} width={W * 0.7} height={keyH * 0.6} rx={2} style={{ fill: fillFor(m, true) }} />;
        })}
    </svg>
  );
}
