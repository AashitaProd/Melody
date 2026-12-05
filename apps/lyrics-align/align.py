"""
Times lyric lines against a sung vocal (forced alignment with torchaudio's MMS_FA model).

Used for catalog songs whose words are known but have no line times. One run per song:

    align.py <audio> [--ffmpeg PATH]     stdin: {"candidates": [["line", ...], ...]}
        stdout: {"results": [{"score": 0..1, "lines": [{"startMs", "endMs", "score", "words"?} | null, ...]} | null, ...]}

One result per candidate text, in order; null when that text can't be fitted to the audio at all.
A line is null when it has no letters to match. `score` is how sure the model is (about 0.5 and up
for words that are really sung; near 0 for words that are not there). Any script works: other
scripts are romanised with uroman first, word by word.

`words` is [{"startMs", "endMs"}, ...] with one entry per word of the line as sent (Python
`text.split()`), in order and inside the line. A word starts at its first letter and lasts until the
next word starts (or its last letter, when the next starts much later). A word with no letters
("-", "...") takes no time, at the end of the word before it.

    align.py --self-test     checks the word times on a made-up recording (no model needed).

The model is CC-BY-NC 4.0 (non-commercial): private testing only, like the YouTube import.
"""

from __future__ import annotations

import contextlib
import json
import re
import subprocess
import sys
import unicodedata

import numpy as np
import torch
import torchaudio
import torchaudio.functional as F

RATE = 16000
HOP = 320  # one model frame: 20 ms
HOP_MS = 20
CHUNK = 30 * RATE
CONTEXT = 2 * RATE  # heard on both sides of a chunk, then dropped
STAR = "*"  # matches anything: unsung parts, ad-libs, music left in the vocal


def load_audio(path: str, ffmpeg: str) -> np.ndarray:
    cmd = [ffmpeg, "-nostdin", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, dtype="<f4").copy()


