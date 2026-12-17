"""Build the jointed Dabing doll in Blender and bake the rest meshes for SceneKit.

Blender --background --factory-startup --python Tools/TypingIsland/Model/dabing.py
Optional -- /path/to/Dabing.blend saves the editable, textured Blender scene.
Units in this file are right-handed, +Y up, face toward +Z. Blender stores (x,-z,y).
"""
import math
import plistlib
import sys
from pathlib import Path
import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1] / "Resources"
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
scene = bpy.context.scene
parts = []
objects = {}
materials = {}
colors = {
    "wool": "cfc4c0", "cream": "ffedd7", "aqua": "a5d4e4", "scarf": "627da2",
    "nose": "8a4c32", "lip": "552a22", "brow": "6c402e", "rim": "683c2a",
    "iris": "452319", "pupil": "200f0a", "shine": "fffaf3", "mouth": "632c29",
    "tongue": "f48a85", "crease": "bd5354", "toe": "cfac91",
}
wools = {"wool", "cream", "aqua", "scarf", "nose"}
pi = math.pi
sin, cos = np.sin, np.cos


def linear(rgb):
    return tuple((v / 255.0) ** 2.2 for v in bytes.fromhex(rgb))


def material(key):
    if key in materials:
        return materials[key]
    m = bpy.data.materials.new(key)
    if bpy.app.version < (5, 0, 0):
        m.use_nodes = True
    m.diffuse_color = (*linear(colors[key]), 1)
    nt = m.node_tree
    shader = nt.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = m.diffuse_color
    shader.inputs["Roughness"].default_value = 0.82 if key in wools else 0.36
    if key in wools:
        tint = nt.nodes.new("ShaderNodeMixRGB")
        tint.blend_type = "MULTIPLY"
        tint.inputs[0].default_value = 1
        tint.inputs[2].default_value = m.diffuse_color
        vertex = nt.nodes.new("ShaderNodeVertexColor")
        vertex.layer_name = "Tint"
        ao = nt.nodes.new("ShaderNodeMixRGB")
        ao.blend_type = "MULTIPLY"
        ao.inputs[0].default_value = 1
        nt.links.new(tint.outputs[0], ao.inputs[1])
        nt.links.new(vertex.outputs[0], ao.inputs[2])
        nt.links.new(ao.outputs[0], shader.inputs["Base Color"])
        for name in ("Knit", "KnitNormal"):
            node = nt.nodes.new("ShaderNodeTexImage")
            node.image = bpy.data.images.load(str(ROOT / (name + ".png")), check_existing=True)
            if name == "Knit":
                nt.links.new(node.outputs["Color"], tint.inputs[1])
            else:
                node.image.colorspace_settings.name = "Non-Color"
                n = nt.nodes.new("ShaderNodeNormalMap")
                n.inputs["Strength"].default_value = 0.72
                nt.links.new(node.outputs[0], n.inputs["Color"])
                nt.links.new(n.outputs[0], shader.inputs["Normal"])
    materials[key] = m
    return m


def create(name, parent, origin, mesh=None):
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    if parent:
        obj.parent = objects[parent]
    obj.location = (origin[0], -origin[2], origin[1])
    objects[name] = obj
    data = dict(name=name, parent=parent, origin=list(origin))
    parts.append(data)
    return obj, data


def joint(name, parent, origin=(0, 0, 0)):
    obj, _ = create(name, parent, origin)
    obj.empty_display_type = "SPHERE"
    obj.empty_display_size = 0.055


