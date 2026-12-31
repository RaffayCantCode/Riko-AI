"""
Blender Python (bpy) script to sculpt, rig-hierarchy, shade, and export
Riko — a cute, cozy low-poly 3D chibi companion — to .blend and .glb for Godot 4.

Run headlessly:
    blender --background --python tools/build_riko_blender.py
"""

from pathlib import Path
import math
import bpy

REPO_ROOT = Path(__file__).resolve().parent.parent
BLEND_OUT = REPO_ROOT / "assets" / "blender" / "riko_chibi.blend"
GLB_OUT = REPO_ROOT / "game" / "assets" / "models" / "riko_chibi.glb"
BLEND_OUT.parent.mkdir(parents=True, exist_ok=True)
GLB_OUT.parent.mkdir(parents=True, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def hex_to_linear(hex_str: str):
    hex_str = hex_str.lstrip("#")
    r, g, b = (int(hex_str[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    def srgb_to_lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (srgb_to_lin(r), srgb_to_lin(g), srgb_to_lin(b), 1.0)


def make_mat(name: str, hex_col: str):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = hex_to_linear(hex_col)
        bsdf.inputs["Roughness"].default_value = 1.0
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.0
        elif "Specular" in bsdf.inputs:
            bsdf.inputs["Specular"].default_value = 0.0
    return mat


def make_empty(name: str, loc=(0, 0, 0), parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = "PLAIN_AXES"
    obj.empty_display_size = 0.1
    obj.location = loc
    bpy.context.collection.objects.link(obj)
    if parent:
        obj.parent = parent
    return obj


def smooth_obj(obj):
    if obj.type == "MESH" and obj.data:
        for poly in obj.data.polygons:
            poly.use_smooth = True


def add_sphere(name, radius, loc, scale=(1, 1, 1), rot=(0, 0, 0), mat=None, parent=None, segs=18, rings=12):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    smooth_obj(obj)
    if parent:
        obj.parent = parent
    return obj


def add_cylinder(name, radius, depth, loc, scale=(1, 1, 1), rot=(0, 0, 0), mat=None, parent=None, verts=16):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    smooth_obj(obj)
    if parent:
        obj.parent = parent
    return obj


def add_cube(name, size, loc, scale=(1, 1, 1), rot=(0, 0, 0), mat=None, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=size, location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    obj.location = loc
    obj.scale = scale
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
    return obj


def build_riko():
    clear_scene()

    # Unified cozy palette (matching Riko's 2D pixel-art room!)
    m_skin = make_mat("Skin", "#f7d6bc")
    m_blush = make_mat("Blush", "#e88c78")
    m_hair = make_mat("Hair", "#473028")
    m_hair_hi = make_mat("HairHighlight", "#5e4034")
    m_sweater = make_mat("Sweater", "#6f9974")
    m_sweater_dark = make_mat("SweaterDark", "#547a5b")
    m_scarf = make_mat("Scarf", "#d97354")
    m_pants = make_mat("Pants", "#4a3a36")
    m_shoes = make_mat("Shoes", "#7a4c38")
    m_eye = make_mat("Eye", "#2b1e1c")
    m_white = make_mat("Catchlight", "#fff8eb")
    m_book_cover = make_mat("BookCover", "#c45c47")
    m_book_pages = make_mat("BookPages", "#f6eedc")

    # Coordinate note:
    # Blender is Z-up, -Y forward (front faces -Y so glTF exports facing +Z in Godot!).
    rig_root = make_empty("RigRoot", (0, 0, 0))
    body_pivot = make_empty("BodyPivot", (0, 0, 0.46), parent=rig_root)

    # Cozy rounded chibi hoodie torso
    add_sphere("Torso", 0.22, (0, 0, 0.05), scale=(1.06, 0.94, 1.18), mat=m_sweater, parent=body_pivot)
    # Cute hoodie front pocket
    add_cube("HoodiePocket", 0.16, (0, -0.19, -0.02), scale=(1.15, 0.30, 0.65), mat=m_sweater_dark, parent=body_pivot)
    # Cozy hood resting on back of shoulders
    add_sphere("HoodBack", 0.19, (0, 0.15, 0.20), scale=(1.15, 0.72, 0.65), mat=m_sweater_dark, parent=body_pivot)

    # Warm terracotta scarf ring + cute hanging scarf tail
    bpy.ops.mesh.primitive_torus_add(
        major_radius=0.175, minor_radius=0.055, major_segments=20, minor_segments=10, location=(0, 0, 0.25)
    )
    scarf = bpy.context.active_object
    scarf.name = "ScarfRing"
    scarf.scale = (1.02, 0.95, 0.85)
    scarf.data.materials.append(m_scarf)
    smooth_obj(scarf)
    scarf.parent = body_pivot

    add_cube("ScarfTail", 0.08, (0.11, -0.19, 0.13), scale=(0.85, 0.35, 1.85), rot=(0.15, 0.0, -0.18), mat=m_scarf, parent=body_pivot)

    # Head pivot (big adorable chibi head)
    head_pivot = make_empty("HeadPivot", (0, 0, 0.30), parent=body_pivot)
    add_sphere("Head", 0.36, (0, 0, 0.30), scale=(1.08, 1.00, 0.96), mat=m_skin, parent=head_pivot)

    # Little ears
    add_sphere("LeftEar", 0.075, (-0.37, 0.02, 0.28), mat=m_skin, parent=head_pivot, segs=12, rings=8)
    add_sphere("RightEar", 0.075, (0.37, 0.02, 0.28), mat=m_skin, parent=head_pivot, segs=12, rings=8)

    # Stylized fluffy chibi hair dome + layered bangs + side locks
    add_sphere("HairDome", 0.385, (0, 0.05, 0.35), scale=(1.10, 1.05, 0.98), mat=m_hair, parent=head_pivot)
    add_sphere("HairBackFluff", 0.28, (0, 0.20, 0.22), scale=(1.22, 0.80, 0.95), mat=m_hair, parent=head_pivot)
    # Sweeping front bangs (positioned high enough so eyes read clearly from 3/4 top-down)
    add_sphere("BangLeft", 0.14, (-0.22, -0.22, 0.50), scale=(1.12, 0.70, 0.80), rot=(0.1, 0, 0.25), mat=m_hair, parent=head_pivot)
    add_sphere("BangCenter", 0.145, (-0.01, -0.25, 0.53), scale=(1.28, 0.68, 0.72), mat=m_hair_hi, parent=head_pivot)
    add_sphere("BangRight", 0.14, (0.22, -0.22, 0.50), scale=(1.12, 0.70, 0.80), rot=(0.1, 0, -0.25), mat=m_hair, parent=head_pivot)
    # Cute cheek-framing side hair
    add_sphere("SideLockL", 0.13, (-0.34, -0.09, 0.24), scale=(0.72, 0.85, 1.32), mat=m_hair, parent=head_pivot)
    add_sphere("SideLockR", 0.13, (0.34, -0.09, 0.24), scale=(0.72, 0.85, 1.32), mat=m_hair, parent=head_pivot)

    # Bouncy hair tuft (ahoge)
    hair_tuft = make_empty("HairTuft", (0, -0.02, 0.69), parent=head_pivot)
    add_sphere("Ahoge", 0.06, (0.04, 0, 0.07), scale=(0.75, 0.65, 1.85), rot=(0, -0.45, 0), mat=m_hair_hi, parent=hair_tuft, segs=12, rings=8)

    # Expressive eyes + catchlights (named so Godot animator blinks them!)
    add_sphere("LeftEye", 0.056, (-0.14, -0.33, 0.27), scale=(0.95, 0.55, 1.18), mat=m_eye, parent=head_pivot, segs=12, rings=8)
    add_sphere("RightEye", 0.056, (0.14, -0.33, 0.27), scale=(0.95, 0.55, 1.18), mat=m_eye, parent=head_pivot, segs=12, rings=8)
    add_sphere("LeftCatchlight", 0.022, (-0.125, -0.365, 0.30), mat=m_white, parent=head_pivot, segs=8, rings=6)
    add_sphere("RightCatchlight", 0.022, (0.155, -0.365, 0.30), mat=m_white, parent=head_pivot, segs=8, rings=6)

    # Rosy blush cheeks
    add_sphere("BlushL", 0.058, (-0.23, -0.30, 0.20), scale=(1.15, 0.42, 0.65), mat=m_blush, parent=head_pivot, segs=10, rings=8)
    add_sphere("BlushR", 0.058, (0.23, -0.30, 0.20), scale=(1.15, 0.42, 0.65), mat=m_blush, parent=head_pivot, segs=10, rings=8)

    # Cute animated mouth
    add_sphere("Mouth", 0.038, (0, -0.345, 0.17), scale=(1.0, 0.50, 0.65), mat=m_eye, parent=head_pivot, segs=10, rings=8)

    # Left & Right Arms (cozy sleeves + cute round hands)
    left_arm = make_empty("LeftArm", (-0.23, 0, 0.20), parent=body_pivot)
    add_cylinder("LeftSleeve", 0.072, 0.22, (0, 0, -0.11), mat=m_sweater, parent=left_arm)
    add_sphere("LeftSleeveCap", 0.072, (0, 0, -0.01), mat=m_sweater, parent=left_arm, segs=12, rings=8)
    add_sphere("LeftHand", 0.062, (0, 0, -0.23), mat=m_skin, parent=left_arm, segs=12, rings=8)

    right_arm = make_empty("RightArm", (0.23, 0, 0.20), parent=body_pivot)
    add_cylinder("RightSleeve", 0.072, 0.22, (0, 0, -0.11), mat=m_sweater, parent=right_arm)
    add_sphere("RightSleeveCap", 0.072, (0, 0, -0.01), mat=m_sweater, parent=right_arm, segs=12, rings=8)
    add_sphere("RightHand", 0.062, (0, 0, -0.23), mat=m_skin, parent=right_arm, segs=12, rings=8)

    # Left & Right Legs (cuffed trousers + cute rounded boots)
    left_leg = make_empty("LeftLeg", (-0.10, 0, -0.15), parent=body_pivot)
    add_cylinder("LeftPants", 0.075, 0.20, (0, 0, -0.10), mat=m_pants, parent=left_leg)
    add_sphere("LeftShoe", 0.082, (0, -0.03, -0.23), scale=(0.95, 1.30, 0.72), mat=m_shoes, parent=left_leg, segs=12, rings=8)

    right_leg = make_empty("RightLeg", (0.10, 0, -0.15), parent=body_pivot)
    add_cylinder("RightPants", 0.075, 0.20, (0, 0, -0.10), mat=m_pants, parent=right_leg)
    add_sphere("RightShoe", 0.082, (0, -0.03, -0.23), scale=(0.95, 1.30, 0.72), mat=m_shoes, parent=right_leg, segs=12, rings=8)

    # Tiny open book prop (shown when Riko is reading)
    held_book = make_empty("HeldBook", (0, -0.34, 0.08), parent=body_pivot)
    held_book.rotation_euler = (-0.45, 0, 0)
    add_cube("BookCoverL", 1.0, (-0.09, 0, 0), scale=(0.19, 0.24, 0.025), rot=(0, -0.22, 0), mat=m_book_cover, parent=held_book)
    add_cube("BookCoverR", 1.0, (0.09, 0, 0), scale=(0.19, 0.24, 0.025), rot=(0, 0.22, 0), mat=m_book_cover, parent=held_book)
    add_cube("BookPagesL", 1.0, (-0.085, 0, 0.018), scale=(0.17, 0.21, 0.024), rot=(0, -0.22, 0), mat=m_book_pages, parent=held_book)
    add_cube("BookPagesR", 1.0, (0.085, 0, 0.018), scale=(0.17, 0.21, 0.024), rot=(0, 0.22, 0), mat=m_book_pages, parent=held_book)

    # Save .blend source file
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_OUT))
    print(f"Saved Blender source: {BLEND_OUT}")

    # Export clean .glb for Godot 4
    bpy.ops.export_scene.gltf(
        filepath=str(GLB_OUT),
        export_format="GLB",
        export_yup=True,
        export_materials="EXPORT",
    )
    print(f"Exported Godot GLB: {GLB_OUT}")


if __name__ == "__main__":
    build_riko()
