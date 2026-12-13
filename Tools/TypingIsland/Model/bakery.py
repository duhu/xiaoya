"""Render the 3 × 3 transparent Bakery.png atlas with Blender in background mode."""
from math import cos, sin, pi, radians
from pathlib import Path
from functools import lru_cache
import bpy
from mathutils import Vector

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
tilt = radians(15)
cream, white, toast = 'fff1cc', 'fffdfa', 'ed9a42'
dark, cocoa, teal, pink = '392025', '83402d', '20b8b1', 'ff8485'


@lru_cache(None)
def material(rgb):
    m = bpy.data.materials.new(rgb)
    m.use_nodes = True
    color = tuple((int(rgb[i:i+2], 16) / 255) ** 2.2 for i in (0, 2, 4))
    bsdf = m.node_tree.nodes['Principled BSDF']
    bsdf.inputs['Base Color'].default_value = (*color, 1)
    bsdf.inputs['Roughness'].default_value = 0.36
    return m


def finish(color, position, bevel=0, rotation=(0, 0, 0)):
    ob = bpy.context.object
    ob.data.materials.append(material(color))
    ob.location = position
    ob.rotation_euler = rotation
    if bevel:
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        edge = ob.modifiers.new('Soft edges', 'BEVEL')
        edge.width, edge.segments = bevel, 6
        ob.modifiers.new('Normals', 'WEIGHTED_NORMAL')
    else:
        bpy.ops.object.shade_smooth()
    ob.parent = root
    return ob


def ball(color, position, x, y=None, z=None, rot=0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=36, ring_count=24)
    bpy.context.object.scale = (x, y or x, z or x)
    return finish(color, position, rotation=(0, rot, 0))


def box(color, position, dims, bevel=0.08, rot=0):
    bpy.ops.mesh.primitive_cube_add(size=1)
    bpy.context.object.dimensions = dims
    return finish(color, position, bevel, (0, rot, 0))


def disc(color, position, radius, height, bevel=0.04, front=False):
    bpy.ops.mesh.primitive_cylinder_add(vertices=80, radius=radius, depth=height)
    return finish(color, position, bevel, (pi/2 if front else 0, 0, 0))


def tile(i, angle=0):
    global root
    root = bpy.data.objects.new(str(i), None)
    scene.collection.objects.link(root)
    root.location = ((i % 3 - 1) * 3, 0, (1 - i // 3) * 3 / cos(tilt))
    root.rotation_euler.z = angle


# Flour sack, stitched cuff and an ear of wheat
tile(0, .11)
box(cream, (0, 0, -.12), (1.83, 1.22, 1.93), .37)
box('f59664', (0, 0, .78), (1.69, .52, .51), .17)
box('ee7041', (0, 0, 1.04), (1.85, .39, .21))
for i in range(-5, 6):
    ball(cream, (i*.146, -.201, 1.04), .041, .021, .018)
disc('ffbc55', (0, -.602, -.07), .61, .07, .03, True)
disc('fff5d9', (0, -.65, -.07), .54, .07, .03, True)
box(cocoa, (0, -.705, -.16), (.04, .05, .67), .018)
for i in range(3):
    for sign in (-1, 1):
        ball('e58b2a', (sign*.139, -.717, -.30 + .185*i), .071, .06, .156, sign*.88)
ball('e58b2a', (0, -.72, .228), .078, .054, .132)

# Sugar and lid
tile(1, -.13)
disc('97e8ed', (0, 0, -.17), .88, 1.75, .21)
disc('fffdf5', (0, 0, -.12), .895, 1.18, .085)
disc('079796', (0, 0, .73), .91, .21, .08)
disc(teal, (0, 0, .88), .96, .23, .10)
ball('ffb144', (0, 0, 1.09), .24, .24, .16)
for x, z, angle in [(-.21, -.14, -.1), (.20, -.15, .15), (.02, .17, .48)]:
    box('62c9dc', (x, -.914, z), (.35, .16, .35), .054, angle)
    box(white, (x, -1.006, z+.02), (.26, .055, .26), .025, angle)

# Butter dish
tile(2, -.14)
box('278fae', (0, 0, -.59), (2.50, 1.6, .26), .12)
box('e7fbff', (0, 0, -.47), (2.59, 1.69, .23), .108)
box('ffca32', (.27, .08, -.005), (1.48, 1.14, .78), .12)
box('ffe068', (-.786, 0, -.013), (.39, 1.1, .76), .079, -.25)
for i in range(3):
    box('eba132', (-.12+.28*i, .08, .386), (.036, .84, .012), .005)

# Bowl with an open lip and a cream enamel stripe
tile(3)
ball('159d9f', (0, 0, .29), 1.20, 1.14, 1.23)
# Remove the upper hemisphere.
import bmesh
mesh = bpy.context.object.data
bm = bmesh.new()
bm.from_mesh(mesh)
bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z > .0001], context='VERTS')
bm.to_mesh(mesh)
bm.free()
disc('08797e', (0, 0, -.89), .60, .16, .06)
disc(cream, (0, 0, .18), 1.20, .14)
disc('61dace', (0, 0, .30), 1.265, .18, .08)
ball('17777f', (0, 0, .387), 1.126, 1.10, .013)
for i in range(-3, 4):
    a = i*.36
    ball(cream, (1.066*sin(a), -1.029*cos(a), -.255), .066)