def surface(name, parent, key, center, fn, tiles, cols, rows, tint=None):
    # Duplicate the UV seam, but evaluate central differences on the continuous surface.
    u, v = np.meshgrid(np.linspace(0, 1, cols + 1), np.linspace(0, 1, rows + 1))
    u = u.ravel()
    v = v.ravel()
    pos = np.stack(fn(u, v), axis=-1)
    eps = 1.e-5
    t = np.clip(v, eps * 5, 1 - eps * 5)
    def diff(a, b):
        return np.stack(a, axis=-1) - np.stack(b, axis=-1)
    du = diff(fn(u + eps, t), fn(u - eps, t))
    dv = diff(fn(u, t + eps), fn(u, t - eps))
    def unit(x):
        return x / np.maximum(np.linalg.norm(x, axis=1, keepdims=True), 1.e-12)
    norms = unit(np.cross(du, dv))
    uv = np.stack((u * tiles[0], v * tiles[1]), axis=1)
    rgb = np.ones_like(pos) if tint is None else tint(*pos.T)
    shade = np.clip(0.90 + 0.15 * norms[:, 1], 0.65, 1)[:, None] if key in wools else 1
    rgb = np.clip(rgb * shade, 0, 1)
    # A single interleaved buffer holds local vertices, normals, UVs, and ambient colour.
    buf = np.column_stack((pos, norms, uv, rgb, np.ones(len(pos)))).astype("<f4")
    assert np.isfinite(buf).all() and len(pos) < 65536
    a = np.arange((cols + 1) * rows).reshape(rows, -1)[:, :-1].ravel()
    b = a + cols + 1
    idx = np.column_stack((a, a + 1, b, a + 1, b + 1, b)).reshape(-1, 3).astype("<u2")
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(np.column_stack((pos[:, 0], -pos[:, 2], pos[:, 1])).tolist(), [], idx.tolist())
    mesh.update()
    mesh.polygons.foreach_set("use_smooth", np.ones(len(idx), dtype=bool))
    layer = mesh.uv_layers.new(name="UV")
    layer.data.foreach_set("uv", uv[idx.ravel()].astype("f").ravel())
    if key in wools:
        color = mesh.color_attributes.new("Tint", "FLOAT_COLOR", "POINT")
        color.data.foreach_set("color", buf[:, 8:].ravel())
    mesh.materials.append(material(key))
    _, data = create(name, parent, center, mesh)
    data.update(material=key, vertices=buf.tobytes(), indices=idx.tobytes())


def oval(name, parent, key, center, scale, tiles=None, deform=None, tint=None, segments=(32, 20)):
    rx, ry, rz = scale
    if tiles is None:
        tiles = (max(1, round(2 * pi * (rx+rz) * 0.5 / 0.68)), max(0.5, pi * ry / 0.60))
    def fn(u, v):
        theta, phi = 2*pi*(u-.5), pi*(v-.5)
        x, y, z = rx * sin(theta)*cos(phi), ry * sin(phi), rz * cos(theta)*cos(phi)
        if deform:
            x, y, z = deform(x, y, z)
        return x, y, z
    surface(name, parent, key, center, fn, tiles, *segments, tint)


def stroke(name, parent, key, positions, radius, segments=18):
    # Cubic Bezier tube. Points are in the parent's coordinate system.
    a, b, c, d = [np.array(point) for point in positions]
    def fn(u, v):
        t = v[:, None]
        p = (1-t)**3 * a + 3*(1-t)**2*t*b + 3*(1-t)*t**2*c + t**3*d
        dp = 3*(1-t)**2*(b-a) + 6*(1-t)*t*(c-b) + 3*t**2*(d-c)
        normal = np.column_stack((dp[:, 1], -dp[:, 0], np.zeros_like(u)))
        normal /= np.linalg.norm(normal, axis=1)[:, None]
        binormal = np.cross(dp, normal)
        binormal /= np.linalg.norm(binormal, axis=1)[:, None]
        angle = (2*pi*u)[:, None]
        width = radius*(.04 + .96*np.maximum(0, sin(pi*t))**.35)
        return tuple((p + width*(cos(angle)*normal + sin(angle)*binormal)).T)
    surface(name, parent, key, (0,0,0), fn, (1,1), 10, segments)


joint("Root", "")
joint("Chest", "Root", (0, .46, -.02))
joint("Head", "Chest", (0, 1.20, .06))
joint("Face", "Head", (0, .737, .015))

def facial_color(x, y, z):
    blush = np.exp(-((abs(x)-.606)/.148)**2 - ((y+.115)/.122)**2) * (z > 0)
    ao = np.exp(-((abs(x)-.415)/.183)**2 - ((y-.093)/.2)**2) * (z > 0)
    chin = np.exp(-(x/.545)**2 - ((y+.23)/.43)**2) * (z > 0)
    edge = np.clip((abs(x)-.78)*2.2, 0, .40)
    return (1 - .33 * ao - .36 * chin - edge)[:,None] * np.stack((1 + .08*blush, 1 - .66*blush, 1 - .64*blush), axis=1)


def torso_color(x, y, z):
    # Soft contact shadows of the scarf, shoulders and paws are baked into the wool.
    neck = np.clip((y-.26)*1.1, 0, .48)
    arms = np.exp(-((abs(x)-.50)/.22)**2 - ((y-.12)/.48)**2) * (z > 0)
    return np.repeat((1-neck-.39*arms)[:,None], 3, axis=1)

