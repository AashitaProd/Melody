"""
SongMate Seed-VC worker: keeps the Seed-VC singing model (f0-conditioned, 44.1 kHz, BigVGAN
vocoder) loaded on the GPU and converts a vocal stem to the voice of a short reference clip.

It runs in its own venv inside a checkout of https://github.com/Plachtaa/seed-vc (it imports
the checkout's `modules` package), listens on localhost only and is started and supervised by
server.py, which owns the public /convert endpoint. The conversion follows Seed-VC's
inference.py (30 s context window, chunks cross-faded), with one change: the melody is moved
by whole semitones (by default whole octaves), never by the fractional amount Seed-VC's
auto_f0_adjust uses, so the converted vocal stays in key with the song's instrumental.

    POST /convert {"source": "<audio file>", "reference": "<audio file>", "output": "<wav path>",
                   "semitones": int | null}
        semitones null/absent: automatic (the octave that best fits the reference voice);
        otherwise the melody is moved by exactly that many semitones.
        → {"sampleRate", "durationMs", "semitones", "sourceHz", "referenceHz", "convertMs"}
          and a mono 44.1 kHz float WAV at "output", as long as the source.
    GET  /health → {"status": "ok", "device", "steps"}

Environment: SEEDVC_HOST (127.0.0.1), SEEDVC_PORT (8003), SEEDVC_STEPS (30 diffusion steps),
SEEDVC_CFG (0.7), SEEDVC_FP16 (1), SEEDVC_REF_S (20: seconds of the reference used).
"""

from __future__ import annotations

import json
import math
import os
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
os.chdir(HERE)  # Seed-VC's hf_utils downloads into ./checkpoints
sys.path.insert(0, str(HERE))
os.environ.setdefault("HF_HUB_CACHE", str(HERE / "checkpoints" / "hf_cache"))

import warnings  # noqa: E402

warnings.simplefilter("ignore")

import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402
import torch  # noqa: E402
import torchaudio  # noqa: E402
import yaml  # noqa: E402

from hf_utils import load_custom_model_from_hf  # noqa: E402
from modules.commons import build_model, load_checkpoint, recursive_munch  # noqa: E402

HOST = os.environ.get("SEEDVC_HOST", "127.0.0.1")
PORT = int(os.environ.get("SEEDVC_PORT", "8003"))
STEPS = int(os.environ.get("SEEDVC_STEPS", "30"))
CFG_RATE = float(os.environ.get("SEEDVC_CFG", "0.7"))
FP16 = os.environ.get("SEEDVC_FP16", "1") == "1"
REF_S = float(os.environ.get("SEEDVC_REF_S", "20"))

DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
SR = 44100
HOP = 512
MAX_CONTEXT = SR // HOP * 30  # frames the DiT sees at once (reference + source chunk)
OVERLAP_FRAMES = 16
OVERLAP_WAVE = OVERLAP_FRAMES * HOP


# ---------- models (as in Seed-VC's inference.py, f0-conditioned branch) ----------

def load_models():
    dit_path, cfg_path = load_custom_model_from_hf(
        "Plachta/Seed-VC",
        "DiT_seed_v2_uvit_whisper_base_f0_44k_bigvgan_pruned_ft_ema_v2.pth",
        "config_dit_mel_seed_uvit_whisper_base_f0_44k.yml",
    )
    config = yaml.safe_load(open(cfg_path, "r"))
    params = recursive_munch(config["model_params"])
    params.dit_type = "DiT"
    model = build_model(params, stage="DiT")
    model, _, _, _ = load_checkpoint(model, None, dit_path, load_only_params=True, ignore_modules=[], is_distributed=False)
    for key in model:
        model[key].eval()
        model[key].to(DEVICE)
    model.cfm.estimator.setup_caches(max_batch_size=1, max_seq_length=8192)

    from modules.rmvpe import RMVPE

    rmvpe = RMVPE(load_custom_model_from_hf("lj1995/VoiceConversionWebUI", "rmvpe.pt", None), is_half=False, device=DEVICE)

    from modules.campplus.DTDNN import CAMPPlus

    campplus = CAMPPlus(feat_dim=80, embedding_size=192)
    campplus.load_state_dict(torch.load(load_custom_model_from_hf("funasr/campplus", "campplus_cn_common.bin", None), map_location="cpu"))
    campplus.eval().to(DEVICE)

    from modules.bigvgan import bigvgan

    vocoder = bigvgan.BigVGAN.from_pretrained(params.vocoder.name, use_cuda_kernel=False)
    vocoder.remove_weight_norm()
    vocoder = vocoder.eval().to(DEVICE)

    from transformers import AutoFeatureExtractor, WhisperModel

    whisper = WhisperModel.from_pretrained(params.speech_tokenizer.name, torch_dtype=torch.float16).to(DEVICE)
    del whisper.decoder
    extractor = AutoFeatureExtractor.from_pretrained(params.speech_tokenizer.name)

    spect = config["preprocess_params"]["spect_params"]
    from modules.audio import mel_spectrogram

    mel_args = {
        "n_fft": spect["n_fft"], "win_size": spect["win_length"], "hop_size": spect["hop_length"],
        "num_mels": spect["n_mels"], "sampling_rate": SR, "fmin": spect.get("fmin", 0),
        "fmax": None if spect.get("fmax", "None") == "None" else 8000, "center": False,
    }
    return model, rmvpe, campplus, vocoder, whisper, extractor, (lambda x: mel_spectrogram(x, **mel_args))


