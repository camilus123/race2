"""Builds the Windows game into build/race2-fsr4/ and build/race2-fsr4-windows.zip.

    python tools/package/package_windows.py

The program and its scripts go into race2.exe and race2.pck. Everything in data/ is copied next to
them as it is (json, heightmaps, textures, sounds), so a player can read and change it, and mods/
is made ready for their own files.

Needs the engine from tools/engine/get_engine.py. AMD's two FSR files go next to race2.exe: without
them the game still runs, with FSR 2.2. The NVIDIA files of the engine are not used and left out.
"""
import shutil, subprocess, sys, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build" / "race2-fsr4"
ENGINE = ROOT / ".tools" / "concept-engine"
EDITOR = ENGINE / "editor" / "godot.windows.editor.x86_64.console.exe"
TEMPLATE = ENGINE / "template" / "godot.windows.template_release.x86_64.exe"
AMD = ["amd_fidelityfx_loader_vk.dll", "amd_fidelityfx_upscaler_vk.dll"]


def main() -> None:
    for needed in [EDITOR, TEMPLATE] + [TEMPLATE.parent / name for name in AMD]:
        if not needed.exists():
            sys.exit(f"{needed} is missing. Run: python tools/engine/get_engine.py")
    presets = ROOT / "export_presets.cfg"
    kept = presets.read_text(encoding="utf-8")
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    try:
        presets.write_text(kept.replace('custom_template/release=""', 'custom_template/release="%s"' % TEMPLATE.as_posix()), encoding="utf-8")
        subprocess.run([str(EDITOR), "--headless", "--path", str(ROOT), "--export-release", "Windows", str(OUT / "race2.exe")], check=True)
    finally:
        presets.write_text(kept, encoding="utf-8", newline="\n")
    if not (OUT / "race2.exe").exists() or not (OUT / "race2.pck").exists():
        sys.exit("The export did not produce race2.exe and race2.pck.")
    shutil.copytree(ROOT / "data", OUT / "data", ignore=shutil.ignore_patterns(".gdignore", "*.import", "*.uid"))
    (OUT / "mods").mkdir()
    (OUT / "mods" / "README.txt").write_text("Files put here win over the same file in data/. See MODDING.md.\n", encoding="utf-8")
    for name in ["README.md", "CHANGELOG.md", "CREDITS.md", "MODDING.md", "LICENSE"]:
        shutil.copy(ROOT / name, OUT / name)
    for name in AMD:
        shutil.copy(TEMPLATE.parent / name, OUT / name)
    for name in ["AMD_FIDELITYFX_LICENSE.txt", "ENGINE_LICENSE.txt"]:
        shutil.copy(Path(__file__).parent / name, OUT / name)
    packed = ROOT / "build" / "race2-fsr4-windows.zip"
    with zipfile.ZipFile(packed, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for f in sorted(OUT.rglob("*")):
            if f.is_file():
                z.write(f, Path("race2") / f.relative_to(OUT))
    size = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"Built {OUT} ({size / 1e6:.0f} MB) and {packed} ({packed.stat().st_size / 1e6:.0f} MB).")


if __name__ == "__main__":
    main()