oval("HeadWool","Face","wool",(0,0,0), (1.006,.868,.807), (10,4.9),
     lambda x,y,z:(x*(1-.12*y), y, z*(1-.10*y)), facial_color, (84,54))
oval("Body","Chest","wool",(0,.452,0),(.702,.814,.562), (7,4),
     lambda x,y,z:(x*(1-.36*y),y,z*(1-.27*y)),tint=torso_color,segments=(48,30))
oval("Bib","Chest","aqua",(0,.57,.477),(.331,.47,.116),(3,2.1),
     lambda x,y,z:(x*(1+.76*y),y,z-.20*y))
oval("Seat","Root","wool",(0,.355,-.14),(.652,.36,.574),(6,2.35))
joint("Tail","Root",(-.39,.48,-.46))
oval("TailWool","Tail","wool",(-.49,.12,-.045),(.55,.135,.143),(2,1.7),
     lambda x,y,z:(x, y+.89*x*x-.17*x, z+.13*x))
oval("TailTip","Tail","aqua",(-.996,.464,-.112),(.173,.185,.164),(2,.9))

for side, s in (("L",-1),("R",1)):
    joint("Ear"+side,"Face",(s*.783,.478,.022))
    # Floppy ear with a convex blue lining, folded out from the crown.
    def ear(x,y,z):
        t = .5 - y/1.31
        return (x*(1+.56*t)+s*(.48*t+.11*sin(pi*t)), y-.46, z+.135*t+.072*sin(pi*t))
    oval("EarShell"+side,"Ear"+side,"wool",(0,0,0),(.252,.656,.199),(3,3.1),ear,segments=(36,32))
    oval("EarLining"+side,"Ear"+side,"aqua",(0,-.025,.095),(.183,.532,.126),(2,2.6),ear,segments=(36,28))
    joint("Eye"+side,"Face",(s*.413,.104,.703))
    oval("Ring"+side,"Eye"+side,"rim",(0,0,0),(.158,.181,.077))
    oval("EyeGlass"+side,"Eye"+side,"iris",(0,.005,.034),(.142,.162,.088))
    joint("Gaze"+side,"Eye"+side,(0,0,.085))
    oval("Pupil"+side,"Gaze"+side,"pupil",(0,.005,0),(.114,.128,.048))
    oval("Glint"+side,"Gaze"+side,"shine",(-.049,.062,.043),(.034,.034,.014),segments=(16,10))
    oval("Spark"+side,"Gaze"+side,"shine",(.062,.01,.041),(.014,.014,.009),segments=(14,8))
    stroke("Lash"+side,"Face","lip",[(s*x,y,z) for x,y,z in
           [(.277,.073,.792),(.349,.158,.779),(.47,.154,.725),(.565,.064,.672)]],.021)
    stroke("Brow"+side,"Face","brow",[(s*x,y,z) for x,y,z in
           [(.306,.378,.665),(.349,.465,.625),(.474,.454,.555),(.529,.341,.571)]],.027)
    # Shoulder lies inside the torso, forepaw swings about it, never about its own centre.
    joint("Arm"+side,"Chest",(s*.49,.83,.188))
    oval("Sleeve"+side,"Arm"+side,"wool",(0,-.371,0),(.202,.466,.201),(2,2.15),
         lambda x,y,z:(x+s*.08*(.18-y*y),y,z+.034*cos(5*y)))
    joint("Hand"+side,"Arm"+side,(0,-.852,.01))
    oval("Mitten"+side,"Hand"+side,"cream",(0,0,0),(.251,.279,.268),(2,1.22))
    joint("Leg"+side,"Root",(s*.49,.37,-.03))
    oval("Haunch"+side,"Leg"+side,"wool",(s*.13,.025,.153),(.367,.354,.49),(4,1.8))
    oval("Foot"+side,"Leg"+side,"cream",(s*.223,.016,.569),(.397,.385,.437),(4,1.95))
    for i, shift in enumerate((-.083,.083)):
        stroke("Toe"+side+str(i),"Leg"+side,"toe",
               [(s*.223+shift,.32,.82),(s*.223+shift,.25,.915),
                (s*.223+shift,.18,.956),(s*.223+shift,.1,1.0)],.010,12)

