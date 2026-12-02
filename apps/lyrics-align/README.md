# lyrics-align

Works out when each lyric line is sung, for catalog songs whose words LRCLIB has without line times.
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