MODEL, RMVPE_, CAMPPLUS, VOCODER, WHISPER, EXTRACTOR, TO_MEL = load_models()


def semantic(w16: torch.Tensor) -> torch.Tensor:
    """Whisper-small encoder features (50 per second) of ≤30 s of 16 kHz audio."""
    inputs = EXTRACTOR([w16.squeeze(0).cpu().numpy()], return_tensors="pt", return_attention_mask=True)
    feats = WHISPER._mask_input_features(inputs.input_features, attention_mask=inputs.attention_mask).to(DEVICE)
    out = WHISPER.encoder(feats.to(WHISPER.encoder.dtype), head_mask=None, output_attentions=False,
                          output_hidden_states=False, return_dict=True)
    return out.last_hidden_state.to(torch.float32)[:, : w16.size(-1) // 320 + 1]


def semantic_long(w16: torch.Tensor) -> torch.Tensor:
    """Whisper features of any length: 30 s windows overlapping by 5 s, as in inference.py."""
    if w16.size(-1) <= 16000 * 30:
        return semantic(w16)
    overlap = 5
    parts, buffer, pos = [], None, 0
    while pos < w16.size(-1):
        if buffer is None:
            chunk = w16[:, pos:pos + 16000 * 30]
        else:
            chunk = torch.cat([buffer, w16[:, pos:pos + 16000 * (30 - overlap)]], dim=-1)
        s = semantic(chunk)
        parts.append(s if pos == 0 else s[:, 50 * overlap:])
        buffer = chunk[:, -16000 * overlap:]
        pos += 30 * 16000 if pos == 0 else chunk.size(-1) - 16000 * overlap
    return torch.cat(parts, dim=1)


def crossfade(a: np.ndarray, b: np.ndarray, overlap: int) -> np.ndarray:
    fade_out = np.cos(np.linspace(0, np.pi / 2, overlap)) ** 2
    fade_in = np.cos(np.linspace(np.pi / 2, 0, overlap)) ** 2
    n = min(len(b), overlap)
    b[:n] = b[:n] * fade_in[:n] + (a[-overlap:] * fade_out)[:n]
    return b


def load_mono(path: str, max_s: float = 0) -> np.ndarray:
    x, rate = sf.read(path, dtype="float32", always_2d=True)
    x = x.mean(axis=1)
    if max_s:
        x = x[: int(rate * max_s)]
    t = torch.from_numpy(np.ascontiguousarray(x))[None]
    if rate != SR:
        t = torchaudio.functional.resample(t, rate, SR)
    return t[0].numpy()


def median_hz(f0: torch.Tensor) -> float:
    v = f0[f0 > 1]
    return float(torch.exp(torch.median(torch.log(v)))) if v.numel() else 0.0


@torch.no_grad()
def convert(source: str, reference: str, output: str, semitones: int | None) -> dict:
    started = time.time()
    src = torch.from_numpy(load_mono(source)).to(DEVICE)[None]
    ref = torch.from_numpy(load_mono(reference, REF_S)).to(DEVICE)[None]
    if ref.size(-1) < SR:
        raise ValueError("reference is shorter than 1 s")

    src16 = torchaudio.functional.resample(src, SR, 16000)
    ref16 = torchaudio.functional.resample(ref, SR, 16000)
    s_alt = semantic_long(src16)
    s_ori = semantic(ref16)
    mel = TO_MEL(src.float())
    mel2 = TO_MEL(ref.float())
    target_len = torch.LongTensor([mel.size(2)]).to(DEVICE)
    ref_len = torch.LongTensor([mel2.size(2)]).to(DEVICE)

    fbank = torchaudio.compliance.kaldi.fbank(ref16, num_mel_bins=80, dither=0, sample_frequency=16000)
    style = CAMPPLUS((fbank - fbank.mean(dim=0, keepdim=True)).unsqueeze(0))

    f0_ref = torch.from_numpy(RMVPE_.infer_from_audio(ref16[0], thred=0.03)).to(DEVICE)[None]
    f0_src = torch.from_numpy(RMVPE_.infer_from_audio(src16[0], thred=0.03)).to(DEVICE)[None]
    src_hz, ref_hz = median_hz(f0_src), median_hz(f0_ref)
    if semitones is None:
        # Whole octaves only, so the vocal stays in the instrumental's key.
        semitones = 12 * round(math.log2(ref_hz / src_hz)) if src_hz and ref_hz else 0
        semitones = max(-24, min(24, semitones))
    f0_shifted = f0_src.clone()
    voiced = f0_src > 1
    f0_shifted[voiced] = f0_src[voiced] * 2 ** (semitones / 12)

    cond, *_ = MODEL.length_regulator(s_alt, ylens=target_len, n_quantizers=3, f0=f0_shifted)
    prompt, *_ = MODEL.length_regulator(s_ori, ylens=ref_len, n_quantizers=3, f0=f0_ref)

    window = MAX_CONTEXT - mel2.size(2)
    done, chunks, previous = 0, [], None
    while done < cond.size(1):
        part = cond[:, done:done + window]
        last = done + window >= cond.size(1)
        cat = torch.cat([prompt, part], dim=1)
        with torch.autocast(device_type=DEVICE.type, dtype=torch.float16 if FP16 else torch.float32):
            out = MODEL.cfm.inference(cat, torch.LongTensor([cat.size(1)]).to(DEVICE), mel2, style, None, STEPS,
                                      inference_cfg_rate=CFG_RATE)
            out = out[:, :, mel2.size(-1):]
        wave = VOCODER(out.float()).squeeze().float().cpu().numpy()
        if previous is None:
            if last:
                chunks.append(wave)
                break
            chunks.append(wave[:-OVERLAP_WAVE])
        elif last:
            chunks.append(crossfade(previous, wave, OVERLAP_WAVE))
            break
        else:
            chunks.append(crossfade(previous, wave[:-OVERLAP_WAVE], OVERLAP_WAVE))
        previous = wave[-OVERLAP_WAVE:]
        done += out.size(2) - OVERLAP_FRAMES

    y = np.concatenate(chunks).astype(np.float32)
    n = src.size(-1)
    y = y[:n] if len(y) >= n else np.pad(y, (0, n - len(y)))
    sf.write(output, y, SR, subtype="FLOAT")
    if DEVICE.type == "cuda":
        torch.cuda.empty_cache()
    return {
        "sampleRate": SR,
        "durationMs": round(n * 1000 / SR),
        "semitones": semitones,
        "sourceHz": round(src_hz, 1),
        "referenceHz": round(ref_hz, 1),
        "convertMs": round((time.time() - started) * 1000),
    }


# ---------- HTTP (single-threaded: one conversion at a time) ----------

class Handler(BaseHTTPRequestHandler):
    server_version = "SongMateSeedVC/1"

    def _json(self, status: int, obj: dict) -> None:
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/health":
            return self._json(200, {"status": "ok", "device": DEVICE.type, "steps": STEPS})
        self._json(404, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802
        if self.path != "/convert":
            return self._json(404, {"error": "not found"})
        try:
            req = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)))
            semitones = req.get("semitones")
            if semitones is not None and (not isinstance(semitones, int) or abs(semitones) > 24):
                return self._json(400, {"error": "semitones must be an integer between -24 and 24"})
            self._json(200, convert(req["source"], req["reference"], req["output"], semitones))
        except Exception as e:  # report, keep serving
            if DEVICE.type == "cuda":
                torch.cuda.empty_cache()
            self._json(500, {"error": f"{type(e).__name__}: {e}"})

    def log_message(self, fmt: str, *args) -> None:
        print(f"{time.strftime('%H:%M:%S')} {fmt % args}", flush=True)


if __name__ == "__main__":
    print(f"seed-vc worker: {DEVICE}, {STEPS} steps, fp16={FP16}, http://{HOST}:{PORT}", flush=True)
    HTTPServer((HOST, PORT), Handler).serve_forever()
