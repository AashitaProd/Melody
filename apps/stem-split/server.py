"""
SongMate stem-split service: splits an ACE-Step song into backing + vocals with Demucs and
returns MP3s, optionally with the vocal gated per duet part.

Runs next to the ACE-Step API server on the GPU box (it reads the mix from ACE-Step over
localhost, so the large WAV never crosses the network) and needs only the Python standard
library plus torch, torchaudio, demucs, numpy, lameenc (a demucs dependency, so no ffmpeg) and pedalboard
(MP3 decoding and Rubber Band for /shift).

    POST /split  {"acestep_path": "<path= value of an ACE-Step /v1/audio URL>",
                  "gates": {"male": [Gate...], "female": [Gate...]} | null}
                 Gate = {"startMs", "endMs", "fadeInMs", "fadeOutMs"} (see apps/api/src/duet.ts)
        → {"id", "sampleRate", "durationMs",
           "tracks": {"full", "instrumental", "vocals"[, "male", "female"]: "/stems/<id>/<name>.mp3"}}
    GET  /stems/<id>/<name>.mp3   the track (kept for SPLIT_KEEP_S seconds)
    POST /shift?semitones=<-12..12>&tempo=<0.5..2>   body: an MP3 (or WAV) track
        → the track transposed and/or time-stretched (Rubber Band via pedalboard) as MP3.
          tempo is the playback speed: 0.9 makes the track 10% slower (and longer).
    GET  /health

Environment: SPLIT_HOST (0.0.0.0), SPLIT_PORT (8002), SPLIT_API_KEY (optional bearer key),
ACESTEP_URL (http://127.0.0.1:8001), ACESTEP_API_KEY, SPLIT_MODEL (htdemucs),
SPLIT_MP3_KBPS (192), SPLIT_OUT_DIR (./out), SPLIT_KEEP_S (3600),
SPLIT_SHIFT_HQ (0: Rubber Band's faster engine; 1: its finer one, about 3x slower).
"""

from __future__ import annotations

import io
import json
import math
import os
import re
import shutil
import struct
import threading
import time
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import lameenc
import numpy as np
import torch
from demucs.apply import apply_model
from demucs.pretrained import get_model
from julius import resample_frac
from pedalboard import time_stretch
from pedalboard.io import AudioFile

HOST = os.environ.get("SPLIT_HOST", "0.0.0.0")
PORT = int(os.environ.get("SPLIT_PORT", "8002"))
API_KEY = os.environ.get("SPLIT_API_KEY") or None
ACESTEP_URL = os.environ.get("ACESTEP_URL", "http://127.0.0.1:8001").rstrip("/")
ACESTEP_API_KEY = os.environ.get("ACESTEP_API_KEY") or None
MODEL_NAME = os.environ.get("SPLIT_MODEL", "htdemucs")
MP3_KBPS = int(os.environ.get("SPLIT_MP3_KBPS", "192"))
OUT_DIR = Path(os.environ.get("SPLIT_OUT_DIR", Path(__file__).with_name("out")))
KEEP_S = int(os.environ.get("SPLIT_KEEP_S", "3600"))
SHIFT_HQ = os.environ.get("SPLIT_SHIFT_HQ", "0") == "1"
MAX_BODY = 1 << 20
MAX_AUDIO_BODY = 64 << 20

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
MODEL = get_model(MODEL_NAME)
MODEL.eval()
SR: int = MODEL.samplerate
MODEL_LOCK = threading.Lock()
ID_RE = re.compile(r"^[0-9a-f]{32}$")
NAME_RE = re.compile(r"^(full|instrumental|vocals|male|female)\.mp3$")


# ---------- WAV ----------

