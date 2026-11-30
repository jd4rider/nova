# Author NovaCraft's first Blender assets, headless.
#
#   blender --background --python assets/blender/author_assets.py -- assets/blender
#
# This is Blender's own Python API, not a script language used by the game: it
# builds the tracked `.blend` files once and the game only ever reads the GLB
# the exporter writes beside them. Rendering, meshing and world generation stay
# in Nova.
#
# Conventions from assets/blender/README.md: one world unit is one voxel block,
# +Z up in Blender (the exporter converts to glTF +Y up), pivot at the grip for
# tools and at the feet for creatures, material names select the tint group.

import math
import os
import sys

import bpy
from mathutils import Quaternion, Vector

OUT_DIR = os.path.abspath(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else os.path.dirname(os.path.abspath(__file__))


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 24
    # No .blend1 backups: the .blend and .glb are the tracked pair.
    bpy.context.preferences.filepaths.save_version = 0


def material(name, red, green, blue):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = (red, green, blue, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85
    mat.diffuse_color = (red, green, blue, 1.0)
    return mat


class Builder:
    """Collects axis-aligned boxes into one mesh with per-face material slots
    and (optionally) one vertex group per box, so skinning is rigid and exact."""

    def __init__(self):
        self.verts = []
        self.faces = []
        self.slots = []
        self.groups = {}

    def box(self, center, size, slot, group=None):
        cx, cy, cz = center
        sx, sy, sz = size
        x0, x1 = cx - sx / 2.0, cx + sx / 2.0
        y0, y1 = cy - sy / 2.0, cy + sy / 2.0
        z0, z1 = cz - sz / 2.0, cz + sz / 2.0
        base = len(self.verts)
        self.verts.extend([
            (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
            (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1),
        ])
        # Counter-clockwise seen from outside, so Blender derives outward
        # normals and the exporter writes them per vertex.
        quads = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        for quad in quads:
            self.faces.append(tuple(base + i for i in quad))
            self.slots.append(slot)
        if group is not None:
            self.groups.setdefault(group, []).extend(range(base, base + 8))
        return base


def build_object(name, builder, materials):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(builder.verts, [], builder.faces)
    mesh.validate()
    mesh.update()
    for mat in materials:
        mesh.materials.append(mat)
    for index, poly in enumerate(mesh.polygons):
        poly.material_index = builder.slots[index]
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for group, indices in builder.groups.items():
        vg = obj.vertex_groups.new(name=group)
        vg.add(indices, 1.0, "REPLACE")
    return obj


def make_armature(name, bones):
    arm = bpy.data.armatures.new(name)
    obj = bpy.data.objects.new(name, arm)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for bone_name, head, tail, parent in bones:
        eb = arm.edit_bones.new(bone_name)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        if parent is not None:
            eb.parent = made[parent]
            eb.use_connect = False
        made[bone_name] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def bind(mesh_obj, arm_obj):
    mesh_obj.parent = arm_obj
    modifier = mesh_obj.modifiers.new("Armature", "ARMATURE")
    modifier.object = arm_obj


def action(arm_obj, name, keys):
    """keys: [(frame, {bone: (axis, degrees)})]. Every listed bone is keyed on
    every listed frame so the clip is self-contained."""
    arm_obj.animation_data_create()
    clip = bpy.data.actions.new(name)
    clip.use_fake_user = True
    arm_obj.animation_data.action = clip
    for frame, pose in keys:
        for bone_name, (axis, degrees) in pose.items():
            pb = arm_obj.pose.bones[bone_name]
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = Quaternion(Vector(axis), math.radians(degrees))
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
    return clip


def export(name, animations):
    blend = os.path.join(OUT_DIR, name + ".blend")
    glb = os.path.join(OUT_DIR, name + ".glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    bpy.ops.export_scene.gltf(
        filepath=glb,
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_texcoords=False,
        export_normals=True,
        export_materials="EXPORT",
        export_animations=animations,
        export_animation_mode="ACTIONS",
        export_skins=animations,
    )
    print("authored %s -> %s (%d bytes)" % (name, glb, os.path.getsize(glb)))


def author_hand():
    reset_scene()
    skin = material("skin", 0.84, 0.64, 0.45)
    sleeve = material("sleeve", 0.22, 0.36, 0.64)
    wood = material("wood", 0.48, 0.34, 0.21)
    stone = material("stone", 0.55, 0.55, 0.57)
    materials = [skin, sleeve, wood, stone]
    b = Builder()
    # Blender +Y becomes glTF -Z (forward into the screen) and Blender +Z
    # becomes glTF +Y (up), so the sleeve hangs on -Z and the pick reaches
    # along +Y. The pivot is the grip, which the viewmodel places at the eye.
    b.box((0.0, 0.0, -0.090), (0.150, 0.165, 0.200), 0)       # fist
    b.box((0.082, 0.055, -0.060), (0.055, 0.090, 0.070), 0)   # thumb
    b.box((0.0, 0.090, -0.095), (0.060, 0.060, 0.045), 0)     # knuckle ridge
    b.box((0.0, -0.010, -0.325), (0.170, 0.175, 0.270), 1)    # sleeve
    b.box((0.0, -0.010, -0.208), (0.190, 0.195, 0.038), 1)    # cuff
    b.box((0.0, 0.285, -0.100), (0.050, 0.570, 0.050), 2)     # pick handle
    b.box((0.0, 0.520, -0.100), (0.340, 0.070, 0.075), 3)     # pick head
    b.box((0.155, 0.520, -0.100), (0.070, 0.070, 0.100), 3)   # pick tip
    obj = build_object("hand_arm_right", b, materials)
    obj.name = "hand_arm_right"
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    export("hand_arm_right", animations=False)
    print("hand faces=%d verts=%d" % (len(obj.data.polygons), len(obj.data.vertices)))


def author_grazer():
    reset_scene()
    fur = material("fur", 0.87, 0.83, 0.73)
    dark = material("dark", 0.20, 0.18, 0.17)
    horn = material("horn", 0.78, 0.72, 0.56)
    materials = [fur, dark, horn]
    b = Builder()
    # Facing +Y in Blender, which the exporter turns into -Z in Nova.
    b.box((0.0, 0.0, 0.62), (0.560, 0.960, 0.520), 0, "spine")      # body
    b.box((0.0, 0.50, 0.76), (0.320, 0.300, 0.320), 0, "head")      # neck
    b.box((0.0, 0.73, 0.85), (0.360, 0.360, 0.340), 0, "head")      # head
    b.box((0.0, 0.90, 0.77), (0.240, 0.140, 0.210), 2, "head")      # snout
    b.box((0.0, 0.975, 0.79), (0.150, 0.060, 0.080), 1, "head")     # nose
    b.box((0.120, 0.880, 0.95), (0.065, 0.050, 0.075), 1, "head")   # eye right
    b.box((-0.120, 0.880, 0.95), (0.065, 0.050, 0.075), 1, "head")  # eye left
    b.box((0.140, 0.600, 1.020), (0.080, 0.170, 0.110), 0, "head")  # ear right
    b.box((-0.140, 0.600, 1.020), (0.080, 0.170, 0.110), 0, "head") # ear left
    b.box((0.0, -0.500, 0.730), (0.110, 0.150, 0.170), 0, "spine")  # tail
    legs = [("leg_fl", 0.190, 0.330), ("leg_fr", -0.190, 0.330), ("leg_bl", 0.190, -0.330), ("leg_br", -0.190, -0.330)]
    for bone, x, y in legs:
        b.box((x, y, 0.310), (0.170, 0.170, 0.560), 0, bone)        # leg
        b.box((x, y, 0.045), (0.185, 0.185, 0.090), 1, bone)        # hoof
    obj = build_object("creature_grazer", b, materials)
    rig = make_armature("grazer_rig", [
        ("root", (0.0, 0.0, 0.30), (0.0, 0.0, 0.62), None),
        ("spine", (0.0, -0.30, 0.62), (0.0, 0.35, 0.62), "root"),
        ("head", (0.0, 0.42, 0.72), (0.0, 0.80, 0.86), "spine"),
        ("leg_fl", (0.190, 0.330, 0.58), (0.190, 0.330, 0.0), "root"),
        ("leg_fr", (-0.190, 0.330, 0.58), (-0.190, 0.330, 0.0), "root"),
        ("leg_bl", (0.190, -0.330, 0.58), (0.190, -0.330, 0.0), "root"),
        ("leg_br", (-0.190, -0.330, 0.58), (-0.190, -0.330, 0.0), "root"),
    ])
    bind(obj, rig)
    bpy.context.view_layer.objects.active = rig
    action(rig, "idle", [
        (1, {"head": ((1, 0, 0), -3), "spine": ((1, 0, 0), 0)}),
        (24, {"head": ((1, 0, 0), 5), "spine": ((1, 0, 0), 2)}),
        (48, {"head": ((1, 0, 0), -3), "spine": ((1, 0, 0), 0)}),
    ])
    action(rig, "walk", [
        (1, {"leg_fl": ((1, 0, 0), 26), "leg_bl": ((1, 0, 0), -26), "leg_fr": ((1, 0, 0), -26), "leg_br": ((1, 0, 0), 26), "head": ((1, 0, 0), 2)}),
        (13, {"leg_fl": ((1, 0, 0), -26), "leg_bl": ((1, 0, 0), 26), "leg_fr": ((1, 0, 0), 26), "leg_br": ((1, 0, 0), -26), "head": ((1, 0, 0), -2)}),
        (25, {"leg_fl": ((1, 0, 0), 26), "leg_bl": ((1, 0, 0), -26), "leg_fr": ((1, 0, 0), -26), "leg_br": ((1, 0, 0), 26), "head": ((1, 0, 0), 2)}),
    ])
    action(rig, "hurt", [
        (1, {"spine": ((1, 0, 0), 0), "head": ((1, 0, 0), 0)}),
        (5, {"spine": ((1, 0, 0), -12), "head": ((1, 0, 0), 14)}),
        (16, {"spine": ((1, 0, 0), 0), "head": ((1, 0, 0), 0)}),
    ])
    bpy.context.scene.frame_end = 48
    export("creature_grazer", animations=True)
    print("grazer faces=%d verts=%d bones=%d" % (len(obj.data.polygons), len(obj.data.vertices), len(rig.data.bones)))


author_hand()
author_grazer()
print("done")
