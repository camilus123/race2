"""What the Ljubljana draft tools share: where things are, and staying out of the way of other work.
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
sys.path.insert(0, os.path.dirname(HERE))
# The raw data lives once, in the main checkout, also when this runs from a worktree under .tools.
_root = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
if ".tools" in _root.replace("\\", "/").split("/"):
    _root = os.path.abspath(os.path.join(_root, "..", "..", ".."))
RAW = os.environ.get("LJ_RAW", os.path.join(_root, "data_raw", "ljubljana"))
OUT = os.environ.get("LJ_OUT", os.path.join(RAW, "draft"))
EPSG = 3794