oval("Muzzle","Face","cream",(0,-.248,.715),(.558,.452,.30),(5,2.4),segments=(48,32))
joint("Mouth","Face",(0,-.305,.976))
oval("SmileInside","Mouth","mouth",(0,-.077,.003),(.173,.148,.044),(1,1),
     lambda x,y,z:(x*(1+1.4*y),y,z+.25*y))
oval("Tongue","Mouth","tongue",(0,-.142,.039),(.117,.088,.035),(1,1),
     lambda x,y,z:(x,y,z+.18*y))
stroke("TongueFold","Mouth","crease",[(0,-.089,.084),(0,-.114,.083),(0,-.128,.081),(0,-.161,.075)],.007)
for side,s in (("L",-1),("R",1)):
    oval("Snout"+side,"Face","cream",(s*.135,-.197,.954),(.186,.157,.106),(2,.9))
    stroke("Smile"+side,"Face","lip",[(s*x,y,z) for x,y,z in
           [(0,-.279,1.03),(.075,-.39,1.048),(.238,-.384,1.01),(.312,-.233,.971)]],.019)
stroke("Seam","Face","lip",[(0,-.116,1.053),(0,-.19,1.049),(0,-.206,1.046),(0,-.303,1.039)],.018)
oval("Nose","Face","nose",(0,-.067,1.058),(.205,.132,.116),(3,1.0),
     lambda x,y,z:(x*(1+1.58*y),y,z),segments=(40,24))

joint("Scarf","Chest",(0,1.078,.03))
for i in (0,1):
    def collar(u,v):
        a,b=2*pi*u,2*pi*v
        return ((.602+.126*cos(b))*sin(a),.114*sin(b)+.046*sin(a+i*.6),(.541+.121*cos(b))*cos(a))
    surface("Collar"+str(i),"Scarf","scarf",(0,.133*i,0),collar,(6,1.45),48,16)
oval("Knot","Scarf","scarf",(-.444,.067,.507),(.191,.182,.173),(2,1))
for i in (0,1):
    name = "Ribbon"+str(i)
    joint(name,"Scarf",(-.46,.058,.515))
    oval("Fold"+str(i),name,"scarf",(0,-.293,0),(.133,.328,.105),(2,1.3),
         lambda x,y,z:(x-.042*sin(y*8),y,z+.054*cos(6*y)))
    oval("Tie"+str(i),name,"wool",(.028,-.54,.002),(.113,.057,.093),(1,.33))
    for j in range(5):
        oval("Fringe%d_%d"%(i,j),name,"wool",((j-2)*.05+.025,-.637,.022*cos(j)),(.039,.117,.044),(1,.55),
             lambda x,y,z:(x-.22*(j-2)*y,y,z),segments=(12,8))

# Editable preview uses local joint rotations. The native rig supplies its own pose at runtime.
for side, sign in (("L",-1),("R",1)):
    objects["Arm"+side].rotation_euler=(-.56, sign*.21, 0)
objects["Ribbon0"].rotation_euler.y = 1.22
objects["Ribbon1"].rotation_euler.y = .27
objects["Head"].rotation_euler.y = -.09
out = ROOT / "Dabing.doll"
with out.open("wb") as f:
    plistlib.dump(dict(version=1, colors=colors, parts=parts),f,fmt=plistlib.FMT_BINARY)
print("Baked", len(parts), "parts to", out)
if "--" in sys.argv:
    # The packed Blender file can be rendered without external resources.
    scene.render.resolution_x = scene.render.resolution_y = 960
    scene.render.film_transparent = True
    scene.world = bpy.data.worlds.new("Skylight")
    scene.world.color = (.45, .48, .53)
    for name, location, power in (("Sunshine", (-3,-4,6), 380), ("Sky", (4,-1,3), 160), ("Rim", (1,3,4), 240)):
        data = bpy.data.lights.new(name, "AREA")
        data.energy, data.size = power, 4
        light = bpy.data.objects.new(name, data)
        scene.collection.objects.link(light)
        light.location = location
        light.rotation_euler = (Vector((0,0,1.7)) - light.location).to_track_quat("-Z", "Y").to_euler()
    camera = bpy.data.objects.new("Portrait", bpy.data.cameras.new("Portrait"))
    camera.location = (0,-8,2.3)
    camera.rotation_euler = (Vector((0,0,1.7)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.type, camera.data.ortho_scale = "ORTHO", 4.0
    scene.collection.objects.link(camera)
    scene.camera = camera
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=sys.argv[sys.argv.index("--")+1], compress=True)
