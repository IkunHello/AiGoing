"""Fetch pinned upstream weights and split into bounded Flutter assets."""
import argparse
import hashlib
import time
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MODELS = [
    ("ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1",
     "ggml-base.bin", "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"),
    ("litert-community/gemma-4-E2B-it-litert-lm", "6e5c4f1e395deb959c494953478fa5cec4b8008f",
     "gemma-4-E2B-it.litertlm", "181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"),
]
out = ROOT / "assets/models"
out.mkdir(parents=True, exist_ok=True)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--gemma-file", type=Path, help="Use an already downloaded pinned Gemma file")
args = parser.parse_args()
CHUNK = 1 << 24


def fetch(index):
    start = index * CHUNK
    end = min(start + CHUNK, size) - 1
    part = cache / f"{name}.{index:03}.chunk"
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


def verified(parts, size, digest):
    sha = hashlib.sha256()
    for index, part in enumerate(parts):
        if not part.is_file() or part.stat().st_size != min(CHUNK, size - index * CHUNK):
            return False
        sha.update(part.read_bytes())
    return sha.hexdigest() == digest


for (repo, rev, name, digest), size in zip(MODELS, [147951465, 2588147712]):
    count = (size + CHUNK - 1) // CHUNK
    bundled = [out / f"{name}.{index:03}.chunk" for index in range(count)]
    # A same-sized chunk may belong to a different revision. Never mix releases.
    if not verified(bundled, size, digest):
        cache = ROOT / "build/weights" / digest
        cache.mkdir(parents=True, exist_ok=True)
        parts = [cache / part.name for part in bundled]
        if args.gemma_file and name.endswith(".litertlm"):
            if args.gemma_file.stat().st_size != size:
                raise ValueError("Unexpected Gemma file length")
            with args.gemma_file.open("rb") as source:
                for part in parts:
                    part.write_bytes(source.read(CHUNK))
        else:
            parts = [fetch(index) for index in range(count)]
        if not verified(parts, size, digest):
            raise ValueError(f"Invalid SHA256 for {name}. Check the source and isolate {cache} before retrying")
        for part, target in zip(parts, bundled):
            part.replace(target)
    print(name, count, "chunks verified", flush=True)
