"""Builds assets/clubs.glb: smooth club heads made in Blender.

Run with Blender 4.x (no window):

    blender -b --python tools/blender_clubs.py -- assets/clubs.glb

Each head is a simple block shape that gets bevelled edges and a
Subdivision Surface modifier, then smooth shading, so there are no hard,
blocky edges. Axes (Blender, Z up): X runs from heel to toe, Z is up and the
face looks toward -Y. The glTF exporter turns that into Godot's frame
(X toe, Y up, Z face).
"""
import sys
import math
import bpy
import bmesh

out = sys.argv[sys.argv.index("--") + 1]

bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, rgb, metal, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    return m


steel = material("Steel", (0.62, 0.63, 0.66), 0.95, 0.28)
dark = material("DarkSteel", (0.07, 0.075, 0.085), 0.8, 0.35)
crown = material("Crown", (0.03, 0.035, 0.045), 0.3, 0.22)


def finish(obj, levels=2, bevel=0.0, mats=None):
    """Bevel, subdivide, smooth-shade and apply everything."""
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    if bevel > 0:
        m = obj.modifiers.new("Bevel", "BEVEL")
        m.width = bevel
        m.segments = 3
        m.limit_method = "ANGLE"
    s = obj.modifiers.new("Subsurf", "SUBSURF")
    s.levels = levels
    s.render_levels = levels
    for mod in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth()
    if mats:
        for mt in mats:
            obj.data.materials.append(mt)
    obj.select_set(False)
    return obj


def box(name, sx, sy, sz, loc=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = (sx, sy, sz)
    bpy.ops.object.transform_apply(scale=True)
    return o


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name
    bpy.ops.object.select_all(action="DESELECT")
    return o


def hosel(x, h):
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.0062, depth=h, location=(x, 0.002, h * 0.5 + 0.004))
    o = bpy.context.active_object
    o.rotation_euler = (0.0, math.radians(-28.0), 0.0)
    bpy.ops.object.transform_apply(rotation=True)
    return finish(o, 1, 0.0, [steel])


def iron(name, length, height, loft_deg, thick):
    """A blade with a taller, rounded toe and a cavity-like back."""
    o = box(name + "_blade", length, thick, height)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for v in bm.verts:
        # Taller toe, lower heel; top line slopes down toward the heel.
        if v.co.z > 0 and v.co.x > 0:
            v.co.z += height * 0.25
        if v.co.z > 0 and v.co.x < 0:
            v.co.z -= height * 0.12
        # Thicker sole.
        if v.co.z < 0 and v.co.y > 0:
            v.co.y += thick * 0.6
    bm.to_mesh(o.data)
    bm.free()
    finish(o, 2, 0.003, [steel])
    # Loft: lean the face back (top moves away from the target).
    o.rotation_euler = (math.radians(-loft_deg), 0.0, 0.0)
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(rotation=True)
    h = hosel(-length * 0.5 - 0.004, 0.05)
    return join([o, h], name)


def wood(name, size):
    """A rounded wood head: a flattened sphere with a flat face."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=1.0)
    o = bpy.context.active_object
    o.name = name + "_body"
    o.scale = (size * 0.56, size * 0.5, size * 0.3)
    bpy.ops.object.transform_apply(scale=True)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    face_y = -size * 0.36
    for v in bm.verts:
        if v.co.y < face_y:
            v.co.y = face_y
        # Flatter sole.
        if v.co.z < -size * 0.2:
            v.co.z = -size * 0.2 + (v.co.z + size * 0.2) * 0.3
    bm.to_mesh(o.data)
    bm.free()
    finish(o, 1, 0.0, [crown])
    h = hosel(-size * 0.5, 0.035)
    return join([o, h], name)


def putter(name):
    o = box(name + "_blade", 0.105, 0.026, 0.024)
    finish(o, 2, 0.004, [dark])
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.005, depth=0.05, location=(-0.02, 0.0, 0.035))
    n = bpy.context.active_object
    finish(n, 1, 0.0, [steel])
    return join([o, n], name)


wood("Driver", 0.115)
wood("Wood", 0.092)
iron("Iron", 0.074, 0.044, 6.0, 0.012)
iron("Wedge", 0.072, 0.05, 18.0, 0.014)
putter("Putter")

# Mirror front to back so the face looks down Blender +Y (glTF/Godot -Z).
# With the hosel on -X this gives a right-handed club: toe +X, sole down,
# face -Z, which is how scripts/golfer.gd lines the head up.
for ob in bpy.data.objects:
    if ob.type != "MESH":
        continue
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    ob.scale = (1.0, -1.0, 1.0)
    bpy.ops.object.transform_apply(scale=True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")

bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False, export_apply=True)
print("wrote", out)
