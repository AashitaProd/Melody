# lyrics-align

Works out when each lyric line is sung. Two scripts, each with its own Python environment:

| Script | For | Model | Commercial use |
|---|---|---|---|
| `align.py` | Catalog songs: line and word times | torchaudio `MMS_FA` | No |
| `whisper_align.py` | Songs we generate | Whisper large-v3 | Yes (MIT) |

## align.py: catalog songs

The API (`apps/api/src/catalog/align.ts`) runs `align.py` on the separated vocal during every catalog
import. LRCLIB's lyrics (synced or not) give only the words and their order: each text, and each text
sung twice over, is fitted to the vocal, and the best fit that can be trusted gives the line and word
times. When none can be trusted the synced lyrics keep their own times (see `judgeAlignment`).

`python align.py --self-test` checks the word times on a made-up recording (no model download).

> **Private testing only.** The model (torchaudio `MMS_FA`) is CC-BY-NC 4.0: no commercial use.

Set up once, on the machine that runs the API:

```sh
cd apps/lyrics-align
uv venv --python 3.11 .venv
uv pip install --python .venv/bin/python -r requirements.txt
```

The first run downloads the model (1.2 GB) into `TORCH_HOME` (default `~/.cache/torch`). A 5-minute
song takes about 45 s on an Apple M5 (GPU), about 95 s on its CPU; an 8-minute one about 50 s on
the GPU.

The API uses `.venv/bin/python` here when it exists (`LYRICS_ALIGN_PYTHON` overrides it). Without it,
synced lyrics keep their LRC times (no word times) and songs that have no synced lyrics fail to import.

Keep torch / torchaudio at 2.7.x: `torchaudio.functional.forced_align` is deprecated from 2.8 and
removed in 2.9.

### On the server (CPU only)

Measured on an Apple M-series CPU limited to 4 threads (no GPU), for an 8-minute vocal (494 s) and
two 40-line texts: 128 s wall, 227 s CPU, 3.1 GB peak memory. A slower server CPU may take 2 to 3
times as long; the API waits up to 15 minutes. Steps (the server's `whisper-venv` already has
torch 2.7.1+cpu and torchaudio 2.7.1+cpu, so it only needs `uroman`):

```sh
# 1. uroman (romanises Devanagari, Gurmukhi, Urdu, ... before alignment; pure Python)
sudo -u s-melody /var/www/Projects/melody/whisper-venv/bin/pip install 'uroman==1.3.1.1'
#    (or a separate venv: python3.11 -m venv align-venv && align-venv/bin/pip install
#     --index-url https://download.pytorch.org/whl/cpu torch==2.7.1 torchaudio==2.7.1 && align-venv/bin/pip install numpy uroman==1.3.1.1)

# 2. A model cache the service user can write, and the model (1.2 GB) downloaded once
sudo install -d -o s-melody -g s-melody /var/www/Projects/melody/torch-cache
sudo -u s-melody env TORCH_HOME=/var/www/Projects/melody/torch-cache \
  /var/www/Projects/melody/whisper-venv/bin/python -c \
  "import torchaudio; torchaudio.pipelines.MMS_FA.get_model(with_star=True)"

# 3. Check it, then point the API at it in /etc/sites/melody.env and restart the API
sudo -u s-melody /var/www/Projects/melody/whisper-venv/bin/python apps/lyrics-align/align.py --self-test
#    LYRICS_ALIGN_PYTHON=/var/www/Projects/melody/whisper-venv/bin/python
#    TORCH_HOME=/var/www/Projects/melody/torch-cache
#    OMP_NUM_THREADS=3            (optional: leaves a core for the API while a song aligns)
```

## whisper_align.py: generated songs

The API (`apps/api/src/music/timing.ts`) runs it on the vocal of every song it generates, then fits
the lines to the sung phrases. Set up once, on the machine that runs the API:

```sh
cd apps/lyrics-align
uv venv --python 3.11 .venv-whisper
uv pip install --python .venv-whisper/bin/python -r requirements-whisper.txt
```

The first run downloads the model (about 3 GB). It runs on the CPU and listens twice, to place the lines and to write
down the words. Only one runs at a time.

The API uses `.venv-whisper/bin/python` here when it exists (`WHISPER_ALIGN_PYTHON` overrides it).
Without it, generated songs keep their planned line times.