# Wooden spoon
tile(4)
box('d78640', (0, 0, -.26), (.23, .18, 2.08), .084)
ball('eda556', (0, 0, .69), .46, .17, .62)
ball('cb7330', (0, -.11, .70), .36, .08, .48)
ball('ffcb75', (0, 0, -1.18), .148, .12, .16)

# Oven
tile(5, -.09)
for x in (-.91, .91):
    box(cocoa, (x, 0, -1.017), (.34, .86, .25), .1)
box('e9553e', (0, 0, 0), (2.55, 1.38, 1.99), .27)
box('ffe3a0', (0, -.67, .649), (2.30, .18, .49), .087)
for x in (-.85, .85):
    disc(cocoa, (x, -.797, .65), .188, .14, .05, True)
    disc('fffcdf', (x, -.88, .65), .153, .10, .035, True)
    box(toast, (x, -.94, .72), (.033, .03, .093), .012)
box('6a2f2a', (0, -.77, .65), (.77, .08, .29))
for i in (-1, 0, 1):
    ball('ffd959', (.184*i, -.817, .648), .063, .027, .063)
box('953328', (0, -.702, -.27), (2.27, .21, 1.23), .101)
box('452435', (0, -.797, -.27), (2.07, .15, 1.03), .074)
box('773728', (0, -.876, -.29), (1.83, .05, .79), .024)
box('ffb65a', (0, -.94, -.54), (1.83, .07, .065), .032)
box(cream, (0, -.927, .23), (1.88, .28, .16), .079)

# Two biscuit cutters
for i in (6, 7):
    tile(i)
    if i == 6:
        disc('efa03c', (0, 0, 0), 1.15, .43, .165, True)
        disc('ffba55', (0, -.177, .03), 1.019, .139, .068, True)
    else:
        points = [(sin(j*pi/5)*r, y, cos(j*pi/5)*r)
                  for y in (-.22, .22) for j in range(10) for r in [1.36 if j%2 == 0 else .71]]
        faces = [list(reversed(range(10))), list(range(10, 20))]
        faces.extend((j, (j+1)%10, 10+(j+1)%10, 10+j) for j in range(10))
        mesh = bpy.data.meshes.new('Biscuit')
        mesh.from_pydata(points, [], faces)
        ob = bpy.data.objects.new('Star', mesh)
        scene.collection.objects.link(ob)
        bpy.context.view_layer.objects.active = ob
        ob.select_set(True)
        finish('ffb145', (0, 0, -.05), .126)
    for j in range(5):
        a = j*2*pi/5
        for r, radius, color, offset in [(.76, .112, cocoa, 0), (.50, .072, 'ce6826', .62)]:
            ball(color, (sin(a+offset)*r, -.226, cos(a+offset)*r), radius, .066, radius)
    for sign in (-1, 1):
        ball(dark, (sign*.242, -.26, .073), .07, .05, .092)
        ball(white, (sign*.242-.014, -.305, .107), .021)
        ball(pink, (sign*.322, -.258, -.076), .091, .023, .048)
    for k in range(-6, 7):
        ball(dark, (k*.018, -.26, -.139+.057*(k/6)**2), .02)

# Ginger kitten
tile(8)
ball('ff9e43', (0, 0, -.42), .66, .63, .70)
ball(cream, (0, -.45, -.47), .44, .26, .55)
for s in (-1, 1):
    ball(toast, (s*.638, 0, .778), .348, .26, .52, s*.36)
    ball(pink, (s*.64, -.199, .808), .213, .115, .34, s*.36)
    ball(cream, (s*.416, -.53, -.96), .28, .313, .19)
ball('ffab50', (0, 0, .307), 1.008, .754, .80)
for s in (-1, 1):
    ball(cream, (s*.156, -.683, .196), .30, .176, .232)
    ball(dark, (s*.395, -.700, .45), .126, .114, .157)
    ball(white, (s*.395-.038, -.804, .51), .04)
    ball(pink, (s*.638, -.566, .267), .131, .048, .064)
    ball('fa9435', (s*.55, -.618, -.364), .228, .235, .316, -s*.42)
for k in (-1, 0, 1):
    ball('dd6828', (.241*k, -.459, .908), .069, .044, .16, .21*k)
ball(cocoa, (0, -.866, .309), .111, .074, .074)
ball(pink, (0, -.843, .131), .073, .047, .077)

bpy.ops.object.camera_add(location=(0, -20*cos(tilt), 20*sin(tilt)), rotation=(pi/2-tilt, 0, 0))
scene.camera = bpy.context.object
scene.camera.data.type = 'ORTHO'
scene.camera.data.ortho_scale = 9
for pos, energy, size in [((-5, -7, 10), 1400, 7), ((7, -5, 4), 650, 6), ((2, 5, 7), 1300, 5), ((-3, -5, -1), 370, 5)]:
    bpy.ops.object.light_add(type='AREA', location=pos)
    light = bpy.context.object
    light.data.energy = energy
    light.data.shape = 'DISK'
    light.data.size = size
    light.rotation_euler = (-Vector(pos)).to_track_quat('-Z', 'Y').to_euler()
scene.world = bpy.data.worlds.new('Daylight')
scene.world.color = (.59, .59, .59)
scene.view_settings.view_transform = 'Khronos PBR Neutral'
scene.render.engine = 'CYCLES'
scene.cycles.samples = 12
scene.cycles.use_denoising = True
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = 1536
scene.render.resolution_percentage = 100
scene.render.filepath = str(Path(__file__).resolve().parents[1] / 'Resources' / 'Bakery.png')
bpy.ops.render.render(write_still=True)
