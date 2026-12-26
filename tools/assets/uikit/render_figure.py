"""Models and renders the inventory's body figures in Blender (Cycles, CPU). Run it headless:

    blender --background --factory-startup --python tools/assets/uikit/render_figure.py -- OUT_DIR [figure ...]

A clay mannequin in shirt, trousers and boots, built from ellipsoid chains, fused and smoothed. The pose and the
proportions are the numbers below; no picture is read. Units are metres, the figure faces -y.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

W, H = 480, 880
VIEW = 1.98  # metres the picture is high

FIGURES = {
    # shoulder and hip half widths, girth of the trunk and of the limbs, waist, height, hair
    "doll": dict(sh=0.205, hip=0.105, trunk=1.0, limb=1.0, waist=0.90, tall=1.0, hair=False),
    "doll-big": dict(sh=0.238, hip=0.118, trunk=1.2, limb=1.2, waist=1.0, tall=1.02, hair=False),
    "doll-female": dict(sh=0.172, hip=0.108, trunk=0.86, limb=0.84, waist=0.84, tall=0.95, hair=True),
}


def ball(c, r):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1, location=c)
    o = bpy.context.object
    o.scale = r if hasattr(r, "__len__") else (r, r, r)
    return o


def chain(points, n=26):
    """Ellipsoids between (centre, (rx, ry, rz)) stations."""
    for (a, ra), (b, rb) in zip(points, points[1:]):
        for i in range(n + 1):
            t = i / n
            ball(Vector(a).lerp(Vector(b), t), Vector(ra).lerp(Vector(rb), t))


def body(f):
    g, k, sh, hip, wa = f["trunk"], f["limb"], f["sh"], f["hip"], f["waist"]
    # trunk: hips, belt line, waist, ribs, shoulders
    chain([((0, 0, 0.93), (0.150 * g, 0.105 * g, 0.075)), ((0, 0, 1.03), (0.148 * g * wa, 0.100 * g, 0.05))])
    chain([((0, 0, 1.045), (0.155 * g * wa, 0.106 * g, 0.03)), ((0, -0.004, 1.14), (0.150 * g * wa, 0.104 * g, 0.05)),
           ((0, -0.010, 1.30), (0.176 * g, 0.120 * g, 0.07)), ((0, 0, 1.42), (0.150 * g, 0.098 * g, 0.055))])
    for s in (-1, 1):
        ball((s * 0.075 * g, -0.055 * g, 1.325), (0.085 * g, 0.062 * g, 0.070))
        chain([((s * 0.055, 0.012, 1.475), (0.045, 0.045, 0.035)), ((s * (sh - 0.015), 0.006, 1.415), (0.060 * k, 0.062 * k, 0.055))])
        # arm: sleeve to above the elbow, forearm, hand; the left one hangs, the right one is bent a little
        out = 0.085 if s < 0 else 0.115
        el = (s * (sh + out * 0.62), 0.015, 1.135)
        wr = (s * (sh + out * 1.28), -0.055 if s < 0 else -0.085, 0.895 if s < 0 else 0.915)
        top = (s * sh, 0.005, 1.395)
        mid = tuple(Vector(top).lerp(Vector(el), 0.72))
        chain([(top, (0.066 * k, 0.066 * k, 0.066 * k)), (mid, (0.061 * k, 0.064 * k, 0.04))])
        chain([(mid, (0.050 * k,) * 3), (el, (0.047 * k,) * 3), (tuple(Vector(el).lerp(Vector(wr), 0.28)), (0.052 * k,) * 3),
               (wr, (0.033 * k,) * 3)])
        d = (Vector(wr) - Vector(el)).normalized()
        w = Vector(wr)
        chain([(w + d * 0.03, (0.024 * k, 0.034 * k, 0.034)), (w + d * 0.085, (0.025 * k, 0.040 * k, 0.034))], 4)
        for i in range(4):
            b = w + d * 0.10 + Vector((0, (i - 1.5) * 0.019 * k, 0))
            chain([(b, (0.0115 * k,) * 3), (b + d * (0.055 + 0.012 * (i in (1, 2))) + Vector((-s * 0.016, 0, 0)), (0.0095 * k,) * 3)], 5)
        chain([(w + d * 0.035 + Vector((0, -0.028, 0)), (0.013 * k,) * 3), (w + d * 0.09 + Vector((-s * 0.012, -0.052, 0)), (0.011 * k,) * 3)], 5)
        # leg: trousers to the boot top, boot
        foot = 0.155 if s < 0 else 0.175
        a, kn, an = (s * hip * 0.82, 0, 0.88), (s * (hip + 0.022), -0.012, 0.50), (s * foot, 0.012, 0.225)
        chain([(a, (0.093 * k, 0.102 * k, 0.07)), (kn, (0.066 * k, 0.070 * k, 0.05)),
               (tuple(Vector(kn).lerp(Vector(an), 0.35)), (0.066 * k, 0.074 * k, 0.05)), (an, (0.060 * k, 0.064 * k, 0.028))], 40)
        ball((s * (hip + 0.074 * k), 0.0, 0.70), (0.030 * k, 0.055 * k, 0.075))
        chain([((s * foot, 0.014, 0.20), (0.049 * k, 0.053 * k, 0.03)), ((s * foot, 0.012, 0.075), (0.043 * k, 0.050 * k, 0.045))])
        chain([((s * foot, 0.030, 0.045), (0.044 * k, 0.050 * k, 0.040)), ((s * (foot + 0.026), -0.115, 0.034), (0.049 * k, 0.062, 0.031))])
    # collar, neck, head
    chain([((0, 0.012, 1.475), (0.070 * k, 0.062 * k, 0.018)), ((0, 0.010, 1.495), (0.062 * k, 0.058 * k, 0.012))], 3)
    chain([((0, 0.012, 1.47), (0.066 * k, 0.064 * k, 0.04)), ((0, 0.0, 1.58), (0.060 * k, 0.060 * k, 0.04))], 16)
    ball((0, 0.008, 1.705), (0.077, 0.094, 0.098))
    chain([((0, -0.010, 1.665), (0.071, 0.080, 0.065)), ((0, -0.026, 1.612), (0.052, 0.056, 0.032))], 5)
    chain([((0, -0.090, 1.700), (0.010, 0.011, 0.014)), ((0, -0.104, 1.668), (0.0145, 0.014, 0.011))], 4)
    ball((0, -0.070, 1.722), (0.054, 0.020, 0.012))
    ball((0, -0.079, 1.636), (0.024, 0.011, 0.007))
    for s in (-1, 1):
        ball((s * 0.077, 0.014, 1.688), (0.011, 0.020, 0.030))
        ball((s * 0.040, -0.060, 1.668), (0.027, 0.021, 0.024))
    if f["hair"]:
        ball((0, 0.022, 1.725), (0.087, 0.099, 0.094))
        chain([((0, 0.115, 1.735), (0.034, 0.036, 0.040)), ((0.012, 0.140, 1.600), (0.026, 0.026, 0.05))], 6)
    else:
        ball((0, 0.026, 1.738), (0.086, 0.098, 0.086))
    # belt and buckle
    ball((0, 0, 1.035), (0.160 * g * wa, 0.111 * g, 0.017))
    ball((0, -0.108 * g, 1.035), (0.022, 0.010, 0.017))


def material():
    m = bpy.data.materials.new("clay")
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexCoord")
    n1, n2 = nt.nodes.new("ShaderNodeTexNoise"), nt.nodes.new("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value, n1.inputs["Detail"].default_value = 7, 8
    n2.inputs["Scale"].default_value, n2.inputs["Detail"].default_value = 130, 4
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.32, 0.70
    ramp.color_ramp.elements[0].color = (0.070, 0.050, 0.036, 1)
    ramp.color_ramp.elements[1].color = (0.200, 0.155, 0.112, 1)
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = 0.35, 0.004
    for n in (n1, n2):
        nt.links.new(tex.outputs["Object"], n.inputs["Vector"])
    nt.links.new(n1.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    nt.links.new(n2.outputs[0], bump.inputs["Height"])
    nt.links.new(bump.outputs[0], b.inputs["Normal"])
    b.inputs["Roughness"].default_value = 0.72
    b.inputs["Specular IOR Level"].default_value = 0.3
    return m


def light(kind, energy, rot, colour, angle):
    d = bpy.data.lights.new("l", kind)
    d.energy, d.color, d.angle = energy, colour, angle
    o = bpy.data.objects.new("l", d)
    o.rotation_euler = [math.radians(a) for a in rot]
    bpy.context.scene.collection.objects.link(o)


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    for name in args[1:] or FIGURES:
        f = FIGURES[name]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        s = bpy.context.scene
        body(f)
        bpy.ops.object.select_all(action="SELECT")
        bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
        bpy.ops.object.join()
        o = bpy.context.object
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        r = o.modifiers.new("r", "REMESH")
        r.mode, r.voxel_size = "VOXEL", 0.0042
        sm = o.modifiers.new("s", "SMOOTH")
        sm.factor, sm.iterations = 0.5, 14
        tex = bpy.data.textures.new("folds", "CLOUDS")
        tex.noise_scale, tex.noise_depth = 0.075, 2
        dm = o.modifiers.new("d", "DISPLACE")
        dm.texture, dm.strength, dm.mid_level, dm.texture_coords = tex, 0.011, 0.5, "GLOBAL"
        bpy.ops.object.modifier_apply(modifier="r")
        bpy.ops.object.shade_smooth()
        o.data.materials.clear()
        o.data.materials.append(material())
        for p in o.data.polygons:
            p.material_index = 0
        o.scale = (1, 1, f["tall"])
        light("SUN", 3.4, (52, 0, -38), (1.0, 0.93, 0.82), 0.2)
        light("SUN", 0.6, (70, 0, 120), (0.75, 0.85, 1.0), 0.6)
        w = bpy.data.worlds.new("w")
        s.world = w
        w.use_nodes = True
        bg = w.node_tree.nodes.get("Background") or w.node_tree.nodes.new("ShaderNodeBackground")
        out = w.node_tree.nodes.get("World Output") or w.node_tree.nodes.new("ShaderNodeOutputWorld")
        w.node_tree.links.new(bg.outputs[0], out.inputs[0])
        bg.inputs[0].default_value, bg.inputs[1].default_value = (0.9, 0.95, 1, 1), 0.22
        cam = bpy.data.cameras.new("c")
        cam.type, cam.ortho_scale = "ORTHO", VIEW
        co = bpy.data.objects.new("c", cam)
        a = math.radians(9)
        co.location = (4 * math.sin(a), -4 * math.cos(a), 0.93)
        co.rotation_euler = (math.radians(90), 0, a)
        s.collection.objects.link(co)
        s.camera = co
        s.render.engine = "CYCLES"
        s.cycles.device, s.cycles.samples, s.cycles.seed, s.cycles.use_denoising = "CPU", 128, 7, False
        s.render.film_transparent = True
        s.view_settings.view_transform = "Standard"
        s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = W, H, 100
        s.render.image_settings.file_format, s.render.image_settings.color_mode = "PNG", "RGBA"
        s.render.filepath = os.path.join(os.path.abspath(args[0]), name + ".png")
        bpy.ops.render.render(write_still=True)
        print("KIT", name, flush=True)


main()
