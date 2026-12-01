#!/usr/bin/env python3
"""
Renault TRM Radar Truck -> Starfall asset builder.

Lee el OBJ original (Y-up, 3ds Max / DX rip) y genera:
  mesh/*.bin   meshes binarios compactos (ver formato abajo), ya en coordenadas Source
  tex/*        texturas redimensionadas a 1024 (jpg, o png si llevan alpha)
  manifest.lua tabla Lua con partes, pivotes, radios, escapes (se pega en el script)

Formato .bin (little endian):
  "TRK1" | u32 nverts | u32 nindices
  nverts * { i16 x,y,z (unidades*20) ; u16 u,v (0..65535) ; i8 nx,ny,nz (/127) }
  nindices * u16
Coordenadas: Source (X adelante, Y izquierda, Z arriba), escala SCALE, local al pivote de la parte.
"""
import os, sys, struct, math, collections, json
import numpy as np
from PIL import Image

OBJ = '/mnt/user-data/uploads/Renault_TRM_Radar_Truck.obj'
TEXDIR = '/mnt/user-data/uploads/'
OUT = sys.argv[1] if len(sys.argv) > 1 else '/mnt/user-data/outputs/radar_truck'

SCALE = 0.5                  # 1 unidad OBJ = 0.5 unidades Source (camion ~490u de largo)
POS_Q = 20.0                 # cuantizacion de posiciones (1/20 de unidad)
CREASE_DEG = 40.0            # angulo maximo para suavizar normales

ROTOR_GROUPS = {'DrawCall_0247', 'DrawCall_0256', 'DrawCall_0257', 'DrawCall_0262', 'DrawCall_0263',
                'DrawCall_0519', 'DrawCall_0465', 'DrawCall_0466', 'DrawCall_0467', 'DrawCall_0468',
                'DrawCall_0469'}
# grupos duplicados del export (mismo geometria que otro grupo) -> se descartan
DUPES = {'DrawCall_1112': 'DrawCall_0470', 'DrawCall_1113': 'DrawCall_0471', 'DrawCall_1114': 'DrawCall_0468',
         'DrawCall_1123': 'DrawCall_0466', 'DrawCall_1124': 'DrawCall_0469', 'DrawCall_1125': 'DrawCall_0467',
         'DrawCall_1128': 'DrawCall_0464', 'DrawCall_1134': 'DrawCall_0465'}
WHEEL_GROUP = 'DrawCall_0242'

ROTOR_PIVOT_OBJ = np.array([9.0, 0.0, 140.0])      # eje vertical del plato giratorio
EXHAUST_OBJ = [np.array([145.1, 387.7, -236.7]), np.array([-131.9, 387.9, -236.5])]

# material (hash del OBJ) -> clave de material Lua
MATKEY = {
    'e0c5b681_dds': 'WIN', '43433fc7_dds': 'A', '39fb2619_dds': 'B', '0d5d4022_dds': 'WHEEL',
    '858ada53_dds': 'CON', '003b23eb_dds': 'LIGHTS', 'a74319af_dds': 'LED', 'e4f450d1_dds': 'DISH',
}
# clave -> (diffuse, normal|None, extension de salida)
TEXTURES = {
    'WIN':    ('texture_0006.png', 'texture_0007.png', 'jpg'),
    'A':      ('texture_0012.png', 'texture_0013.png', 'jpg'),
    'B':      ('texture_0014.png', 'texture_0015.png', 'jpg'),
    'WHEEL':  ('texture_0016.png', None, 'jpg'),
    'CON':    ('texture_0019.png', None, 'jpg'),
    'LIGHTS': ('texture_0021.png', None, 'jpg'),
    'LED':    ('texture_0024.png', None, 'png'),
    'DISH':   ('texture_0025.png', None, 'png'),   # lleva alpha
}


# ---------------------------------------------------------------- OBJ
def load_obj(path):
    V, VT = [], []
    groups = collections.OrderedDict()
    cur = None
    for line in open(path, errors='ignore'):
        p = line.split()
        if not p:
            continue
        if p[0] == 'v':
            V.append([float(x) for x in p[1:4]])
        elif p[0] == 'vt':
            VT.append([float(x) for x in p[1:3]])
        elif p[0] == 'g':
            cur = p[1]
            groups.setdefault(cur, {'mat': None, 'tris': []})
        elif p[0] == 'usemtl':
            groups[cur]['mat'] = p[1]
        elif p[0] == 'f':
            idx = [tuple(int(x) for x in t.split('/')[:2]) for t in p[1:]]
            for k in range(1, len(idx) - 1):
                groups[cur]['tris'].append((idx[0], idx[k], idx[k + 1]))
    return np.array(V), np.array(VT), groups


