# stem-split

A small HTTP service that splits an ACE-Step song into backing and vocals with Demucs
(`htdemucs`). It returns MP3s, and for duets it also returns the vocal gated per part.
The SongMate API uses it when `MUSIC_PROVIDER=acestep` (see `apps/api/README.md`,
"Music generation").

It also renders key and tempo variants of a stem with Rubber Band (through Spotify's
`pedalboard`), so the studio's backing follows the singer's key and speed.

It runs on the same GPU box as the ACE-Step API server and reads the generated WAV from it
over localhost, so only the small MP3s cross the network. It needs no ffmpeg: MP3 encoding
uses `lameenc`, which ships with demucs.

## API

| Request | Result |
| --- | --- |
| `POST /split` `{"acestep_path": "...", "gates": {"male": [...], "female": [...]} \| null}` | `{id, sampleRate, durationMs, splitMs, tracks: {full, instrumental, vocals[, male, female]}}`, where each track is a `/stems/<id>/<name>.mp3` URL |
| `POST /shift?semitones=<-12..12>&tempo=<0.5..2>` with an MP3 or WAV body | The track transposed by `semitones` and played at `tempo` × speed (pitch kept), as MP3. Header `X-Shift-Ms` gives the render time. 400 for bad parameters or an empty or unreadable body (limit 64 MB). |
| `GET /stems/<id>/<name>.mp3` | The track. It is kept for `SPLIT_KEEP_S` seconds (default 3600). |
| `GET /health` | `{status, model, device, sampleRate}` |

- `acestep_path` is the `path` query value of the ACE-Step result URL (`/v1/audio?path=...`).
- A gate is `{startMs, endMs, fadeInMs, fadeOutMs}`, the same shape as `computePartGates` in
  `apps/api/src/duet.ts`.
- `/shift` is stateless and runs on the CPU. A 38 s stem takes about 1.5 s with the default
  engine. `tempo` is the playback speed, so `0.9` returns a track 1/0.9 times as long.

## Environment

| Variable | Default | Meaning |
| --- | --- | --- |
| `SPLIT_HOST` | `0.0.0.0` | Address the service listens on |
| `SPLIT_PORT` | `8002` | Port the service listens on |
| `SPLIT_API_KEY` | – | Optional bearer key. Set the same value as `STEM_SPLIT_API_KEY` on the API. |
| `ACESTEP_URL` | `http://127.0.0.1:8001` | Where the service reads the ACE-Step output from |
| `ACESTEP_API_KEY` | – | Only if the ACE-Step server runs with a key |
| `SPLIT_MODEL` | `htdemucs` | Demucs model |
| `SPLIT_MP3_KBPS` | `192` | MP3 bitrate |
| `SPLIT_OUT_DIR` | `./out` | Where the split tracks are written |
| `SPLIT_KEEP_S` | `3600` | How long split tracks are kept |
| `SPLIT_SHIFT_HQ` | `0` | `1` uses Rubber Band's slower, higher-quality engine for `/shift` |

## Setup on the office PC (Windows, PowerShell)

The service has its own venv, so ACE-Step's environment is left untouched. The torch wheel
comes from the uv cache that ACE-Step already filled.

```powershell
$env:UV_CACHE_DIR="D:\songmate-acestep\uv-cache"
Set-Location D:\songmate-acestep\demucs        # copy server.py here
uv venv --python C:\Users\PC\AppData\Local\Programs\Python\Python311\python.exe .venv
uv pip install --python .venv\Scripts\python.exe --index-strategy unsafe-best-match `
  --extra-index-url https://download.pytorch.org/whl/cu128 `
  "torch==2.7.1+cu128" "torchaudio==2.7.1+cu128" demucs==4.0.1 numpy pedalboard

# The first start downloads the htdemucs weights (80 MB) into TORCH_HOME
$env:TORCH_HOME="D:\songmate-acestep\demucs\torch-cache"
.venv\Scripts\python.exe server.py
```

ACE-Step itself is started from `D:\songmate-acestep\ACE-Step-1.5` with
`uv run acestep-api --host 0.0.0.0 --port 8001`.

Both services listen on all interfaces without a key by default. Reach them over Tailscale
only, or set `SPLIT_API_KEY` / `ACESTEP_API_KEY`.
