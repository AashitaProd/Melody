# lyrics-align

Works out when each lyric line is sung. Two scripts, each with its own Python environment:

| Script | For | Model | Commercial use |
|---|---|---|---|
| `align.py` | Catalog songs without line times | torchaudio `MMS_FA` | No |
| `whisper_align.py` | Songs we generate | Whisper large-v3 | Yes (MIT) |

## align.py: catalog songs

Used when LRCLIB has a song's words without line times.
The API (`apps/api/src/catalog/align.ts`) runs `align.py` on the separated vocal during the import.

> **Private testing only.** The model (torchaudio `MMS_FA`) is CC-BY-NC 4.0: no commercial use.

Set up once, on the machine that runs the API:

```sh
cd apps/lyrics-align
uv venv --python 3.11 .venv
uv pip install --python .venv/bin/python -r requirements.txt
```

The first run downloads the model (1.2 GB) into `TORCH_HOME` (default `~/.cache/torch`). A 5-minute
song takes about 45 s on an Apple M5 (GPU), about 95 s on its CPU.

The API uses `.venv/bin/python` here when it exists (`LYRICS_ALIGN_PYTHON` overrides it). Without it,
songs that have no synced lyrics fail to import, as before.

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
