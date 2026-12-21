"""Fetch pinned upstream weights and split into bounded Flutter assets."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import time
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MODELS = [
    ("ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1",
     "ggml-base.bin", "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"),
    ("litert-community/gemma-4-E2B-it-litert-lm", "c6a1202a829ddd234650c1adaebfa7215c935c8b",
     "gemma-4-E2B-it.litertlm", "3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415"),
]
out = ROOT / "assets/models"
out.mkdir(parents=True, exist_ok=True)
cache = ROOT / "build/weights"
cache.mkdir(parents=True, exist_ok=True)
CHUNK = 1 << 24


def fetch(index):
    start = index * CHUNK
    end = min(start + CHUNK, size) - 1
    part = cache / f"{name}.{index:03}.chunk"
    bundled = out / part.name
    if bundled.exists() and bundled.stat().st_size == end - start + 1:
        return bundled
    if part.exists() and part.stat().st_size == end - start + 1:
        return part
    for attempt in range(24):
        if attempt:
            time.sleep(min(attempt, 8))
        result = subprocess.run([
            "curl", "-fsSL", "--connect-timeout", "15", "--speed-limit", "50000",
            "--speed-time", "12", "--max-time", "120", "-o", str(part),
            "-r", f"{start}-{end}",
            f"https://huggingface.co/{repo}/resolve/{rev}/{name}?part={index}&try={attempt}",
        ])
        if result.returncode == 0 and part.stat().st_size == end - start + 1:
            return part
    raise IOError(part)


for (repo, rev, name, digest), size in zip(MODELS, [147951465, 2481831936]):
    sha = hashlib.sha256()
    with ThreadPoolExecutor(10) as pool:
        parts = list(pool.map(fetch, range((size + CHUNK - 1) // CHUNK)))
    for part in parts:
        sha.update(part.read_bytes())
    if sha.hexdigest() != digest:
        raise ValueError(f"Invalid SHA256 for {name}, clear {cache} and {out} and retry")
    for part in parts:
        if part.parent != out:
            part.replace(out / part.name)
    print(name, len(parts), "chunks verified", flush=True)
