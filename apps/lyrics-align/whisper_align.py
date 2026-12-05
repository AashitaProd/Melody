"""
Times the known lines of a generated song against its vocal (Whisper large-v3 + stable-ts).

    whisper_align.py <audio> --language hi     stdin: {"lines": ["line", ...]}
        stdout: {"lines": [{"startMs", "endMs", "score", "words": [{"startMs", "endMs", "p"}, ...]}, ...],
                 "words": [{"text", "startMs", "endMs"}, ...]}

One entry per line, in order. `score` (0..1) is the mean probability Whisper gives the line's words
at that place. A line's `words` are its own words (split on spaces) where Whisper places them, with
the probability `p` of each; left out when they can't be lined up with the line's text. Whisper always places every line, also one that is not sung: the caller decides from
the score and the length which to believe (apps/api/src/music/timing.ts). `words` is what Whisper hears
without being told the lines, to find the ones that are skipped; empty when that fails, and then
`heardError` says why (the API logs it).

Whisper large-v3, faster-whisper and stable-ts are MIT, so this may be used commercially (unlike
align.py's model).
"""

from __future__ import annotations

import argparse
import contextlib
import json
import sys

import stable_whisper


def heard_words(model, audio: str, language: str) -> tuple[list[dict], str | None]:
    """What Whisper hears unprompted, and why not when it can't.

    The audio is decoded with ffmpeg (as stable-ts does for the alignment) and handed over as samples:
    faster-whisper's own decoding uses PyAV, and PyAV 19 dropped an argument it passes, so on a server
    with PyAV 19 every song came back with no words heard."""
    try:
        from whisper.audio import load_audio

        segments, _ = model.transcribe_original(load_audio(audio), language=language, word_timestamps=True, condition_on_previous_text=False)
        words = [{"text": w.word.strip(), "startMs": round(w.start * 1000), "endMs": round(w.end * 1000)} for s in segments for w in s.words or []]
        return words, None
    except Exception as err:  # the lines alone are still worth having
        print(f"could not write down the words: {err}", file=sys.stderr)
        return [], f"{type(err).__name__}: {err}"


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
        heard, heard_error = heard_words(model, opts.audio, opts.language)
    segments = result.segments if result else []
    if len(segments) != len(lines):
        raise SystemExit(f"{len(segments)} lines came back for {len(lines)}")
    out = []
    for text, segment in zip(lines, segments):
        words = segment.words
        line = {
            "startMs": round(segment.start * 1000),
            "endMs": round(segment.end * 1000),
            "score": round(sum(w.probability or 0 for w in words) / max(1, len(words)), 3),
        }
        timed = line_words(text, words)
        if timed:
            line["words"] = timed
        out.append(line)
    answer = {"lines": out, "words": heard}
    if heard_error:
        answer["heardError"] = heard_error
    json.dump(answer, sys.stdout)


def line_words(text: str, words) -> list[dict] | None:
    """Where each word of the line (split on spaces, as the app splits it) is, with how sure Whisper is.

    stable-ts may split a line differently from the spaces; then each of our words takes the first of
    its pieces that starts inside it, and the end of the last. None when the letters don't line up."""
    ours = text.split()
    pieces = [(w.word.strip(), w.start, w.end, w.probability or 0) for w in words if w.word.strip()]
    if len(pieces) == len(ours):
        return [{"startMs": round(s * 1000), "endMs": round(e * 1000), "p": round(p, 2)} for _, s, e, p in pieces]
    if "".join(ours) != "".join(p[0] for p in pieces):
        return None
    out, at, k = [], 0, 0
    for word in ours:
        end = at + len(word)
        mine = []
        while k < len(pieces) and at < end:
            mine.append(pieces[k])
            at += len(pieces[k][0])
            k += 1
        if not mine or at != end:
            return None
        out.append({"startMs": round(mine[0][1] * 1000), "endMs": round(mine[-1][2] * 1000), "p": round(min(m[3] for m in mine), 2)})
    return out


if __name__ == "__main__":
    main()
