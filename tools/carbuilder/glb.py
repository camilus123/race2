"""Writes .glb files directly: positions, normals, colours, texture coordinates, a few named materials."""
import json, struct, zlib
import numpy as np
from look import PARTS, NAMES


def _png(rgb):
    h, w, _ = rgb.shape
    raw = b''.join(b'\0' + rgb[y].tobytes() for y in range(h))
    ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b'')


MATS = {'paint': ((.55, .02, .03, 1), .3, .15), 'glass': ((.05, .07, .07, .45), .03, 0), 'lamp': ((.92, .94, .96, 1), .22, .5), 'fog': ((.92, .92, .88, 1), .22, .5),
        'lens': ((.9, .93, .95, .07), .05, 0), 'tail': ((.42, .006, .006, 1), .15, 0), 'reverse': ((.8, .8, .78, 1), .2, 0),
        'amber_l': ((.8, .28, .02, 1), .2, 0), 'amber_r': ((.8, .28, .02, 1), .2, 0), 'plate_f': ((.8, .8, .78, 1), .4, 0), 'plate_r': ((.8, .8, .78, 1), .4, 0),
        'lights': ((.6, .45, .4, 1), .2, 0), 'bumper': ((.05, .05, .053, 1), .5, 0)}


def write(path, meshes, extras=None):
    """meshes: {name: [(material, V, N, T, colours 0..1 or None, uv or None), ...]}"""
    blob = bytearray(); views, acc, mats, mi = [], [], [], {}
    images, textures = [], []

    def view(b, target=None):
        while len(blob) % 4:
            blob.append(0)
        views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': len(b), **({'target': target} if target else {})})
        blob.extend(b)
        return len(views) - 1

    def accessor(a, ctype, kind, target, norm=False, mm=False):
        d = {'bufferView': view(a.tobytes(), target), 'componentType': ctype, 'count': len(a), 'type': kind}
        if norm:
            d['normalized'] = True
        if mm:
            d['min'] = [float(x) for x in a.min(0)]; d['max'] = [float(x) for x in a.max(0)]
        acc.append(d)
        return len(acc) - 1

    def material(name):
        if name in mi:
            return mi[name]
        m = {'name': name}
        if name == 'parts':
            t = np.zeros((1, len(NAMES), 3), np.uint8)
            for i, n in enumerate(NAMES):
                t[0, i] = (255, round(PARTS[n][3] * 255), round(PARTS[n][4] * 255))
            t = np.repeat(np.repeat(t, 4, 0), 4, 1)
            images.append({'bufferView': view(_png(t)), 'mimeType': 'image/png', 'name': 'parts_rough_metal'}); textures.append({'source': len(images) - 1, 'sampler': 0})
            m['pbrMetallicRoughness'] = {'baseColorFactor': [1, 1, 1, 1], 'metallicRoughnessTexture': {'index': len(textures) - 1}}
        else:
            c, r, q = MATS.get(name, ((1, 1, 1, 1), .5, 0))
            m['pbrMetallicRoughness'] = {'baseColorFactor': list(c), 'roughnessFactor': r, 'metallicFactor': q}
            if c[3] < 1:
                m['alphaMode'] = 'BLEND'
        mats.append(m); mi[name] = len(mats) - 1
        return mi[name]

    ms, nodes = [], []
    for name, parts in meshes.items():
        prims = []
        for mat, V, N, T, C, UV in parts:
            if not len(T):
                continue
            at = {'POSITION': accessor(V.astype('<f4'), 5126, 'VEC3', 34962, mm=True), 'NORMAL': accessor(N.astype('<f4'), 5126, 'VEC3', 34962)}
            if C is not None:
                c = np.clip(np.round(C * 255), 0, 255).astype(np.uint8)
                at['COLOR_0'] = accessor(c, 5121, 'VEC4', 34962, norm=True)
            if UV is not None:
                at['TEXCOORD_0'] = accessor(UV.astype('<f4'), 5126, 'VEC2', 34962)
            small = len(V) < 65535
            ix = accessor(T.reshape(-1).astype('<u2' if small else '<u4'), 5123 if small else 5125, 'SCALAR', 34963)
            prims.append({'attributes': at, 'indices': ix, 'material': material(mat)})
        ms.append({'name': name, 'primitives': prims}); nodes.append({'name': name, 'mesh': len(ms) - 1})
    while len(blob) % 4:
        blob.append(0)
    g = {'asset': {'version': '2.0', 'generator': 'carbuilder'}, 'scene': 0, 'scenes': [{'nodes': list(range(len(nodes)))}], 'nodes': nodes, 'meshes': ms,
         'materials': mats, 'accessors': acc, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}
    if images:
        g['images'] = images; g['textures'] = textures; g['samplers'] = [{'magFilter': 9728, 'minFilter': 9728, 'wrapS': 33071, 'wrapT': 33071}]
    if extras:
        g['scenes'][0]['extras'] = extras
    j = json.dumps(g, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(j) + 8 + len(blob)))
        f.write(struct.pack('<II', len(j), 0x4E4F534A) + j)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + bytes(blob))
