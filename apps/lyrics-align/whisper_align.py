"""
Times the known lines of a generated song against its vocal (Whisper large-v3 + stable-ts).

    whisper_align.py <audio> --language hi     stdin: {"lines": ["line", ...]}
        stdout: {"lines": [{"startMs", "endMs", "score"}, ...], "words": [{"text", "startMs", "endMs"}, ...]}

One entry per line, in order. `score` (0..1) is the mean probability Whisper gives the line's words
at that place. Whisper always places every line, also one that is not sung: the caller decides from
the score and the length which to believe (apps/api/src/music/timing.ts). `words` is what Whisper hears
without being told the lines, to find the ones that are skipped; empty when that fails.

Whisper large-v3, faster-whisper and stable-ts are MIT, so this may be used commercially (unlike
align.py's model).
"""

from __future__ import annotations

import argparse
import contextlib
import json
import sys

import stable_whisper


def heard_words(model, audio: str, language: str) -> list[dict]:
    try:
        segments, _ = model.transcribe_original(audio, language=language, word_timestamps=True, condition_on_previous_text=False)
        return [{"text": w.word.strip(), "startMs": round(w.start * 1000), "endMs": round(w.end * 1000)} for s in segments for w in s.words or []]
    except Exception as err:  # the lines alone are still worth having
        print(f"could not write down the words: {err}", file=sys.stderr)
        return []


def main() -> None:
    args = argparse.ArgumentParser()
    args.add_argument("audio")
    args.add_argument("--language", required=True)
    args.add_argument("--model", default="large-v3")
    opts = args.parse_args()
    lines = [" ".join(line.split()) for line in json.load(sys.stdin)["lines"]]
    if not lines or not all(lines):
        raise SystemExit("every line needs words")
    # Progress bars and notices go to stderr: stdout is for the answer only.
    with contextlib.redirect_stdout(sys.stderr):
        model = stable_whisper.load_faster_whisper(opts.model, device="cpu", compute_type="int8")
        result = model.align(opts.audio, "\n".join(lines), language=opts.language, original_split=True, verbose=None)
        heard = heard_words(model, opts.audio, opts.language)
    segments = result.segments if result else []
    if len(segments) != len(lines):
        raise SystemExit(f"{len(segments)} lines came back for {len(lines)}")
    out = []
    for segment in segments:
        words = segment.words
        out.append({
            "startMs": round(segment.start * 1000),
            "endMs": round(segment.end * 1000),
            "score": round(sum(w.probability or 0 for w in words) / max(1, len(words)), 3),
        })
    json.dump({"lines": out, "words": heard}, sys.stdout)


if __name__ == "__main__":
    main()
