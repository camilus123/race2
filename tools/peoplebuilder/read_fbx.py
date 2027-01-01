"""Run inside Blender: reads the people and the movements out of their FBX files.
  blender -b --factory-startup --python read_fbx.py -- <Rocketbox folder> <folder to write to>
People: <name>.npz with each level of detail. Movements: <file>.npz with where every bone is, frame by frame."""
import bpy, glob, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cast import CAST, MOVES
SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]
os.makedirs(OUT, exist_ok=True)
LEVELS = (1.0, .36, .12, .035)
TURN = np.array([[1, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 0, 0, 1.0]])       # z up to y up


def fresh(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=path)
    return bpy.data.objects["Bip01"]


def short(n): return n.replace("Bip01 ", "")


def person(name):
    out = os.path.join(OUT, name + ".npz")
    if os.path.exists(out):
        return
    A = fresh(glob.glob(os.path.join(SRC, "Assets", "Avatars", "*", name, "Export", name + ".fbx"))[0])
    A.data.pose_position = "REST"
    bpy.context.view_layer.update()
    B = A.data.bones
    d = dict(bones=np.array([short(b.name) for b in B]), parent=np.array([B.find(b.parent.name) if b.parent else -1 for b in B]),
             rest=np.array([TURN @ np.array(A.matrix_world @ b.matrix_local) for b in B]))
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    hi = next((o for o in meshes if "hipoly" in o.name), max(meshes, key=lambda o: len(o.data.polygons)))
    print(name, [(o.name, len(o.data.polygons)) for o in meshes], [m.name for m in hi.data.materials])
    d["materials"] = np.array([m.name for m in hi.data.materials])
    for m in list(hi.modifiers):
        hi.modifiers.remove(m)
    hi.parent = None if hi.parent is None else hi.parent
    groups = {g.index: B.find(g.name) for g in hi.vertex_groups}
    for l, share in enumerate(LEVELS):
        for m in list(hi.modifiers):
            hi.modifiers.remove(m)
        if share < 1:
            m = hi.modifiers.new("less", "DECIMATE")
            m.ratio = share
            m.use_collapse_triangulate = True
        e = hi.evaluated_get(bpy.context.evaluated_depsgraph_get())
        me = e.to_mesh()
        me.calc_loop_triangles()
        W = TURN @ np.array(hi.matrix_world)
        co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3) @ W[:3, :3].T + W[:3, 3]
        nn = np.array([n.vector for n in me.corner_normals]) @ W[:3, :3].T
        nn /= np.maximum(np.linalg.norm(nn, axis=1), 1e-9)[:, None]
        uv = np.empty(len(me.loops) * 2); me.uv_layers[0].data.foreach_get("uv", uv)
        lt = np.array([t.loops for t in me.loop_triangles])
        lv = np.array([x.vertex_index for x in me.loops])
        mat = np.array([t.material_index for t in me.loop_triangles])
        bi, bw = np.zeros((len(me.vertices), 8), int), np.zeros((len(me.vertices), 8))
        for v in me.vertices:
            g = sorted(((x.weight, groups[x.group]) for x in v.groups), reverse=True)[:8]
            for k, (w, b) in enumerate(g):
                bi[v.index, k], bw[v.index, k] = b, w
        d.update({f"co{l}": co, f"n{l}": nn, f"uv{l}": uv.reshape(-1, 2), f"tri{l}": lt, f"lv{l}": lv, f"mat{l}": mat, f"bi{l}": bi, f"bw{l}": bw})
        print("  level", l, len(lt), "triangles")
        e.to_mesh_clear()
    np.savez_compressed(out, **d)


def move(name):
    out = os.path.join(OUT, name + ".npz")
    if os.path.exists(out):
        return
    A = fresh(glob.glob(os.path.join(SRC, "Assets", "Animations", "*", name + ".max.fbx"))[0])
    last = int(round(A.animation_data.action.frame_range[1]))
    P = [p for p in A.pose.bones if not p.name.endswith("Nub")]
    names = [p.name for p in P]
    at = np.empty((last, len(P), 4, 4))
    for f in range(last):
        bpy.context.scene.frame_set(f + 1)
        W = TURN @ np.array(A.matrix_world)
        for k, p in enumerate(P):
            at[f, k] = W @ np.array(p.matrix)
    np.savez_compressed(out, bones=np.array([short(n) for n in names]), parent=np.array([names.index(p.parent.name) if p.parent else -1 for p in P]), at=at.astype(np.float32))
    print(name, last, "frames")


for n in CAST:
    person(n)
for w, m, _ in MOVES.values():
    move(w); move(m)
