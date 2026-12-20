"""Builds the Windows game into build/race2/ and build/race2-windows.zip.

    python tools/package/package_windows.py

The program and its scripts go into race2.exe and race2.pck. Everything in data/ is copied next to
them as it is (json, heightmaps, textures, sounds), so a player can read and change it, and mods/
is made ready for their own files.

Needs the Godot export templates. If those of the editor's own version are not installed, the
Windows template of another 4.x patch release that is installed is used instead.
"""
import os, re, shutil, subprocess, sys, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build" / "race2"


def find_godot() -> Path:
    for p in sorted((ROOT / ".tools" / "godot").glob("Godot_v*_win64_console.exe")):
        return p
    found = shutil.which("godot")
    if found:
        return Path(found)
    sys.exit("No Godot found in .tools/godot or on the PATH.")


def find_template(version: str) -> Path | None:
    base = Path(os.environ.get("APPDATA", "")) / "Godot" / "export_templates"
    exact = base / version / "windows_release_x86_64.exe"
    if exact.exists():
        return None            # Godot finds this one itself
    minor = ".".join(version.split(".")[:2])
    for d in sorted(base.glob(minor + ".*"), reverse=True):
        if (d / "windows_release_x86_64.exe").exists():
            print(f"Templates for {version} are not installed; using those of {d.name}.")
            return d / "windows_release_x86_64.exe"
    sys.exit(f"No Windows export template for Godot {minor} in {base}.")


def main() -> None:
    godot = find_godot()
    raw = subprocess.run([str(godot), "--version"], capture_output=True, text=True).stdout.strip()
    m = re.match(r"(\d+\.\d+(?:\.\d+)?)\.(\w+)", raw)
    version = f"{m.group(1)}.{m.group(2)}"
    template = find_template(version)
    presets = ROOT / "export_presets.cfg"
    kept = presets.read_text(encoding="utf-8")
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    try:
        if template is not None:
            presets.write_text(kept.replace('custom_template/release=""', 'custom_template/release="%s"' % template.as_posix()), encoding="utf-8")
        subprocess.run([str(godot), "--headless", "--path", str(ROOT), "--export-release", "Windows", str(OUT / "race2.exe")], check=True)
    finally:
        presets.write_text(kept, encoding="utf-8", newline="\n")
    if not (OUT / "race2.exe").exists() or not (OUT / "race2.pck").exists():
        sys.exit("The export did not produce race2.exe and race2.pck.")
    shutil.copytree(ROOT / "data", OUT / "data", ignore=shutil.ignore_patterns(".gdignore", "*.import", "*.uid"))
    (OUT / "mods").mkdir()
    (OUT / "mods" / "README.txt").write_text("Files put here win over the same file in data/. See MODDING.md.\n", encoding="utf-8")
    for name in ["README.md", "CHANGELOG.md", "CREDITS.md", "MODDING.md", "LICENSE"]:
        shutil.copy(ROOT / name, OUT / name)
    packed = ROOT / "build" / "race2-windows.zip"
    with zipfile.ZipFile(packed, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for f in sorted(OUT.rglob("*")):
            if f.is_file():
                z.write(f, Path("race2") / f.relative_to(OUT))
    size = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"Built {OUT} ({size / 1e6:.0f} MB) and {packed} ({packed.stat().st_size / 1e6:.0f} MB).")


if __name__ == "__main__":
    main()