def emissions(model: torch.nn.Module, x: np.ndarray, device: str) -> torch.Tensor:
    out = []
    with torch.inference_mode():
        for start in range(0, len(x), CHUNK):
            size = min(CHUNK, len(x) - start)
            a = max(0, start - CONTEXT)
            seg = x[a : start + size + CONTEXT]
            if size < HOP * 2 or len(seg) < RATE // 10:
                break
            em, _ = model(torch.from_numpy(seg)[None].to(device))
            skip = (start - a) // HOP
            out.append(em[0, skip : skip + size // HOP].cpu())
    if not out:
        raise ValueError("the audio is empty")
    return torch.cat(out)


# A word whose next one starts within this lasts until it does (sung on); later, it ends with its last letter.
LEGATO_MS = 1500


def romanise(words: list[str]) -> list[str]:
    """Each word in Latin letters; one at a time, so every romanised word maps back to its own word."""
    if all(ord(c) < 0x250 for w in words for c in w):
        return words
    import uroman

    u = uroman.Uroman()
    return [w if all(ord(c) < 0x250 for c in w) else u.romanize_string(w) for w in words]


def letters(text: str) -> str:
    plain = "".join(c for c in unicodedata.normalize("NFKD", text.lower()) if not unicodedata.combining(c))
    return re.sub(r"[^a-z']", "", plain)


def word_times(starts: list[int | None], ends: list[int | None]) -> list[dict] | None:
    """Times for every word of a line from its letters' times (None for a word with no letters)."""
    if not any(s is not None for s in starts):
        return None
    out: list[dict] = []
    for j, (a, b) in enumerate(zip(starts, ends)):
        if a is None:
            # No letters: no time of its own, where the word before it ended (or the next one starts).
            at = out[-1]["endMs"] if out else next(s for s in starts if s is not None)
            out.append({"startMs": at, "endMs": at})
            continue
        if out and out[-1]["endMs"] > a:
            out[-1]["endMs"] = a
        nxt = next((s for s in starts[j + 1 :] if s is not None), None)
        end = nxt if nxt is not None and nxt - b <= LEGATO_MS else b
        out.append({"startMs": a, "endMs": max(a, end)})
    return out


def align(em: torch.Tensor, vocab: dict[str, int], lines: list[str]) -> dict | None:
    split = [line.split() for line in lines]
    roman = romanise([w for ws in split for w in ws])
    tokens, owner, word = [vocab[STAR]], [-1], [-1]
    k = 0
    for i, ws in enumerate(split):
        for j in range(len(ws)):
            for c in letters(roman[k]):
                if c in vocab:
                    tokens.append(vocab[c])
                    owner.append(i)
                    word.append(j)
            k += 1
        tokens.append(vocab[STAR])
        owner.append(-1)
        word.append(-1)
    # CTC needs a frame per letter, and a blank between doubled letters.
    doubled = sum(1 for a, b in zip(tokens, tokens[1:]) if a == b)
    if len(tokens) + doubled > len(em):
        return None
    path, scores = F.forced_align(em[None], torch.tensor([tokens], dtype=torch.int32), blank=0)
    spans = F.merge_tokens(path[0], scores[0].exp())
    if len(spans) != len(tokens):
        return None
    out: list[dict | None] = []
    for i in range(len(lines)):
        own = [s for s, o in zip(spans, owner) if o == i]
        if not own:
            out.append(None)
            continue
        frames = sum(s.end - s.start for s in own)
        line = {
            "startMs": own[0].start * HOP_MS,
            "endMs": own[-1].end * HOP_MS,
            "score": round(sum(s.score * (s.end - s.start) for s in own) / frames, 3),
        }
        starts: list[int | None] = [None] * len(split[i])
        ends: list[int | None] = [None] * len(split[i])
        for s, o, j in zip(spans, owner, word):
            if o == i:
                starts[j] = s.start * HOP_MS if starts[j] is None else starts[j]
                ends[j] = s.end * HOP_MS
        words = word_times(starts, ends)
        if words:
            line["words"] = words
        out.append(line)
    known = [line["score"] for line in out if line]
    return {"score": round(float(np.median(known)), 3) if known else 0.0, "lines": out}


def self_test() -> None:
    """Word times on a made-up recording where each letter is heard for 5 frames, with silence between words."""
    vocab = torchaudio.pipelines.MMS_FA.get_dict(star=STAR)
    lines = ["हज़ारों रंग - के", "tum ... tum hi ho"]
    split = [line.split() for line in lines]
    roman = romanise([w for ws in split for w in ws])
    heard: list[int] = [0] * 10
    k = 0
    for ws in split:
        for _ in ws:
            for c in letters(roman[k]):
                heard += [vocab[c]] * 5
            heard += [0] * 10
            k += 1
    em = torch.full((len(heard), len(vocab)), -20.0)
    for t, tok in enumerate(heard):
        em[t, tok] = 0.0
    res = align(torch.log_softmax(em, dim=-1), vocab, lines)
    assert res is not None
    for ws, line in zip(split, res["lines"]):
        words = line["words"]
        assert len(words) == len(ws), (ws, words)
        times = [t for w in words for t in (w["startMs"], w["endMs"])]
        assert times == sorted(times), words
        assert line["startMs"] <= words[0]["startMs"] and words[-1]["endMs"] <= line["endMs"], (line, words)
    hindi, latin = res["lines"]
    # "-" takes no time, after "रंग"; "..." likewise after the first "tum".
    assert hindi["words"][2]["startMs"] == hindi["words"][2]["endMs"] == hindi["words"][1]["endMs"]
    assert latin["words"][1]["startMs"] == latin["words"][1]["endMs"]
    # Repeated words keep their own times.
    assert latin["words"][0]["startMs"] < latin["words"][2]["startMs"]
    # The first letter of "हज़ारों" (hazaarom) is heard from frame 10 (the leading star takes one frame of it).
    assert abs(hindi["words"][0]["startMs"] - 10 * HOP_MS) <= HOP_MS, hindi["words"][0]
    print("ok")


def main() -> None:
    if "--self-test" in sys.argv:
        self_test()
        return
    audio = sys.argv[1]
    ffmpeg = sys.argv[sys.argv.index("--ffmpeg") + 1] if "--ffmpeg" in sys.argv else "ffmpeg"
    candidates = json.load(sys.stdin)["candidates"]
    x = load_audio(audio, ffmpeg)
    bundle = torchaudio.pipelines.MMS_FA
    device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    # The first run announces the model download on stdout, which is for the answer only.
    with contextlib.redirect_stdout(sys.stderr):
        model = bundle.get_model(with_star=True, dl_kwargs={"progress": False}).eval().to(device)
    em = emissions(model, x, device)
    vocab = bundle.get_dict(star=STAR)
    json.dump({"results": [align(em, vocab, lines) for lines in candidates]}, sys.stdout)


if __name__ == "__main__":
    main()