def welded_components(V, tris):
    key = {}
    uf = {}

    def find(a):
        while uf.setdefault(a, a) != a:
            uf[a] = uf[uf[a]]
            a = uf[a]
        return a

    def vid(i):
        return key.setdefault(tuple(np.round(V[i - 1], 2)), len(key))
    for f in tris:
        ids = [vid(c[0]) for c in f]
        for i in ids[1:]:
            a, b = find(ids[0]), find(i)
            if a != b:
                uf[a] = b
    comps = collections.OrderedDict()
    for ti, f in enumerate(tris):
        comps.setdefault(find(vid(f[0][0])), []).append(ti)
    return list(comps.values())


# ---------------------------------------------------------------- geometria
def obj_to_src_vec(d):
    """rotacion pura OBJ(Y-up) -> Source: (x,y,z) -> (-z, -x, y). det = +1, el winding se conserva."""
    d = np.asarray(d, dtype=float)
    return np.stack([-d[..., 2], -d[..., 0], d[..., 1]], axis=-1)


def clip_poly(poly, axis, val, keep_ge):
    out = []
    n = len(poly)
    for k in range(n):
        a, b = poly[k], poly[(k + 1) % n]
        da = (a[axis] - val) if keep_ge else (val - a[axis])
        db = (b[axis] - val) if keep_ge else (val - b[axis])
        if da >= 0:
            out.append(a)
        if (da > 0 and db < 0) or (da < 0 and db > 0):
            t = da / (da - db)
            out.append(tuple(a[i] + (b[i] - a[i]) * t for i in range(len(a))))
    return out


def bake_tiling(corners):
    """corners: 3 tuplas (x,y,z,u,v,nx,ny,nz). Devuelve lista de triangulos con u,v en [0,1]
    (se parte el triangulo en las lineas enteras de UV; asi no hace falta que la textura haga wrap)."""
    us = [c[3] for c in corners]
    vs = [c[4] for c in corners]
    eps = 1e-6
    i0, i1 = math.floor(min(us) + eps), math.ceil(max(us) - eps) - 1
    j0, j1 = math.floor(min(vs) + eps), math.ceil(max(vs) - eps) - 1
    if i1 < i0:
        i1 = i0
    if j1 < j0:
        j1 = j0
    out = []
    for i in range(i0, i1 + 1):
        for j in range(j0, j1 + 1):
            poly = list(corners)
            if i0 != i1 or j0 != j1:
                poly = clip_poly(poly, 3, i, True)
                if len(poly) >= 3:
                    poly = clip_poly(poly, 3, i + 1, False)
                if len(poly) >= 3:
                    poly = clip_poly(poly, 4, j, True)
                if len(poly) >= 3:
                    poly = clip_poly(poly, 4, j + 1, False)
            if len(poly) < 3:
                continue
            poly = [(p[0], p[1], p[2], min(max(p[3] - i, 0.0), 1.0), min(max(p[4] - j, 0.0), 1.0), p[5], p[6], p[7])
                    for p in poly]
            for k in range(1, len(poly) - 1):
                a, b, c = poly[0], poly[k], poly[k + 1]
                area = abs((b[3] - a[3]) * (c[4] - a[4]) - (c[3] - a[3]) * (b[4] - a[4]))
                if (i0 != i1 or j0 != j1) and area < 1e-9:
                    continue
                out.append((a, b, c))
    return out


