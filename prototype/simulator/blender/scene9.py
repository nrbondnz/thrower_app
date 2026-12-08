"""PROTOTYPE (round 9): one photo-real frame in Blender (Cycles, CPU).

  blender -b --factory-startup -P scene9.py -- spec.json

The spec (see shots.py) names the board textures (board_texture.py), the
HDRI and where its sun should come from, the camera and the knives. Writes
<out>/<name>.npy (linear RGB float16, top row first: the renderer-blind
input of post9.py) and <out>/<name>.json (the answer key, from the scene's
geometry: the knife's axis meets the board's face at the entry point, the
cut is the knife's section in the face plane, rings from the painted radii).

Scene (metres, Z up): the board's face is the plane y = 0, facing -Y, its
paint centre at (0, 0, H); u = +X, v = +Z on the face. The fence is behind
it, the camera in front (y < 0). Nothing here imports the app (lib/).
"""
import json
import math
import os
import sys
import time

import bmesh
import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

ASSETS = os.environ.get("SIM_ASSETS", "C:/dev/tools/sim-assets")
T0 = time.time()
spec = json.load(open(sys.argv[sys.argv.index("--") + 1]))
OUT = spec["out"]
NAME = spec["name"]
os.makedirs(OUT, exist_ok=True)
H = spec.get("boardHeight", 1.5)
THICK = 0.13

# ---------------------------------------------------------------- materials
def img(path, colour=False):
    im = bpy.data.images.load(path, check_existing=True)
    im.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    return im


def new_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    return m, nt, bsdf


def tex(nt, path, colour, vec=None, proj="FLAT"):
    n = nt.nodes.new("ShaderNodeTexImage")
    n.image = img(path, colour)
    n.projection = proj
    if proj == "BOX":
        n.projection_blend = 0.25
    if vec is not None:
        nt.links.new(vec, n.inputs["Vector"])
    return n


def uv_scaled(nt, scale, rot=0.0):
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale[0], scale[1], 1)
    mp.inputs["Rotation"].default_value = (0, 0, rot)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])
    return mp.outputs["Vector"]


def obj_scaled(nt, scale):
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    return mp.outputs["Vector"]


def normal_map(nt, tex_node, strength):
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = strength
    nt.links.new(tex_node.outputs["Color"], nm.inputs["Color"])
    return nm


def pbr(name, folder, prefix, scale, colour_gain=1.0, rough_add=0.0, normal_strength=1.0, rot=0.0):
    """A Poly Haven texture set on the object's UVs."""
    m, nt, b = new_mat(name)
    v = uv_scaled(nt, scale, rot)
    d = tex(nt, f"{folder}/{prefix}_diff_2k.jpg", True, v)
    if colour_gain != 1.0:
        g = nt.nodes.new("ShaderNodeMixRGB")
        g.blend_type = "MULTIPLY"
        g.inputs["Fac"].default_value = 1.0
        g.inputs["Color2"].default_value = (colour_gain,) * 3 + (1,)
        nt.links.new(d.outputs["Color"], g.inputs["Color1"])
        nt.links.new(g.outputs["Color"], b.inputs["Base Color"])
    else:
        nt.links.new(d.outputs["Color"], b.inputs["Base Color"])
    r = tex(nt, f"{folder}/{prefix}_rough_2k.jpg", False, v)
    if rough_add:
        ad = nt.nodes.new("ShaderNodeMath")
        ad.operation = "ADD"
        ad.use_clamp = True
        ad.inputs[1].default_value = rough_add
        nt.links.new(r.outputs["Color"], ad.inputs[0])
        nt.links.new(ad.outputs[0], b.inputs["Roughness"])
    else:
        nt.links.new(r.outputs["Color"], b.inputs["Roughness"])
    n = tex(nt, f"{folder}/{prefix}_nor_gl_2k.jpg", False, v)
    nt.links.new(normal_map(nt, n, normal_strength).outputs["Normal"], b.inputs["Normal"])
    return m


