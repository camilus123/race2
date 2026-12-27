"""Builds the whole Ljubljana draft from the downloaded data, on the processor only, about five minutes.

    python -X utf8 tools/trackbuilder/ljubljana/build_draft.py"""
from common import *
import subprocess

for step in ("near_points", "road", "terrain", "buildings", "plots"):
    print(f"[{step}]", flush=True)
    subprocess.check_call([sys.executable, "-X", "utf8", os.path.join(HERE, step + ".py")])
