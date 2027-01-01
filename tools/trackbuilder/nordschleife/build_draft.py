"""Builds the whole Nordschleife draft from the downloaded data, on the processor only.

    python -X utf8 build_draft.py"""
from common import *
import subprocess

for step in ("near_points", "strips", "edges", "road", "terrain", "pictures"):
    print(f"[{step}]", flush=True)
    subprocess.check_call([sys.executable, "-X", "utf8", os.path.join(HERE, step + ".py")])
