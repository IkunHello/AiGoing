"""Fetch pinned upstream weights and split into bounded Flutter assets."""
import argparse
import sys
import hashlib
import time
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MODELS = [
    ("ggerganov/whisper.cpp", "5359861c739e955e79d9a303bcbc70fb988958b1",
     "ggml-base.bin", "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"),
    ("tencent/HY-MT1.5-1.8B-GGUF", "265b2e615a7dc9b06c435dc878829ad99a512ba2",
     "HY-MT1.5-1.8B-Q4_K_M.gguf", "4383ac0c3c8e476de98ff979c2a3f069f8c4fb385e7860cf2d28da896cc477c7"),
    ("Qwen/Qwen3-0.6B-GGUF", "23749fefcc72300e3a2ad315e1317431b06b590a",
     "Qwen3-0.6B-Q8_0.gguf", "9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031"),
]
out = ROOT / "assets/offline"
out.mkdir(parents=True, exist_ok=True)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--local-dir", type=Path, help="Folder of pinned GGUF files")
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


for (repo, rev, name, digest), size in zip(MODELS, [147951465, 1133080512, 639446688]):
    count = (size + CHUNK - 1) // CHUNK
    bundled = [out / f"{name}.{index:03}.chunk" for index in range(count)]
    # A same-sized chunk may belong to a different revision. Never mix releases.
    if not verified(bundled, size, digest):
        cache = ROOT / "build/weights" / digest
        cache.mkdir(parents=True, exist_ok=True)
        parts = [cache / part.name for part in bundled]
        if args.local_dir and name.endswith(".gguf"):
            if (args.local_dir / name).stat().st_size != size:
                raise ValueError("Unexpected GGUF file length")
            with (args.local_dir / name).open("rb") as source:
                for part in parts:
                    part.write_bytes(source.read(CHUNK))
        else:
            parts = [fetch(index) for index in range(count)]
        if not verified(parts, size, digest):
            raise ValueError(f"Invalid SHA256 for {name}. Check the source and isolate {cache} before retrying")
        for part, target in zip(parts, bundled):
            part.replace(target)
    print(name, count, "chunks verified", flush=True)

subprocess.run([sys.executable, str(ROOT / "tool/bundle_streaming.py")], check=True)
