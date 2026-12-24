"""Fetches the exact engine this game is built with into .tools/concept-engine/.

    python tools/engine/get_engine.py

The engine is Concept Engine 65cffc2, an unofficial build of Godot 4.8 RC 2 that adds AMD FSR 4:
https://github.com/GravyDigital/concept-engine. Both files are checked against the SHA-256 written
here before they are unpacked, and nothing is run. To move to another version, change VERSION and
both sums, and test the game again.
"""
import hashlib, shutil, sys, urllib.request, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOME = ROOT / ".tools" / "concept-engine"
VERSION = "65cffc2"
BASE = f"https://github.com/GravyDigital/concept-engine/releases/download/concept-{VERSION}/"
FILES = {   # folder -> (file, SHA-256)
    "editor": (f"ConceptEngine-{VERSION}-editor-windows-x86_64.zip",
               "7631abd850fc6c8aedba7cd90250f0dea295d6aad8d7a9270acc44bb57b87146"),
    "template": (f"ConceptEngine-{VERSION}-export-templates-windows-x86_64.zip",
                 "0ff46917154780a2436c6357064e69239ec3778a043d8bf0082d973770ef2a27"),
}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    (HOME / "download").mkdir(parents=True, exist_ok=True)
    for folder, (name, want) in FILES.items():
        packed = HOME / "download" / name
        if not packed.exists():
            print(f"Downloading {name} ...")
            part = packed.with_suffix(".part")
            with urllib.request.urlopen(BASE + name) as r, open(part, "wb") as f:
                shutil.copyfileobj(r, f)
            part.replace(packed)
        got = sha256(packed)
        if got != want:
            sys.exit(f"{packed} is not the file that was tested (SHA-256 {got}, expected {want}). Nothing was unpacked.")
        out = HOME / folder
        if out.exists():
            shutil.rmtree(out)
        with zipfile.ZipFile(packed) as z:
            z.extractall(out)
        print(f"{folder}: checked and unpacked into {out}")


if __name__ == "__main__":
    main()
