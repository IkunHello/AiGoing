"""Prepare the offline Chinese/English streaming recognizer, serially."""
import hashlib
from pathlib import Path
import subprocess

BASE = ("https://huggingface.co/csukuangfj/"
        "sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20/"
        "resolve/98590b7ed6443e77b714204da2757d75e1a642f4/")
FILES = {
    "tokens.txt": "a8e0e4ec53810e433789b54a5c0134a7eaa2ffca595a6334d54c00da858841d3",
    "decoder-epoch-99-avg-1.onnx": "2e3b5ec371f8899ee6acd829fd753ba45772df57a91bdf37cde3136354e7db7d",
    "joiner-epoch-99-avg-1.int8.onnx": "1ed689c5ed19dbaa725d9d191bb4822b5f4855a39e1ffd28cbc1f340d25b2ee0",
    "encoder-epoch-99-avg-1.int8.onnx": "8fa764187a261844f859d7143ebaa563af5d10adfece4c18a8f414c88cba2a9b",
}


def valid(path, digest):
    if not path.is_file():
        return False
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1048576), b""):
            h.update(block)
    return h.hexdigest() == digest


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    voices = {
        "date.fst": "eb8aa079ae3cb81d8f4404992f39d61a0cb990947512b5b8d1e54d1f6980e718",
        "lexicon.txt": "7236884b02435ac5d10cf69b4be40a61b45aa676b5300f0e412f185748fee528",
        "model.int8.onnx": "f085f5079e05f039b800aeb542f5253c26a303211b0c6465d0d9387977855a63",
        "number.fst": "743f402181fcfebf76cc2f0546b71fa26476e626fbe4e460fb7b4c3a7a8bd5bd",
        "phone.fst": "1ac2b6fa56b1442320c4de7db08353bab8963a2b57f365eebcdd3a2d3562f8d7",
        "tokens.txt": "d18664a7e12bd7ea1022ddaf951e534e136815016c5a809d6b64156bffb4369d",
    }
    voice_url = ("https://huggingface.co/csukuangfj/vits-melo-tts-zh_en/"
                 "resolve/a0d5c6a264c0ef92d70d8661d8cc502d79627cd6/")
    for prefix, base, name, digest in [
        *(("live-", BASE, n, d) for n, d in FILES.items()),
        *(("voice-", voice_url, n, d) for n, d in voices.items()),
    ]:
        target = root / "assets/offline" / (prefix + name + ".chunk")
        target.parent.mkdir(parents=True, exist_ok=True)
        parts = sorted(target.parent.glob(f"{prefix}{name}.???.chunk"))
        h = hashlib.sha256()
        for part in parts:
            h.update(part.read_bytes())
        if h.hexdigest() == digest:
            continue
        if not valid(target, digest):
            tmp = root / (".live-" + name + ".part")
            subprocess.run(["curl", "-fsSL", "--retry", "3", "--connect-timeout", "15",
                            "--speed-limit", "1024", "--speed-time", "45",
                            base + name, "-o", str(tmp)], check=True)
            if not valid(tmp, digest):
                raise ValueError("SHA256 mismatch: " + name)
            tmp.replace(target)
        with target.open("rb") as f:
            for i, block in enumerate(iter(lambda: f.read(1 << 24), b"")):
                (target.parent / f"{prefix}{name}.{i:03}.chunk").write_bytes(block)
        target.unlink()
        print("Verified", name, flush=True)
