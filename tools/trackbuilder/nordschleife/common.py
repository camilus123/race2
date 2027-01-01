"""What the Nordschleife tools share: where things are, and staying out of the way of other work.
Import this first: it lowers the priority of the process and holds the maths libraries to two threads."""
import os, sys
for _k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMBA_NUM_THREADS"):
    os.environ.setdefault(_k, "2")
if os.name == "nt":
    import ctypes
    _k32 = ctypes.WinDLL("kernel32")
    _k32.GetCurrentProcess.restype = ctypes.c_void_p
    _k32.SetPriorityClass.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
    _k32.SetPriorityClass(_k32.GetCurrentProcess(), 0x4000)      # below normal

HERE = os.path.dirname(os.path.abspath(__file__))
# The raw data lives once, in the main checkout, also when this runs from a worktree under .tools.
_up = HERE
while not os.path.isdir(os.path.join(_up, "data_raw", "nordschleife")):
    if os.path.dirname(_up) == _up:
        raise SystemExit("data_raw/nordschleife not found above this folder")
    _up = os.path.dirname(_up)
RAW = os.environ.get("NS_RAW", os.path.join(_up, "data_raw", "nordschleife"))
OUT = os.environ.get("NS_OUT", os.path.join(RAW, "draft"))
SHARED = os.path.dirname(HERE) if os.path.exists(os.path.join(os.path.dirname(HERE), "elevation.py")) else os.path.join(_up, "tools", "trackbuilder")
sys.path.insert(0, SHARED)
os.makedirs(OUT, exist_ok=True)
EPSG = 25832
