"""Everything that grows: plants' heights from the laser scan, then trees, then hedges, bushes and grass, then a check that no bough is in the way.

    python -X utf8 tools/trackbuilder/ljubljana/build_green.py        (after package, buildings and build_city)

The trees' models come from tools/plantbuilder/build_trees.py --set=city, which only has to run when they change."""
from common import *
import subprocess

for step in ("green_scan", "green_trees", "green_low", "green_check"):
    subprocess.check_call([sys.executable, "-X", "utf8", os.path.join(HERE, step + ".py")])