def face_material(bdir):
    m, nt, b = new_mat("face")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    alb = tex(nt, f"{bdir}/albedo.png", False, tc.outputs["UV"])
    nt.links.new(alb.outputs["Color"], b.inputs["Base Color"])
    rough = tex(nt, f"{bdir}/rough.png", False, tc.outputs["UV"])
    nt.links.new(rough.outputs["Color"], b.inputs["Roughness"])
    hgt = tex(nt, f"{bdir}/height.png", False, tc.outputs["UV"])
    nrm = tex(nt, f"{ASSETS}/tex/TreeEnd003/TreeEnd003_2K-JPG_NormalGL.jpg", False, tc.outputs["UV"])
    nm = normal_map(nt, nrm, 0.5)
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = 0.004
    nt.links.new(hgt.outputs["Color"], bump.inputs["Height"])
    nt.links.new(nm.outputs["Normal"], bump.inputs["Normal"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    b.inputs["Specular IOR Level"].default_value = 0.35
    return m


def steel_material(name, finish):
    """finish: stonewashed (random scratches, satin), ground (bevels), polished."""
    m, nt, b = new_mat(name)
    b.inputs["Metallic"].default_value = 1.0
    b.inputs["Base Color"].default_value = (0.58, 0.58, 0.6, 1)
    v = obj_scaled(nt, 9.0)
    if finish == "stonewashed":
        r = tex(nt, f"{ASSETS}/tex/Metal038/Metal038_2K-JPG_Roughness.jpg", False, v, "BOX")
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["To Min"].default_value = 0.26
        mr.inputs["To Max"].default_value = 0.48
        nt.links.new(r.outputs["Color"], mr.inputs["Value"])
        nt.links.new(mr.outputs["Result"], b.inputs["Roughness"])
        n = tex(nt, f"{ASSETS}/tex/Metal038/Metal038_2K-JPG_NormalGL.jpg", False, v, "BOX")
        nt.links.new(normal_map(nt, n, 0.35).outputs["Normal"], b.inputs["Normal"])
        # a few rust freckles
        rv = obj_scaled(nt, 14.0)
        rc = tex(nt, f"{ASSETS}/tex/rust_coarse_01/rust_coarse_01_diff_2k.jpg", True, rv, "BOX")
        nz = nt.nodes.new("ShaderNodeTexNoise")
        nz.inputs["Scale"].default_value = 160.0
        nt.links.new(rv, nz.inputs["Vector"])
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.68
        ramp.color_ramp.elements[1].position = 0.74
        nt.links.new(nz.outputs["Fac"], ramp.inputs["Fac"])
        mix = nt.nodes.new("ShaderNodeMixRGB")
        mix.inputs["Color1"].default_value = (0.58, 0.58, 0.6, 1)
        nt.links.new(ramp.outputs["Color"], mix.inputs["Fac"])
        nt.links.new(rc.outputs["Color"], mix.inputs["Color2"])
        nt.links.new(mix.outputs["Color"], b.inputs["Base Color"])
        inv = nt.nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1.0
        nt.links.new(ramp.outputs["Color"], inv.inputs[1])
        nt.links.new(inv.outputs[0], b.inputs["Metallic"])
    elif finish == "ground":
        b.inputs["Roughness"].default_value = 0.2
        b.inputs["Anisotropic"].default_value = 0.6
    else:
        b.inputs["Roughness"].default_value = 0.1
        b.inputs["Anisotropic"].default_value = 0.4
    return m


def coat_material():
    m, nt, b = new_mat("black_coat")
    b.inputs["Base Color"].default_value = (0.022, 0.022, 0.024, 1)
    b.inputs["Metallic"].default_value = 0.0
    b.inputs["Roughness"].default_value = 0.62
    b.inputs["Specular IOR Level"].default_value = 0.3
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 300.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    nt.links.new(nz.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def cord_material(rgb):
    m, nt, b = new_mat("cord")
    b.inputs["Base Color"].default_value = tuple(rgb) + (1,)
    b.inputs["Roughness"].default_value = 0.85
    b.inputs["Sheen Weight"].default_value = 0.3
    v = uv_scaled(nt, (1.0, 1.0), math.radians(45))
    c = tex(nt, f"{ASSETS}/tex/Rope001/Rope001_2K-JPG_Color.jpg", False, v)
    # the weave's light/dark pattern modulates the dye
    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs["Fac"].default_value = 0.85
    mix.inputs["Color1"].default_value = tuple(rgb) + (1,)
    nt.links.new(c.outputs["Color"], mix.inputs["Color2"])
    nt.links.new(mix.outputs["Color"], b.inputs["Base Color"])
    n = tex(nt, f"{ASSETS}/tex/Rope001/Rope001_2K-JPG_NormalGL.jpg", False, v)
    nt.links.new(normal_map(nt, n, 1.0).outputs["Normal"], b.inputs["Normal"])
    return m


# ---------------------------------------------------------------- the scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
board = json.load(open(f"{spec['board']}/board.json"))
PPM = board["pxPerMetre"]
PCX, PCY = board["paintCentrePx"]
NTEX = board["textureSize"]


def px_to_world(px, py, y=0.0):
    return Vector(((px - PCX) / PPM, y, H - (py - PCY) / PPM))


def make_board():
    cx, cy = board["outlineCentrePx"]
    rs = board["outlineRadiusPx"]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new()
    front, back, pts = [], [], []
    for k, r in enumerate(rs):
        a = math.radians(k)
        px, py = cx + r * math.cos(a), cy + r * math.sin(a)
        pts.append((px, py))
        front.append(bm.verts.new(px_to_world(px, py, 0.0)))
        back.append(bm.verts.new(px_to_world(px, py, THICK)))
    f = bm.faces.new(front[::-1])  # normal towards -Y
    f.material_index = 0
    for l in f.loops:
        i = front.index(l.vert)
        l[uv].uv = (pts[i][0] / NTEX, 1 - pts[i][1] / NTEX)
    fb = bm.faces.new(back)
    fb.material_index = 1
    n = len(rs)
    per = 0.0
    for k in range(n):
        j = (k + 1) % n
        q = bm.faces.new((front[k], front[j], back[j], back[k]))
        q.material_index = 1
        seg = (front[j].co - front[k].co).length
        for l in q.loops:
            idx = [front[k], front[j], back[j], back[k]].index(l.vert)
            s = per + (seg if idx in (1, 2) else 0)
            l[uv].uv = (s / 0.5, (THICK if idx >= 2 else 0) / 0.5)
        per += seg
    for l in fb.loops:
        l[uv].uv = (l.vert.co.x, l.vert.co.z)
    bm.normal_update()
    me = bpy.data.meshes.new("board")
    me.materials.append(face_material(spec["board"]))  # before to_mesh (keeps the face indices)
    me.materials.append(pbr("bark", f"{ASSETS}/tex/bark_brown_02", "bark_brown_02", (1, 1), 0.8))
    bm.to_mesh(me)
    ob = bpy.data.objects.new("board", me)
    scene.collection.objects.link(ob)
    return ob


def plane(name, size, loc, rot, mat):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = (size[0], size[1], 1)
    ob.data.materials.append(mat)
    # UVs in metres
    for l in ob.data.loops:
        co = ob.data.vertices[l.vertex_index].co
        ob.data.uv_layers.active.data[l.index].uv = ((co.x + 0.5) * size[0], (co.y + 0.5) * size[1])
    return ob


make_board()
fence = plane("fence", (8, 2.4), (0, THICK + 0.01, 1.2), (math.radians(90), 0, 0),
              pbr("fence", f"{ASSETS}/tex/weathered_plank_siding", "weathered_plank_siding", (1.0, 1.0), 1.0))
ground = plane("ground", (30, 30), (0, 0, 0), (0, 0, 0),
               pbr("ground", f"{ASSETS}/tex/wood_chips", "wood_chips", (0.6, 0.6), 0.9))


# ---------------------------------------------------------------- knives
KNIVES = {
    # length, blade length, point length, blade half-width, handle half-width, thickness, holes
    "steel": dict(L=0.255, Lb=0.125, Lp=0.085, wb=0.0165, wh=0.0115, t=0.0055, holes=[0.155, 0.178, 0.201, 0.224],
                  rh=0.0042),
    "cord": dict(L=0.235, Lb=0.11, Lp=0.075, wb=0.0155, wh=0.011, t=0.0045, holes=[], rh=0.0,
                 wrap=(0.122, 0.228)),
    "black": dict(L=0.300, Lb=0.150, Lp=0.100, wb=0.0190, wh=0.0130, t=0.0060, holes=[0.19, 0.218, 0.246, 0.274],
                  rh=0.0048),
}


def half_width(k, x):
    L, Lb, Lp, wb, wh = k["L"], k["Lb"], k["Lp"], k["wb"], k["wh"]
    if x <= Lp:
        return wb * (1 - (1 - x / Lp) ** 1.7)
    if x <= Lb:
        return wb
    if x <= Lb + 0.012:
        t = (x - Lb) / 0.012
        return wb + (wh - wb) * (t * t * (3 - 2 * t))
    if x <= L - wh:
        return wh
    d = x - (L - wh)
    return math.sqrt(max(wh * wh - d * d, 0.0)) * 0.98 + 0.0004


def make_knife(kind, name):
    k = KNIVES[kind]
    L, Lb, t = k["L"], k["Lb"], k["t"]
    te = 0.00035
    xs = sorted(set([0.0006 + i * 0.0015 for i in range(int((Lb + 0.015) / 0.0015))]
                    + [Lb + 0.015 + i * 0.004 for i in range(int((L - Lb - 0.015) / 0.004))]
                    + [L - k["wh"] + k["wh"] * (1 - math.cos(i / 10 * math.pi / 2)) for i in range(10)]
                    + [L - 0.0002]))
    bm = bmesh.new()
    rings = []
    for x in xs:
        w = half_width(k, x)
        tt = t * min(1.0, 0.25 + x / 0.035)
        if x <= Lb + 0.004:
            g = min(0.62 * w, 0.0085)
            e = te
        else:
            g = min(0.15 * w, 0.0012)  # handle: a small chamfer only
            e = tt * 0.6
        ys = [(-w, e), (-w + g, tt), (w - g, tt), (w, e)]
        top = [bm.verts.new((x, y, z / 2)) for y, z in ys]
        bot = [bm.verts.new((x, y, -z / 2)) for y, z in reversed(ys)]
        rings.append((x, top + bot))
    for (xa, ra), (xb, rb) in zip(rings, rings[1:]):
        blade = xa <= Lb + 0.004
        for i in range(8):
            j = (i + 1) % 8
            f = bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
            flat = i in (1, 5)  # the two flat faces (top spine, bottom spine)
            f.material_index = 0 if (flat or not blade) else 1
    bm.faces.new(rings[0][1][::-1]).material_index = 1
    bm.faces.new(rings[-1][1]).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    # materials before to_mesh, or the faces' material indices are dropped
    if kind == "steel":
        me.materials.append(steel_material("stonewash", "stonewashed"))
    elif kind == "black":
        me.materials.append(coat_material())
    else:
        me.materials.append(steel_material("satin", "stonewashed"))
    me.materials.append(steel_material("bevel", "ground"))
    bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = False
    # through-holes
    for hx in k["holes"]:
        bpy.ops.mesh.primitive_cylinder_add(radius=k["rh"], depth=0.05, location=(hx, 0, 0), vertices=32)
        cut = bpy.context.active_object
        mod = ob.modifiers.new("hole", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = "EXACT"
        mod.object = cut
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.data.objects.remove(cut)
    # the hole walls come from the cutters (no material): give them the flat finish, drop extra slots
    for p in me.polygons:
        if p.material_index > 1:
            p.material_index = 0
    while len(me.materials) > 2:
        me.materials.pop()
    parts = [ob]
    if "wrap" in k:
        xa, xb = k["wrap"]
        bm = bmesh.new()
        uvl = bm.loops.layers.uv.new()
        ry, rz = k["wh"] + 0.0022, t / 2 + 0.0032
        nseg, rings = 24, []
        for i in range(int((xb - xa) / 0.003) + 1):
            x = xa + i * 0.003
            taper = min(1.0, (x - xa) / 0.004 + 0.4, (xb - x) / 0.004 + 0.4)
            ring = []
            for s in range(nseg):
                a = 2 * math.pi * s / nseg
                c, sn = math.cos(a), math.sin(a)
                # superellipse cross-section: flattish, rounded
                yy = ry * taper * math.copysign(abs(c) ** 0.6, c)
                zz = rz * taper * math.copysign(abs(sn) ** 0.6, sn)
                ring.append(bm.verts.new((x, yy, zz)))
            rings.append((x, ring))
        for (xa_, ra), (xb_, rb) in zip(rings, rings[1:]):
            for s in range(nseg):
                j = (s + 1) % nseg
                f = bm.faces.new((ra[s], ra[j], rb[j], rb[s]))
                for l, (xx, ss) in zip(f.loops, ((xa_, s), (xa_, s + 1), (xb_, s + 1), (xb_, s))):
                    l[uvl].uv = (xx / 0.022, ss / nseg * 2 * (ry + rz) * 2 / 0.022)
        bm.faces.new(rings[0][1][::-1])
        bm.faces.new(rings[-1][1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        wme = bpy.data.meshes.new(name + "_wrap")
        bm.to_mesh(wme)
        for p in wme.polygons:
            p.use_smooth = True
        wob = bpy.data.objects.new(name + "_wrap", wme)
        scene.collection.objects.link(wob)
        wme.materials.append(cord_material(spec.get("cordColour", [0.035, 0.04, 0.03])))
        wob.parent = ob
        parts.append(wob)
    return ob, parts


def place(ob, kn):
    """Entry point on the face (u, v); the handle leans `pitch` from square,
    towards `toward` (0 = +u, 90 = up); `depth` of the tip along the axis."""
    n = Vector((0, -1, 0))
    U, V = Vector((1, 0, 0)), Vector((0, 0, 1))
    p, tw = math.radians(kn["pitch"]), math.radians(kn["toward"])
    a = (n * math.cos(p) + (U * math.cos(tw) + V * math.sin(tw)) * math.sin(p)).normalized()
    up = V - a * V.dot(a)
    if up.length < 1e-6:
        up = U - a * U.dot(a)
    b0 = up.normalized()
    c0 = a.cross(b0)
    r = math.radians(kn.get("roll", 0.0))
    b = b0 * math.cos(r) + c0 * math.sin(r)
    c = a.cross(b)
    E = Vector((kn["u"], 0.0, H + kn["v"]))
    tip = E - a * kn["depth"]
    M = Matrix(((a.x, b.x, c.x, tip.x), (a.y, b.y, c.y, tip.y), (a.z, b.z, c.z, tip.z), (0, 0, 0, 1)))
    ob.matrix_world = M
    return E, a


# ---------------------------------------------------------------- light
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
wn = world.node_tree
bg = wn.nodes["Background"]
env = wn.nodes.new("ShaderNodeTexEnvironment")
hdr_path = f"{ASSETS}/hdri/{spec['hdri']}_2k.hdr"
env.image = bpy.data.images.load(hdr_path)
tc = wn.nodes.new("ShaderNodeTexCoord")
mp = wn.nodes.new("ShaderNodeMapping")
mp.vector_type = "VECTOR"
wn.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
wn.links.new(mp.outputs["Vector"], env.inputs["Vector"])
wn.links.new(env.outputs["Color"], bg.inputs["Color"])
bg.inputs["Strength"].default_value = spec.get("hdriStrength", 1.0)

# where the HDRI's sun is (brightest spot), and the rotation that puts it
# where the spec wants it (azimuth from the board: 0 = from the camera's side,
# +90 = from the right as the camera sees it; optional new elevation)
im = env.image
W_, H_ = im.size
px = np.empty(W_ * H_ * 4, np.float32)
im.pixels.foreach_get(px)
px = px.reshape(H_, W_, 4)
lum = px[..., 0] * 0.2126 + px[..., 1] * 0.7152 + px[..., 2] * 0.0722
yb, xb = np.unravel_index(int(lum.argmax()), lum.shape)  # row 0 = bottom
u_, v_ = (xb + 0.5) / W_, (yb + 0.5) / H_
phi_img, el_img = (0.5 - u_) * 2 * math.pi, (v_ - 0.5) * math.pi
sun_az = math.radians(spec.get("sunAzimuth", 60.0))
el_w = math.radians(spec["sunElevation"]) if "sunElevation" in spec else el_img
toward = Vector((math.sin(sun_az), -math.cos(sun_az), 0.0))
phi_w = math.atan2(toward.y, toward.x)
axis = Vector((-math.sin(phi_w), math.cos(phi_w), 0.0))
R = Matrix.Rotation(phi_img - phi_w, 4, "Z") @ Matrix.Rotation(el_w - el_img, 4, axis)
mp.inputs["Rotation"].default_value = R.to_euler("XYZ")
sun_world = Vector((math.cos(el_w) * math.cos(phi_w), math.cos(el_w) * math.sin(phi_w), math.sin(el_w)))
world.cycles.sampling_method = "MANUAL"
world.cycles.sample_map_resolution = 2048

# Floodlights (night, Nigel 2026-12-09: always behind the throwers): spec
# "floods" = [{"at": [x, y, z] metres (board at the origin facing -y, the
# throwers on the -y side), "power" W, "size" m (soft shadows), "spreadDeg",
# "color"}], each a spot aimed at the board's centre. With floods, set a dim
# "hdriStrength" for the night sky.
for i, fl in enumerate(spec.get("floods", [])):
    ld = bpy.data.lights.new(f"flood{i}", "SPOT")
    ld.energy = fl.get("power", 3000.0)
    ld.spot_size = math.radians(fl.get("spreadDeg", 70.0))
    ld.spot_blend = 0.4
    ld.shadow_soft_size = fl.get("size", 0.15)
    ld.color = fl.get("color", (1.0, 0.86, 0.68))
    lo = bpy.data.objects.new(f"flood{i}", ld)
    scene.collection.objects.link(lo)
    lo.location = Vector(fl["at"])
    lo.rotation_euler = (Vector((0.0, 0.0, H)) - lo.location).to_track_quat("-Z", "Y").to_euler()

# ---------------------------------------------------------------- camera
cam_spec = spec["camera"]
cd = bpy.data.cameras.new("cam")
cd.sensor_fit = "HORIZONTAL"
cd.sensor_width = 2 * 26.0 * math.tan(math.radians(cam_spec.get("hfov", 66.0)) / 2)
cd.lens = 26.0
cam = bpy.data.objects.new("cam", cd)
scene.collection.objects.link(cam)
scene.camera = cam
yaw = math.radians(cam_spec.get("yaw", 0.0))
d = cam_spec.get("distance", 3.0)
cam.location = Vector((d * math.sin(yaw), -d * math.cos(yaw), cam_spec.get("height", 1.4)))
aim = Vector(cam_spec.get("aim", (0.0, 0.0, H)))
cam.rotation_euler = (aim - cam.location).to_track_quat("-Z", "Y").to_euler()

rs_ = scene.render
rs_.engine = "CYCLES"
rs_.resolution_x, rs_.resolution_y = spec.get("resolution", (1920, 1080))
rs_.resolution_percentage = 100
cy = scene.cycles
cy.device = "CPU"
# SIM_THREADS=N: cap the CPU threads (a laptop rendering overnight, 2026-12-09).
if os.environ.get("SIM_THREADS"):
    rs_.threads_mode = "FIXED"
    rs_.threads = int(os.environ["SIM_THREADS"])
# GPU (desktop, 2026-12-08): spec "device" or env SIM_DEVICE = OPTIX | CUDA. Default CPU.
_dev = str(spec.get("device", os.environ.get("SIM_DEVICE", "CPU"))).upper()
if _dev in ("OPTIX", "CUDA"):
    _prefs = bpy.context.preferences.addons["cycles"].preferences
    _prefs.compute_device_type = _dev
    _prefs.refresh_devices()
    _gpus = [d for d in _prefs.devices if d.type == _dev]
    for d in _prefs.devices:
        d.use = d.type == _dev
    if _gpus:
        cy.device = "GPU"
        print(f"[scene9] GPU {_dev}: {', '.join(d.name for d in _gpus)}", flush=True)
    else:
        print(f"[scene9] no {_dev} device; staying on CPU", flush=True)
cy.samples = spec.get("samples", 128)
cy.use_adaptive_sampling = True
cy.adaptive_threshold = 0.02
cy.use_denoising = True
cy.denoiser = "OPENIMAGEDENOISE"
cy.max_bounces = 8
cy.glossy_bounces = 4
cy.transmission_bounces = 2
cy.caustics_reflective = False
cy.caustics_refractive = False
cy.sample_clamp_indirect = 20.0
cy.seed = spec.get("seed", 0)
rs_.image_settings.file_format = "OPEN_EXR"
rs_.image_settings.color_depth = "16"
rs_.image_settings.exr_codec = "ZIP"
rs_.film_transparent = False


def set_border(box):
    """Render only this box (px, top-left origin); the rest comes from a before frame."""
    if box is None:
        rs_.use_border = False
        return
    x0, y0, x1, y1 = box
    rs_.use_border, rs_.use_crop_to_border = True, False
    rs_.border_min_x, rs_.border_max_x = x0 / rs_.resolution_x, x1 / rs_.resolution_x
    rs_.border_min_y, rs_.border_max_y = 1 - y1 / rs_.resolution_y, 1 - y0 / rs_.resolution_y


# ---------------------------------------------------------------- knives in
edges = board["ringEdgesMetres"]


def ring_of(r):
    for i, e in enumerate(edges):
        if r <= e:
            return 5 - i
    return 0


def to_px(p):
    q = world_to_camera_view(scene, cam, p)
    return [q.x * rs_.resolution_x, (1 - q.y) * rs_.resolution_y]


def knives_in(knives):
    key_knives, objs = [], []
    for i, kn in enumerate(knives):
        ob, parts = make_knife(kn["type"], f"knife{i}")
        objs += parts
        E, a = place(ob, kn)
        bpy.context.view_layer.update()
        # the cut: the knife's section in the face plane
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        bm.transform(ob.matrix_world)
        res = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, 0),
                                     plane_no=(0, 1, 0))
        cut = [v.co.copy() for v in res["geom_cut"] if isinstance(v, bmesh.types.BMVert)]
        outside = [ob.matrix_world @ v.co for v in ob.data.vertices if (ob.matrix_world @ v.co).y < -1e-5]
        bm.free()
        rad = [math.hypot(p.x, p.z - H) for p in cut]
        r_e = math.hypot(E.x, E.z - H)
        fp = [to_px(p) for p in outside]
        xs_, ys_ = [p[0] for p in fp], [p[1] for p in fp]
        far = max(cut, key=lambda p: math.hypot(p.x, p.z - H)) if cut else None
        near = min(cut, key=lambda p: math.hypot(p.x, p.z - H)) if cut else None
        key_knives.append({
            "type": kn["type"], "spec": kn,
            "entryWorld": list(E), "entryPx": to_px(E),
            "entryRadiusMetres": r_e, "ringAtEntry": ring_of(r_e),
            "cutPx": [to_px(p) for p in cut[:: max(1, len(cut) // 16)]],
            "cutEndsPx": [to_px(near), to_px(far)] if cut else None,
            "cutMinRadiusMetres": min(rad) if rad else None,
            "cutMaxRadiusMetres": max(rad) if rad else None,
            "ringByCut": ring_of(min(rad)) if rad else None,
            "lineTouch": (ring_of(min(rad)) != ring_of(max(rad))) if rad else False,
            "footprintPx": [min(xs_), min(ys_), max(xs_), max(ys_)] if fp else None,
            "handleEndPx": to_px(E + a * (KNIVES[kn["type"]]["L"] - kn["depth"])),
        })
    return key_knives, objs


bpy.context.view_layer.update()  # the camera's matrix, or every ring edge lands on y = 540
centre_px = world_to_camera_view(scene, cam, Vector((0, 0, H)))
ring_px = []
for e in edges:
    pts = []
    for k in range(0, 360, 10):
        p = Vector((e * math.cos(math.radians(k)), 0, H + e * math.sin(math.radians(k))))
        pts.append(to_px(p))
    ring_px.append(pts)

# ---------------------------------------------------------------- render
t_setup = time.time() - T0
frames = spec.get("frames") or [{"name": NAME, "knives": spec.get("knives", []), "border": spec.get("border")}]
for fr in frames:
    t0 = time.time()
    name = fr["name"]
    try:
        key_knives, objs = knives_in(fr.get("knives", []))
        box = fr.get("border")
        set_border(box)
        exr = f"{OUT}/{name}.exr"
        rs_.filepath = exr
        t1 = time.time()
        bpy.ops.render.render(write_still=True)
        t_render = time.time() - t1
        ex = bpy.data.images.load(exr)
        w_, h_ = ex.size
        pix = np.empty(w_ * h_ * 4, np.float32)
        ex.pixels.foreach_get(pix)
        pix = pix.reshape(h_, w_, 4)[::-1, :, :3]
        if box is not None:  # keep only the box
            x0, y0, x1, y1 = [int(round(v)) for v in box]
            pix = pix[y0:y1, x0:x1]
        np.save(f"{OUT}/{name}.npy", pix.astype(np.float16))
        bpy.data.images.remove(ex)
        os.remove(exr)
        key = {
            "format": "sim-blender-key/0", "name": name, "spec": {k: v for k, v in spec.items() if k != "frames"},
            "frame": fr, "resolution": [rs_.resolution_x, rs_.resolution_y], "box": box,
            "board": {k: board[k] for k in ("style", "seed", "targetRadiusMetres", "ringEdgesMetres",
                                            "ringEdgesFraction")},
            "boardCentrePx": [centre_px.x * rs_.resolution_x, (1 - centre_px.y) * rs_.resolution_y],
            "ringEdgesPx": ring_px,
            "sunWorld": list(sun_world), "sunElevationDeg": math.degrees(el_w),
            "hdriSunElevationDeg": math.degrees(el_img),
            "knives": key_knives,
            "timing": {"setupSeconds": round(t_setup, 1), "renderSeconds": round(t_render, 1),
                       "threads": rs_.threads, "samples": cy.samples},
        }
        json.dump(key, open(f"{OUT}/{name}.json", "w"), indent=1)
        print("RENDERED", name, "render s", round(t_render, 1), "setup s", round(t_setup, 1), flush=True)
        for o in objs:
            bpy.data.objects.remove(o, do_unlink=True)
    except Exception as e:  # keep going: one bad frame must not stop the set
        import traceback
        traceback.print_exc()
        print("FAILED", name, repr(e), flush=True)
        for o in list(bpy.data.objects):
            if o.name.startswith("knife"):
                bpy.data.objects.remove(o, do_unlink=True)
