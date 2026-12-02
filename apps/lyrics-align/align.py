"""
Times lyric lines against a sung vocal (forced alignment with torchaudio's MMS_FA model).

Used for catalog songs whose words are known but have no line times. One run per song:

    align.py <audio> [--ffmpeg PATH]     stdin: {"candidates": [["line", ...], ...]}
        stdout: {"results": [{"score": 0..1, "lines": [{"startMs", "endMs", "score"} | null, ...]} | null, ...]}

One result per candidate text, in order; null when that text can't be fitted to the audio at all.
A line is null when it has no letters to match. `score` is how sure the model is (about 0.5 and up
for words that are really sung; near 0 for words that are not there). Any script works: other
scripts are romanised with uroman first.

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


def romanise(lines: list[str]) -> list[str]:
    if all(ord(c) < 0x250 for line in lines for c in line):
        return lines
    import uroman

    u = uroman.Uroman()
    return [u.romanize_string(line) for line in lines]


def letters(text: str) -> str:
    plain = "".join(c for c in unicodedata.normalize("NFKD", text.lower()) if not unicodedata.combining(c))
    return re.sub(r"[^a-z']", "", plain)


def align(em: torch.Tensor, vocab: dict[str, int], lines: list[str]) -> dict | None:
    tokens, owner = [vocab[STAR]], [-1]
    for i, line in enumerate(romanise(lines)):
        for c in letters(line):
            if c in vocab:
                tokens.append(vocab[c])
                owner.append(i)
        tokens.append(vocab[STAR])
        owner.append(-1)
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
        out.append({
            "startMs": own[0].start * HOP_MS,
            "endMs": own[-1].end * HOP_MS,
            "score": round(sum(s.score * (s.end - s.start) for s in own) / frames, 3),
        })
    known = [line["score"] for line in out if line]
    return {"score": round(float(np.median(known)), 3) if known else 0.0, "lines": out}


def main() -> None:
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