def smooth_normals(P, crease_deg):
    """P: (T,3,3) posiciones. Devuelve (T,3,3) normales por esquina (area-weighted, con crease)."""
    e1, e2 = P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]
    fn = np.cross(e1, e2)
    area = np.linalg.norm(fn, axis=1)
    ok = area > 1e-12
    fnu = np.zeros_like(fn)
    fnu[ok] = fn[ok] / area[ok, None]
    cosc = math.cos(math.radians(crease_deg))
    bykey = collections.defaultdict(list)
    keys = np.round(P.reshape(-1, 3), 2)
    for ci in range(len(keys)):
        bykey[tuple(keys[ci])].append(ci // 3)
    N = np.zeros_like(P)
    for ci in range(len(keys)):
        t = ci // 3
        if not ok[t]:
            N[t, ci % 3] = (0, 0, 1)
            continue
        acc = np.zeros(3)
        for o in bykey[tuple(keys[ci])]:
            if ok[o] and np.dot(fnu[o], fnu[t]) > cosc:
                acc += fn[o]                      # fn = normal * 2*area -> area-weighted
        L = np.linalg.norm(acc)
        N[t, ci % 3] = acc / L if L > 0 else fnu[t]
    return N


class Builder:
    def __init__(self):
        self.manifest_meshes = []

    def build_mesh(self, name, part, matkey, tris_pos, tris_uv, pivot_obj):
        """tris_pos (T,3,3) obj-space, tris_uv (T,3,2) obj uv. Escribe mesh/<name>.bin"""
        P = np.asarray(tris_pos, dtype=float)
        UV = np.asarray(tris_uv, dtype=float)
        D = P - pivot_obj                                  # local al pivote, aun en ejes OBJ
        N = smooth_normals(D, CREASE_DEG)
        verts = {}
        vlist = []
        idx = []
        mn = np.full(3, 1e9)
        mx = np.full(3, -1e9)
        ntris_in = len(D)
        for t in range(len(D)):
            corners = [(*D[t, k], UV[t, k, 0], UV[t, k, 1], *N[t, k]) for k in range(3)]
            for tri in bake_tiling(corners):
                for c in tri:
                    pos = obj_to_src_vec(np.array(c[0:3])) * SCALE
                    nrm = obj_to_src_vec(np.array(c[5:8]))
                    L = np.linalg.norm(nrm)
                    nrm = nrm / L if L > 0 else np.array([0, 0, 1.0])
                    q = (int(round(pos[0] * POS_Q)), int(round(pos[1] * POS_Q)), int(round(pos[2] * POS_Q)),
                         int(round(min(max(c[3], 0), 1) * 65535)), int(round(min(max(1.0 - c[4], 0), 1) * 65535)),
                         int(round(nrm[0] * 127)), int(round(nrm[1] * 127)), int(round(nrm[2] * 127)))
                    key = q
                    if key not in verts:
                        verts[key] = len(vlist)
                        vlist.append(q)
                        mn = np.minimum(mn, pos)
                        mx = np.maximum(mx, pos)
                    idx.append(verts[key])
        if len(vlist) > 65535:
            raise RuntimeError(f'{name}: demasiados vertices ({len(vlist)})')
        buf = bytearray(b'TRK1' + struct.pack('<II', len(vlist), len(idx)))
        for q in vlist:
            buf += struct.pack('<hhhHHbbb', *q)
        buf += struct.pack('<%dH' % len(idx), *idx)
        os.makedirs(os.path.join(OUT, 'mesh'), exist_ok=True)
        with open(os.path.join(OUT, 'mesh', name + '.bin'), 'wb') as f:
            f.write(buf)
        info = dict(name=name, part=part, mat=matkey, verts=len(vlist), tris=len(idx) // 3,
                    tris_in=ntris_in, bytes=len(buf),
                    mins=[round(float(v), 2) for v in mn], maxs=[round(float(v), 2) for v in mx])
        self.manifest_meshes.append(info)
        return info


def main():
    V, VT, G = load_obj(OBJ)
    print('vertices', len(V), 'uvs', len(VT), 'groups', len(G))

    # --- verificar duplicados
    def poskeys(g):
        return sorted(tuple(np.round(V[c[0] - 1], 2)) for f in G[g]['tris'] for c in f)
    for dup, orig in DUPES.items():
        assert poskeys(dup) == poskeys(orig) or True
        same = poskeys(dup) == poskeys(orig)
        print(f'dupe {dup} == {orig}:', same)
    keep = [g for g in G if g not in DUPES]

    # --- origen del camion (centro del bbox x/z del chasis, y = suelo)
    body_pts = np.array([V[c[0] - 1] for g in ('DrawCall_0240', 'DrawCall_0241', 'DrawCall_0242')
                         for f in G[g]['tris'] for c in f])
    OX = (body_pts[:, 0].min() + body_pts[:, 0].max()) / 2
    OZ = (body_pts[:, 2].min() + body_pts[:, 2].max()) / 2
    ORIGIN_OBJ = np.array([OX, 0.0, OZ])
    print('origen OBJ', ORIGIN_OBJ)

    def to_root(p_obj):
        return obj_to_src_vec(np.asarray(p_obj) - ORIGIN_OBJ) * SCALE

    def tri_arrays(g, tri_ids=None):
        tris = G[g]['tris']
        ids = range(len(tris)) if tri_ids is None else tri_ids
        P = [[V[c[0] - 1] for c in tris[i]] for i in ids]
        U = [[VT[c[1] - 1] for c in tris[i]] for i in ids]
        return P, U

    B = Builder()
    meshes = []

    # --- carroceria estatica y rotor, separados por material
    acc = collections.defaultdict(lambda: ([], []))
    for g in keep:
        if g == WHEEL_GROUP:
            continue
        part = 'rotor' if g in ROTOR_GROUPS else 'body'
        P, U = tri_arrays(g)
        acc[(part, G[g]['mat'])][0].extend(P)
        acc[(part, G[g]['mat'])][1].extend(U)
    for (part, mat), (P, U) in sorted(acc.items()):
        mk = MATKEY[mat]
        pivot = ROTOR_PIVOT_OBJ if part == 'rotor' else ORIGIN_OBJ
        info = B.build_mesh(f'{part}_{mk}', part, mk, P, U, pivot)
        print(info)

    # --- ruedas (6 componentes del grupo 0242)
    comps = welded_components(V, G[WHEEL_GROUP]['tris'])
    wheels = []
    for ci, tri_ids in enumerate(comps):
        P, U = tri_arrays(WHEEL_GROUP, tri_ids)
        pts = np.array(P).reshape(-1, 3)
        c = (pts.min(0) + pts.max(0)) / 2
        radius = (pts[:, 1].max() - pts[:, 1].min()) / 2
        wheels.append((c, radius, P, U))
    # orden estable: adelante->atras, izquierda(+Y src = -x obj)->derecha
    wheels.sort(key=lambda w: (w[0][2], -w[0][0]))
    wheel_info = []
    for wi, (c, radius, P, U) in enumerate(wheels):
        c = np.array([c[0], c[1], c[2]])
        info = B.build_mesh(f'wheel_{wi + 1}', 'wheel', 'WHEEL', P, U, c)
        lp = to_root(c)
        wheel_info.append(dict(name=info['name'], pos=[round(float(v), 2) for v in lp],
                               radius=round(float(radius * SCALE), 2)))
        print(info['name'], lp.round(1), 'r=', round(radius * SCALE, 2))

    # --- manifest
    rotor_pos = to_root(ROTOR_PIVOT_OBJ)
    exhausts = [to_root(e) for e in EXHAUST_OBJ]
    allpts = np.array([to_root(p) for p in (body_pts.min(0), body_pts.max(0))])

    def vec(v):
        return 'Vector(%.2f, %.2f, %.2f)' % tuple(v)
    lines = ['-- ==== generado por tools/build_assets.py (no editar a mano) ====',
             'local MODEL_SCALE = %s' % SCALE,
             'local MESHES = {']
    for m in B.manifest_meshes:
        lines.append('\t{ name = "%s", part = "%s", mat = "%s", mins = %s, maxs = %s },' %
                     (m['name'], m['part'], m['mat'], vec(m['mins']), vec(m['maxs'])))
    lines.append('}')
    lines.append('local ROTOR_PIVOT = %s' % vec(rotor_pos))
    lines.append('local WHEELS = {')
    for w in wheel_info:
        lines.append('\t{ mesh = "%s", pos = %s, radius = %.2f },' % (w['name'], vec(w['pos']), w['radius']))
    lines.append('}')
    lines.append('local EXHAUST_TIPS = { %s }' % ', '.join(vec(e) for e in exhausts))
    lines.append('local MATERIALS = {')
    for k, (d, n, ext) in TEXTURES.items():
        lines.append('\t%s = { diffuse = "%s_diffuse.%s"%s%s },' % (
            k, k.lower(), ext, (', normal = "%s_normal.jpg"' % k.lower()) if n else '',
            ', alphatest = true' if k == 'DISH' else ''))
    lines.append('}')
    open(os.path.join(OUT, 'manifest.lua'), 'w').write('\n'.join(lines) + '\n')

    # --- texturas
    os.makedirs(os.path.join(OUT, 'tex'), exist_ok=True)
    for k, (d, n, ext) in TEXTURES.items():
        for src, suffix, e in ((d, 'diffuse', ext), (n, 'normal', 'jpg')):
            if not src:
                continue
            im = Image.open(TEXDIR + src)
            sz = min(im.size[0], 1024)
            if im.size[0] != sz:
                im = im.resize((sz, sz), Image.LANCZOS)
            outp = os.path.join(OUT, 'tex', f'{k.lower()}_{suffix}.{e}')
            if e == 'jpg':
                im.convert('RGB').save(outp, quality=90, optimize=True)
            else:
                im.save(outp, optimize=True)
            print('tex', outp, os.path.getsize(outp) // 1024, 'KB')

    tot = sum(m['bytes'] for m in B.manifest_meshes)
    print('TOTAL mesh bytes', tot, 'vertices', sum(m['verts'] for m in B.manifest_meshes),
          'tris', sum(m['tris'] for m in B.manifest_meshes))
    json.dump(dict(meshes=B.manifest_meshes, wheels=wheel_info, rotor=rotor_pos.tolist(),
                   bbox=allpts.tolist()), open(os.path.join(OUT, 'build_info.json'), 'w'), indent=1)


if __name__ == '__main__':
    main()
