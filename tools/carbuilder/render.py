"""blender -b --factory-startup --python tools/carbuilder/render.py -- <file.glb> <out.png> <view> [options]
Pictures of a model for judging its shape. view: right,up,back,target_right,target_up,target_back[,focal px at 1280 wide],
or a name: front side rear f34 r34 top low, or @<file.json>:<name>, a camera solved from a photo.
Options: --zebra (striped surroundings: bends in the stripes are bends in the surface), --clay, --level=<n>,
--paint=<rrggbb>, --size=<w>x<h>, --wire, --dark, --up (lamps that fold away stand open)."""
import bpy, sys, os, json, math
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb
a = sys.argv[sys.argv.index('--') + 1:]
opt = {k.lstrip('-').split('=')[0]: (k.split('=') + [''])[1] for k in a if k.startswith('--')}
src, out, view = [x for x in a if not x.startswith('--')]
NAMED = {'front': (0, .9, -9, 0, .62, 0, 2400), 'rear': (0, .9, 9, 0, .62, 0, 2400), 'side': (11, .8, 0, 0, .66, 0, 2800), 'left': (-11, .8, 0, 0, .66, 0, 2800),
         'f34': (3.6, 1.35, -5.2, 0, .55, -.1, 1500), 'r34': (3.4, 1.5, 5.2, 0, .55, .1, 1500), 'top': (.01, 9, 0, 0, 0, 0, 2000), 'low': (2.2, .35, -4.4, 0, .6, -.6, 1400),
         'fl34': (-3.6, 1.35, -5.2, 0, .55, -.1, 1500), 'rl34': (-3.4, 1.5, 5.2, 0, .55, .1, 1500)}
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
sc = bpy.context.scene
lvl = opt.get('level', '0')
for o in list(sc.objects):
    n = o.name.rsplit('_', 1)
    l = n[1] if len(n) == 2 and n[1] in '123' else '0'
    if l != lvl:
        bpy.data.objects.remove(o)
facts = json.load(open(src.replace('.glb', '.json').replace('body.json', 'look.json'))) if os.path.exists(src.replace('.glb', '.json').replace('body.json', 'look.json')) else {}
# Wheels: the model has one front and one rear, right-hand side.
if 'wheels' in facts:
    w = facts['wheels']
    for o in list(sc.objects):
        kind = o.name.split('_')[0] + '_' + (o.name.split('_') + [''])[1]
        if kind == 'wheel_b':
            bpy.data.objects.remove(o)
        elif kind == 'wheel_a':
            for q, x, z in [(o if k == 0 else o.copy(), x, z) for k, (x, z) in enumerate((a * w['half_track'], w[e]) for a in (1, -1) for e in ('front_z', 'rear_z'))]:
                if q is not o:
                    sc.collection.objects.link(q)
                q.matrix_world = Matrix.Translation((x, -z, w['radius'])) @ Matrix.Rotation(math.pi if x < 0 else 0, 4, 'Z')
        elif kind in ('wheel_f', 'wheel_r', 'hub_f', 'hub_r'):
            f = kind.endswith('_f')
            x, z = (w['half_track_f'], w['front_z']) if f else (w['half_track_r'], w['rear_z'])
            for side in (1, -1):
                q = o if side == 1 else o.copy()
                if side == -1:
                    sc.collection.objects.link(q)
                    q.matrix_world = Matrix.Translation((-x, -z, w['radius'])) @ (Matrix.Rotation(math.pi, 4, 'Z') if kind.startswith('wheel') else Matrix.Diagonal((-1, 1, 1, 1)))
                else:
                    q.matrix_world = Matrix.Translation((x, -z, w['radius']))
if 'up' in opt and 'popup' in facts:
    y, z, deg = facts['popup']; at = Matrix.Translation((0, -z, y))
    for o in sc.objects:
        if o.name.startswith('popup'):
            o.matrix_world = at @ Matrix.Rotation(math.radians(deg), 4, 'X') @ at.inverted()
for m in bpy.data.materials:
    nt = m.node_tree; b = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if b is None:
        continue
    m.use_backface_culling = False
    if 'zebra' in opt and m.name in ('paint', 'glass'):
        b.inputs['Metallic'].default_value = 1; b.inputs['Roughness'].default_value = .02; b.inputs['Base Color'].default_value = (.9, .9, .9, 1); b.inputs['Alpha'].default_value = 1
        for l in list(b.inputs['Base Color'].links): nt.links.remove(l)
        continue
    base = glb.MATS[m.name][0] if m.name in glb.MATS else (1, 1, 1, 1)
    for l in list(b.inputs['Base Color'].links): nt.links.remove(l)
    if m.name == 'paint':
        h = opt.get('paint', 'a01018'); lin = [((int(h[i:i + 2], 16) / 255 + .055) / 1.055) ** 2.4 for i in (0, 2, 4)]
        base = (*lin, 1); b.inputs['Coat Weight'].default_value = .6; b.inputs['Coat Roughness'].default_value = .05; b.inputs['Roughness'].default_value = .35; b.inputs['Metallic'].default_value = .1
    elif m.name == 'parts':
        base = (1, 1, 1, 1)
    v = nt.nodes.new('ShaderNodeVertexColor'); g = nt.nodes.new('ShaderNodeGamma'); g.inputs[1].default_value = 2.2
    x = nt.nodes.new('ShaderNodeMix'); x.data_type = 'RGBA'; x.blend_type = 'MULTIPLY'; x.inputs[0].default_value = 1
    nt.links.new(v.outputs[0], g.inputs[0]); nt.links.new(g.outputs[0], x.inputs[6]); x.inputs[7].default_value = base
    nt.links.new(x.outputs[2], b.inputs['Base Color'])
    if 'clay' in opt:
        for l in list(b.inputs['Base Color'].links): nt.links.remove(l)
        b.inputs['Base Color'].default_value = (.5, .5, .5, 1); b.inputs['Metallic'].default_value = 0; b.inputs['Roughness'].default_value = .5
