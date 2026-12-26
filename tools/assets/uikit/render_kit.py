"""Renders the UI kit in Blender (Cycles, CPU). Run it headless:

    blender --background --factory-startup --python tools/assets/uikit/render_kit.py -- OUT_DIR [piece ...]

Each piece of synth.py becomes a displaced mesh with one vertex per pixel, seen from straight above and lit from the
top left like the rest of the interface. Tiles are rendered with a wrapped margin, so light and shadow tile too.
"""

import os
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import synth  # noqa: E402

MARGIN = 24


def reset(samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = samples
    s.cycles.seed = 7
    s.cycles.use_denoising = False
    s.render.film_transparent = True
    s.view_settings.view_transform = "Standard"
    s.render.image_settings.file_format = "PNG"
    s.render.image_settings.color_mode = "RGBA"
    s.render.resolution_percentage = 100
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background") or w.node_tree.nodes.new("ShaderNodeBackground")
    out = w.node_tree.nodes.get("World Output") or w.node_tree.nodes.new("ShaderNodeOutputWorld")
    w.node_tree.links.new(bg.outputs[0], out.inputs[0])
    bg.inputs[0].default_value = (0.95, 0.97, 1.0, 1)
    bg.inputs[1].default_value = 0.36
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 3.1
    sun.angle = 0.14
    sun.color = (1.0, 0.94, 0.84)
    o = bpy.data.objects.new("sun", sun)
    o.rotation_euler = (np.radians(-40), np.radians(-36), 0)
    s.collection.objects.link(o)
    return s


def camera(s, w, h, dist=400.0):
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = max(w, h)
    cam.clip_end = dist * 4
    o = bpy.data.objects.new("cam", cam)
    o.location = (0, 0, dist)
    s.collection.objects.link(o)
    s.camera = o
    s.render.resolution_x, s.render.resolution_y = w, h


def surface(s, p):
    z, rgb = p["z"], np.asarray(p["rgb"], float)
    h, w = z.shape
    ph, pw = h, w
    mask = p.get("mask")
    rough = np.broadcast_to(np.asarray(p["rough"], float), z.shape)
    if p["tile"]:
        pad = ((MARGIN, MARGIN), (MARGIN, MARGIN))
        z, rough = np.pad(z, pad, "wrap"), np.pad(rough, pad, "wrap")
        rgb = np.pad(rgb, (*pad, (0, 0)), "wrap")
        ph, pw = z.shape
        mask = None
    yy, xx = np.mgrid[0:ph, 0:pw]
    verts = np.stack([xx + 0.5 - pw / 2, ph / 2 - yy - 0.5, z], -1).reshape(-1, 3).astype(np.float32)
    idx = np.arange(ph * pw).reshape(ph, pw)
    quads = np.stack([idx[1:, :-1], idx[1:, 1:], idx[:-1, 1:], idx[:-1, :-1]], -1)
    if mask is not None:
        quads = quads[mask[1:, :-1] & mask[1:, 1:] & mask[:-1, 1:] & mask[:-1, :-1]]
    quads = quads.reshape(-1, 4)
    me = bpy.data.meshes.new("m")
    me.vertices.add(len(verts))
    me.vertices.foreach_set("co", verts.ravel())
    me.loops.add(quads.size)
    me.loops.foreach_set("vertex_index", quads.ravel().astype(np.int32))
    me.polygons.add(len(quads))
    me.polygons.foreach_set("loop_start", np.arange(0, quads.size, 4, dtype=np.int32))
    me.update(calc_edges=True)
    me.shade_smooth()
    col = me.color_attributes.new("col", "FLOAT_COLOR", "POINT")
    rgba = np.ones((ph * pw, 4), np.float32)
    rgba[:, :3] = np.clip(rgb, 0, 1).reshape(-1, 3)
    rgba[:, 3] = rough.ravel()
    col.data.foreach_set("color", rgba.ravel())
    m = bpy.data.materials.new("mat")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    att = nt.nodes.new("ShaderNodeAttribute")
    att.attribute_name = "col"
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(att.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(att.outputs["Alpha"], bsdf.inputs["Roughness"])
    bsdf.inputs["Specular IOR Level"].default_value = 0.22
    bsdf.inputs["Metallic"].default_value = p["metal"]
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    me.materials.append(m)
    s.collection.objects.link(bpy.data.objects.new("o", me))
    return w, h


def overlay(path, base):
    """A neutral render to light and shade: black or white with alpha, so any tile under it keeps its own grain."""
    img = bpy.data.images.load(path)
    img.colorspace_settings.name = "Non-Color"
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)
    lum = a[..., :3].mean(-1)
    mid = np.median(lum[h // 2 - 20:h // 2 + 20, w // 2 - 20:w // 2 + 20]) if base else 0.5
    dark, light = np.clip(1 - lum / mid, 0, 1), np.clip((lum - mid) / (1 - mid), 0, 1)
    out = np.zeros_like(a)
    out[..., :3] = (light > dark)[..., None]
    out[..., 3] = np.where(light > dark, light * 0.9, dark) * a[..., 3]
    img.pixels.foreach_set(out.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    dest = os.path.abspath(args[0])
    for name in args[1:] or synth.PIECES:
        p = synth.PIECES[name]()
        s = reset(96 if not p["tile"] else 48)
        w, h = surface(s, p)
        camera(s, w, h)
        s.render.filepath = os.path.join(dest, name + ".png")
        bpy.ops.render.render(write_still=True)
        if "overlay" in p:
            overlay(s.render.filepath, p["overlay"])
        print("KIT", name, w, h, flush=True)


main()
