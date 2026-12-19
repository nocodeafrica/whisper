#!/usr/bin/env python3
"""Fetch the exact Fluid Speech Mini assets for a distributable offline app."""
import argparse
import hashlib
import json
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import quote

here = Path(__file__).resolve().parent
destination = here.parent / "Sources/FlowVoice/Resources/FluidSpeechMini"
lock = json.loads((here / "fluid-model.json").read_text())
base = "https://huggingface.co/{repo}/resolve/{revision}/".format(**lock)


def matches(path, digest):
    if not path.is_file() or path.is_symlink():
        return False
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest() == digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    method = parser.add_mutually_exclusive_group()
    method.add_argument("--source", type=Path, help="Copy from an already downloaded model directory")
    method.add_argument("--verify", type=Path, help="Only verify files in this directory, without network access")
    args = parser.parse_args()
    root = args.verify or destination
    if not args.verify:
        root.mkdir(parents=True, exist_ok=True)
    for name, digest in lock["sha256"].items():
        path = root / name
        if not path.resolve().is_relative_to(root.resolve()):
            raise SystemExit(f"Invalid model path: {path}")
        if matches(path, digest):
            continue
        if args.verify:
            raise SystemExit(f"Missing or invalid Fluid Speech Mini file: {path}")
        path.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=path.parent) as td:
            temp = Path(td) / "asset"
            if args.source:
                shutil.copyfile(args.source / name, temp)
            else:
                print("Fetching", name, flush=True)
                subprocess.run(["/usr/bin/curl", "-qfsSL", "--proto", "=https",
                                "--retry", "3", "--max-time", "900", "--output", str(temp),
                                base + quote(name)], check=True)
            if not matches(temp, digest):
                raise SystemExit(f"Fluid Speech Mini checksum mismatch for {name}")
            temp.replace(path)
    extras = [f for f in root.rglob("*") if f.is_file() and
              f.relative_to(root).as_posix() not in lock["sha256"] and f.name != ".DS_Store"]
    if extras:
        raise SystemExit(f"Unexpected files in the model directory: {extras}")
    print(f"Verified {len(lock['sha256'])} Fluid Speech Mini files at {lock['revision']}")


if __name__ == "__main__":
    main()