if 'noback' not in opt:          # the back of a triangle shows up in magenta: nothing may be seen from behind
    for m in bpy.data.materials:
        if m.name in ('glass', 'lens') or m.node_tree is None: continue
        nt = m.node_tree; o = next((n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'), None)
        if o is None or not o.inputs[0].links: continue
        s0 = o.inputs[0].links[0].from_socket
        g = nt.nodes.new('ShaderNodeNewGeometry'); e = nt.nodes.new('ShaderNodeEmission'); e.inputs[0].default_value = (1, 0, 1, 1); x = nt.nodes.new('ShaderNodeMixShader')
        nt.links.new(g.outputs['Backfacing'], x.inputs[0]); nt.links.new(s0, x.inputs[1]); nt.links.new(e.outputs[0], x.inputs[2]); nt.links.new(x.outputs[0], o.inputs[0])
wd = bpy.data.worlds.new('w'); sc.world = wd; wd.use_nodes = True
nt = wd.node_tree; bg = nt.nodes['Background']
if 'zebra' in opt:
    t = nt.nodes.new('ShaderNodeTexCoord'); w = nt.nodes.new('ShaderNodeTexWave'); w.inputs['Scale'].default_value = 3.2; w.bands_direction = 'Z'; w.wave_profile = 'SIN'
    r = nt.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = .47; r.color_ramp.elements[1].position = .53
    nt.links.new(t.outputs['Generated'], w.inputs['Vector']); nt.links.new(w.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], bg.inputs[0])
else:
    t = nt.nodes.new('ShaderNodeTexCoord'); s = nt.nodes.new('ShaderNodeSeparateXYZ'); r = nt.nodes.new('ShaderNodeValToRGB')
    e = r.color_ramp.elements; e[0].position = .0; e[0].color = (.09, .085, .08, 1); e[1].position = 1; e[1].color = (.18, .34, .75, 1)
    for p, c in ((.49, (.12, .115, .11, 1)), (.505, (.5, .52, .55, 1)), (.56, (.75, .8, .88, 1)), (.75, (.35, .52, .9, 1))):
        k = e.new(p); k.color = c
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value = -1
    nt.links.new(t.outputs['Generated'], s.inputs[0]); nt.links.new(s.outputs[2], mr.inputs[0]); nt.links.new(mr.outputs[0], r.inputs[0]); nt.links.new(r.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = .9 if 'dark' not in opt else .05
    l = bpy.data.lights.new('sun', 'SUN'); l.energy = 3.0 if 'dark' not in opt else 0; l.angle = .03; lo = bpy.data.objects.new('sun', l); sc.collection.objects.link(lo)
    lo.rotation_euler = (math.radians(42), 0, math.radians(35))
bpy.ops.mesh.primitive_plane_add(size=60); pl = bpy.context.object
gm = bpy.data.materials.new('g'); gm.use_nodes = True; gb = gm.node_tree.nodes['Principled BSDF']; gb.inputs['Base Color'].default_value = (.11, .11, .11, 1); gb.inputs['Roughness'].default_value = .9; pl.data.materials.append(gm)
W, H = (int(x) for x in opt.get('size', '1280x640').split('x'))
cam = bpy.data.cameras.new('c'); co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
cam.sensor_fit = 'HORIZONTAL'; cam.sensor_width = 36
G2B = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))       # game axes to Blender's
if view.startswith('@'):
    f, n = view[1:].rsplit(':', 1); c = json.load(open(f))['cams'][n]
    W, H = c['w'], c['h']
    v = Vector(c['rot']); R = Matrix.Rotation(v.length, 3, v.normalized())       # rows: right, up, back
    M = (G2B @ R.transposed()).to_4x4(); M.translation = G2B @ Vector(c['eye'])
    co.matrix_world = M; cam.lens = c['f'] / W * 36
    cam.shift_x = (W / 2 - c['cx']) / W; cam.shift_y = (c['cy'] - H / 2) / W
else:
    v = NAMED.get(view) or tuple(float(x) for x in view.split(','))
    eye, tgt = G2B @ Vector(v[:3]), G2B @ Vector(v[3:6])
    co.location = eye; co.rotation_euler = (tgt - eye).to_track_quat('-Z', 'Y').to_euler()
    cam.lens = (v[6] if len(v) > 6 else 1500) / 1280 * 36
sc.render.resolution_x, sc.render.resolution_y = W, H
sc.render.engine = 'CYCLES'
sc.cycles.samples = int(opt.get('samples', 24)); sc.cycles.use_denoising = True; sc.cycles.denoising_use_gpu = False; sc.cycles.device = 'CPU'; sc.cycles.max_bounces = 6
if 'wire' in opt:
    for o in list(sc.objects):
        if o.type == 'MESH' and o is not pl:
            md = o.modifiers.new('w', 'WIREFRAME'); md.thickness = .0015; md.use_replace = False; md.material_offset = 0
sc.view_settings.view_transform = 'Standard'
if 'zebra' in opt: pl.hide_render = True
sc.render.filepath = os.path.abspath(out)
bpy.ops.render.render(write_still=True)
