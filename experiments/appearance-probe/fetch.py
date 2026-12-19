"""Fetch only the pinned data files, never remote code. No network at inference."""
import argparse
import hashlib
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODEL = HERE / ".models" / "sdxs"
SPEC = json.loads((HERE / "weights.json").read_text())


def verify(path, row):
    if not path.exists() or path.stat().st_size != row["size"]:
        return False
    if "sha256" in row:
        with path.open("rb") as file:
            return hashlib.file_digest(file, "sha256").hexdigest() == row["sha256"]
    header = f"blob {row['size']}\0".encode()
    return hashlib.sha1(header + path.read_bytes()).hexdigest() == row["git_blob"]


def fetch(item, host):
    name, row = item
    path = MODEL / name
    if verify(path, row):
        return
    if not host:
        raise ValueError(f"Missing or invalid file: {name}")
    path.parent.mkdir(exist_ok=True, parents=True)
    tmp = path.with_suffix(path.suffix + ".part")
    url = f"https://{host}/{SPEC['id']}/resolve/{SPEC['sha']}/{name}"
    cmd = ["curl", "--proto", "=https", "-fsSL", "--retry", "2", "--connect-timeout", "15",
           "--speed-limit", "2048", "--speed-time", "45", "--max-time", "1200",
           "--max-filesize", str(row["size"]), "-o", str(tmp)]
    if tmp.exists() and tmp.stat().st_size < row["size"]:
        cmd += ["-C", "-"]
    print("fetching", name, flush=True)
    subprocess.run(cmd + [url], check=True)
    if not verify(tmp, row):
        raise ValueError(f"Invalid digest: {name}")
    tmp.replace(path)
    print("verified", name, flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--host", choices=["huggingface.co", "hf-mirror.com"])
    args = p.parse_args()
    with ThreadPoolExecutor(max_workers=6) as workers:
        list(workers.map(lambda x: fetch(x, args.host), sorted(
            SPEC["files"].items(), key=lambda x: -x[1]["size"])))
    print("Verified", len(SPEC["files"]), "files.")