def read_wav(data: bytes) -> tuple[np.ndarray, int]:
    """PCM 16/24/32-bit or float32/64 WAV (incl. WAVE_FORMAT_EXTENSIBLE) → (channels, samples) float32, rate."""
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError("not a WAV file")
    pos, fmt, body = 12, None, None
    while pos + 8 <= len(data):
        cid, size = data[pos:pos + 4], struct.unpack("<I", data[pos + 4:pos + 8])[0]
        chunk = data[pos + 8:pos + 8 + size]
        if cid == b"fmt ":
            fmt = chunk
        elif cid == b"data":
            body = chunk
        pos += 8 + size + (size & 1)
    if fmt is None or body is None:
        raise ValueError("WAV without fmt/data chunk")
    tag, channels, rate = struct.unpack("<HHI", fmt[:8])
    bits = struct.unpack("<H", fmt[14:16])[0]
    if tag == 0xFFFE and len(fmt) >= 26:
        tag = struct.unpack("<H", fmt[24:26])[0]
    if tag == 3 and bits in (32, 64):
        x = np.frombuffer(body[: len(body) - len(body) % (bits // 8)], dtype="<f4" if bits == 32 else "<f8").astype(np.float32)
    elif tag == 1 and bits == 16:
        x = np.frombuffer(body[: len(body) - len(body) % 2], dtype="<i2").astype(np.float32) / 32768.0
    elif tag == 1 and bits == 24:
        b = np.frombuffer(body[: len(body) - len(body) % 3], dtype=np.uint8).reshape(-1, 3).astype(np.int32)
        v = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16)
        x = (np.where(v >= 1 << 23, v - (1 << 24), v)).astype(np.float32) / float(1 << 23)
    elif tag == 1 and bits == 32:
        x = np.frombuffer(body[: len(body) - len(body) % 4], dtype="<i4").astype(np.float32) / float(1 << 31)
    else:
        raise ValueError(f"unsupported WAV format tag={tag} bits={bits}")
    x = x[: len(x) - len(x) % channels].reshape(-1, channels).T
    return np.ascontiguousarray(x), rate


def to_stereo(x: np.ndarray) -> np.ndarray:
    if x.shape[0] == 2:
        return x
    if x.shape[0] == 1:
        return np.repeat(x, 2, axis=0)
    return x[:2]


def mp3(x: np.ndarray, rate: int = 0) -> bytes:
    """(2, n) float → MP3 bytes (rate defaults to the model's)."""
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").T.tobytes()
    enc = lameenc.Encoder()
    enc.set_bit_rate(MP3_KBPS)
    enc.set_in_sample_rate(rate or SR)
    enc.set_channels(2)
    enc.set_quality(2)
    return bytes(enc.encode(pcm) + enc.flush())


# ---------- gating (mirrors gateGainAt in apps/api/src/duet.ts) ----------

def gate_gain(gates: list[dict], n: int) -> np.ndarray:
    g = np.zeros(n, dtype=np.float32)
    for gate in gates:
        s = max(0, int(round(float(gate["startMs"]) * SR / 1000)))
        e = min(n, int(round(float(gate["endMs"]) * SR / 1000)))
        if e <= s:
            continue
        g[s:e] = 1.0
        fi = min(e - s, int(round(float(gate.get("fadeInMs", 0)) * SR / 1000)))
        fo = min(e - s, int(round(float(gate.get("fadeOutMs", 0)) * SR / 1000)))
        if fi > 0:
            g[s:s + fi] = np.minimum(g[s:s + fi], np.arange(fi, dtype=np.float32) / fi)
        if fo > 0:
            g[e - fo:e] = np.minimum(g[e - fo:e], np.arange(fo, 0, -1, dtype=np.float32) / fo)
    return g


# ---------- split ----------

def fetch_acestep(path: str) -> bytes:
    url = f"{ACESTEP_URL}/v1/audio?path={urllib.parse.quote(path, safe='')}"
    req = urllib.request.Request(url, headers={"Authorization": f"Bearer {ACESTEP_API_KEY}"} if ACESTEP_API_KEY else {})
    with urllib.request.urlopen(req, timeout=120) as res:
        return res.read()


def split(wav_bytes: bytes, gates: dict | None) -> dict:
    x, rate = read_wav(wav_bytes)
    wav = torch.from_numpy(to_stereo(x))
    if rate != SR:
        wav = resample_frac(wav, rate, SR)
    with MODEL_LOCK, torch.no_grad():
        ref = wav.mean(0)
        mean, std = ref.mean(), ref.std() + 1e-8
        sources = apply_model(MODEL, ((wav - mean) / std)[None], device=DEVICE, split=True, overlap=0.25, progress=False)[0]
        sources = sources * std + mean
        if DEVICE == "cuda":
            torch.cuda.empty_cache()
    names = list(MODEL.sources)
    vocals = sources[names.index("vocals")].cpu().numpy()
    instrumental = sum(sources[i] for i, nm in enumerate(names) if nm != "vocals").cpu().numpy()
    full = wav.cpu().numpy()

    tracks = {"full": full, "instrumental": instrumental, "vocals": vocals}
    if gates:
        n = vocals.shape[1]
        for part in ("male", "female"):
            tracks[part] = vocals * gate_gain(gates.get(part) or [], n)[None]

    sid = uuid.uuid4().hex
    folder = OUT_DIR / sid
    folder.mkdir(parents=True, exist_ok=True)
    for name, data in tracks.items():
        (folder / f"{name}.mp3").write_bytes(mp3(data))
    return {
        "id": sid,
        "sampleRate": SR,
        "durationMs": round(vocals.shape[1] * 1000 / SR),
        "tracks": {name: f"/stems/{sid}/{name}.mp3" for name in tracks},
    }


# ---------- shift ----------

def shift(audio: bytes, semitones: float, tempo: float) -> bytes:
    """Transposes by `semitones` and plays at `tempo` × speed (pitch kept), as stereo MP3."""
    with AudioFile(io.BytesIO(audio)) as f:
        rate = int(f.samplerate)
        x = f.read(f.frames)
    x = to_stereo(np.asarray(x, dtype=np.float32))
    if semitones or tempo != 1:
        x = time_stretch(x, rate, stretch_factor=tempo, pitch_shift_in_semitones=semitones, high_quality=SHIFT_HQ)
    return mp3(np.asarray(x, dtype=np.float32), rate)


def shift_params(query: str) -> tuple[float, float]:
    q = urllib.parse.parse_qs(query)
    semitones = float(q.get("semitones", ["0"])[0])
    tempo = float(q.get("tempo", ["1"])[0])
    if not (math.isfinite(semitones) and -12 <= semitones <= 12):
        raise ValueError("semitones must be between -12 and 12")
    if not (math.isfinite(tempo) and 0.5 <= tempo <= 2):
        raise ValueError("tempo must be between 0.5 and 2")
    return semitones, tempo


def cleanup() -> None:
    if not OUT_DIR.exists():
        return
    cutoff = time.time() - KEEP_S
    for d in OUT_DIR.iterdir():
        if d.is_dir() and d.stat().st_mtime < cutoff:
            shutil.rmtree(d, ignore_errors=True)


# ---------- HTTP ----------

class Handler(BaseHTTPRequestHandler):
    server_version = "SongMateSplit/1"

    def _send(self, status: int, body: bytes, ctype: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _json(self, status: int, obj: dict) -> None:
        self._send(status, json.dumps(obj).encode(), "application/json")

    def _authorized(self) -> bool:
        if not API_KEY or self.headers.get("Authorization") == f"Bearer {API_KEY}":
            return True
        self._json(401, {"error": "unauthorized"})
        return False

    def do_GET(self) -> None:  # noqa: N802
        path = urllib.parse.urlparse(self.path).path
        if path == "/health":
            return self._json(200, {"status": "ok", "model": MODEL_NAME, "device": DEVICE, "sampleRate": SR})
        if not self._authorized():
            return
        parts = path.strip("/").split("/")
        if len(parts) == 3 and parts[0] == "stems" and ID_RE.match(parts[1]) and NAME_RE.match(parts[2]):
            f = OUT_DIR / parts[1] / parts[2]
            if f.is_file():
                return self._send(200, f.read_bytes(), "audio/mpeg")
        self._json(404, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802
        url = urllib.parse.urlparse(self.path)
        if url.path == "/shift":
            return self._shift(url.query)
        if url.path != "/split":
            return self._json(404, {"error": "not found"})
        if not self._authorized():
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
            if length <= 0 or length > MAX_BODY:
                return self._json(400, {"error": "expected a JSON body"})
            req = json.loads(self.rfile.read(length))
            src = req.get("acestep_path")
            if not isinstance(src, str) or not src:
                return self._json(400, {"error": "acestep_path is required"})
            gates = req.get("gates")
            if gates is not None and not isinstance(gates, dict):
                return self._json(400, {"error": "gates must be an object"})
            cleanup()
            started = time.time()
            result = split(fetch_acestep(src), gates)
            result["splitMs"] = round((time.time() - started) * 1000)
            self._json(200, result)
        except Exception as e:  # report, keep serving
            self._json(500, {"error": f"{type(e).__name__}: {e}"})

    def _shift(self, query: str) -> None:
        if not self._authorized():
            return
        try:
            semitones, tempo = shift_params(query)
        except ValueError as e:
            return self._json(400, {"error": str(e)})
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > MAX_AUDIO_BODY:
            return self._json(400, {"error": "expected an audio body (up to 64 MB)"})
        try:
            started = time.time()
            out = shift(self.rfile.read(length), semitones, tempo)
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Content-Length", str(len(out)))
            self.send_header("X-Shift-Ms", str(round((time.time() - started) * 1000)))
            self.end_headers()
            self.wfile.write(out)
        except Exception as e:  # undecodable input etc.; keep serving
            self._json(500, {"error": f"{type(e).__name__}: {e}"})

    def log_message(self, fmt: str, *args) -> None:
        print(f"{time.strftime('%H:%M:%S')} {self.address_string()} {fmt % args}", flush=True)


if __name__ == "__main__":
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    print(f"stem-split: {MODEL_NAME} on {DEVICE}, {SR} Hz, http://{HOST}:{PORT} (ACE-Step {ACESTEP_URL})", flush=True)
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
