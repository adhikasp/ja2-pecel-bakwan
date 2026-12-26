"""Shapes and surfaces of the UI kit, as arrays: height (px), albedo (linear RGB), roughness, metal, mask.

Everything is computed from numbers in this file and a seed. No picture is read. The look is described in
docs/ui/classic-look.md. Heights and sizes are in output pixels, 2 per dp.
"""

import numpy as np


def srgb(*c):
    """8-bit sRGB to linear."""
    v = np.array(c, float) / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(h, w, seed, power=1.6, lo=1.0, hi=1e9, stretch=(1.0, 1.0)):
    """Tiling noise, 0..1 with mean 0.5: white noise filtered to f^-power between two frequencies (cycles per tile).
    `stretch` (y, x) above 1 draws the features out along that axis."""
    rng = np.random.default_rng(seed)
    fy = np.fft.fftfreq(h)[:, None] * h * stretch[0]
    fx = np.fft.rfftfreq(w)[None, :] * w * stretch[1]
    f = np.sqrt(fy**2 + fx**2)
    amp = np.where((f >= lo) & (f <= hi), np.maximum(f, 1e-6) ** -power, 0)
    n = np.fft.irfft2(np.fft.rfft2(rng.standard_normal((h, w))) * amp, s=(h, w))
    return np.clip(0.5 + n / (n.std() + 1e-9) * 0.18, 0, 1)


def scratches(h, w, seed, count, length, angle, spread, width=0.7):
    """Tiling scratch strokes, 0..1. angle in radians; each stroke bends a little and fades at its ends."""
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w))
    for _ in range(count):
        n = int(rng.uniform(*length))
        a = angle + rng.normal(0, spread)
        x, y = rng.uniform(0, w), rng.uniform(0, h)
        s = np.arange(0, n, 0.5)
        bend = rng.normal(0, 0.0016)
        px = x + np.cumsum(np.cos(a + bend * s)) * 0.5
        py = y + np.cumsum(np.sin(a + bend * s)) * 0.5
        k = rng.uniform(0.25, 1) * np.sin(np.pi * np.clip(s / max(n, 1), 0, 1)) ** 0.5
        r = 2
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                ix, iy = np.floor(px).astype(int) + dx, np.floor(py).astype(int) + dy
                d = np.hypot(ix + 0.5 - px, iy + 0.5 - py)
                np.maximum.at(out, (iy % h, ix % w), k * np.exp(-((d / width) ** 2)))
    return out


def mix(a, b, t):
    return a + (b - a) * np.asarray(t)[..., None]


# ------------------------------------------------------------------------------------------------- tiles


def wood(n=1024, seed=11):
    """Old varnished board: red-brown, long horizontal grain, scuffed and scratched."""
    grain = noise(n, n, seed, 1.0, 6, 420, (1, 14))
    band = noise(n, n, seed + 1, 1.7, 2, 60, (1, 7))
    blot = noise(n, n, seed + 2, 2.0, 1, 14)
    fine = noise(n, n, seed + 3, 0.4, 60, 500, (1, 9))
    pores = np.clip(noise(n, n, seed + 4, 0.3, 90, 500, (1, 16)) - 0.72, 0, 1) * 5
    long_s = scratches(n, n, seed + 5, 90, (60, 420), 0.0, 0.10)
    odd_s = scratches(n, n, seed + 6, 60, (20, 150), 0.9, 0.9)
    tone = np.clip(0.5 + (grain - 0.5) * 1.15 + (band - 0.5) * 1.1 + (fine - 0.5) * 0.45, 0, 1)
    c = mix(srgb(33, 18, 12), srgb(84, 49, 32), tone)
    c = mix(c, srgb(25, 14, 11), np.clip((blot - 0.52) * 2.2, 0, 0.55))
    c = mix(c, srgb(118, 78, 56), np.clip((0.42 - blot) * 1.6, 0, 0.3))
    c = mix(c, srgb(19, 10, 8), np.clip(pores, 0, 0.7))
    c = mix(c, srgb(150, 110, 84), np.clip(long_s * 0.42 + odd_s * 0.5, 0, 0.6))
    z = (tone - 0.5) * 2.4 + (fine - 0.5) * 1.2 - pores * 1.6 - (long_s + odd_s) * 1.4
    return dict(z=z, rgb=c, rough=0.55 + 0.25 * blot, metal=0.0, tile=True)


def canvas(n=512, seed=31):
    """Stained grey-khaki cloth over board: the item slots."""
    y, x = np.mgrid[0:n, 0:n]
    k = 2 * np.pi * round(n / 6.4) / n
    weave = np.sin(x * k) * np.cos(y * k)
    thread = noise(n, n, seed, 0.5, 30, 250, (1, 5)) + noise(n, n, seed + 1, 0.5, 30, 250, (5, 1)) - 1
    stain = noise(n, n, seed + 2, 1.9, 1, 24)
    dirt = noise(n, n, seed + 3, 1.0, 10, 200)
    t = np.clip(0.5 + weave * 0.10 + thread * 0.7 + (dirt - 0.5) * 0.7, 0, 1)
    c = mix(srgb(78, 72, 58), srgb(128, 120, 98), t)
    c = mix(c, srgb(66, 52, 38), np.clip((stain - 0.5) * 2.0, 0, 0.6))
    return dict(z=weave * 0.35 + thread * 1.2 + (stain - 0.5) * 2, rgb=c, rough=0.9, metal=0.0, tile=True)


def stone(n=512, seed=51):
    """Olive-grey cast stone: the button faces."""
    a = noise(n, n, seed, 1.0, 5, 250)
    b = noise(n, n, seed + 1, 1.8, 1, 20)
    pits = np.clip(noise(n, n, seed + 2, 0.4, 40, 250) - 0.74, 0, 1) * 5
    s = scratches(n, n, seed + 3, 34, (12, 90), 0.4, 1.2)
    c = mix(srgb(58, 58, 48), srgb(104, 102, 84), np.clip(0.5 + (a - 0.5) * 1.2 + (b - 0.5) * 0.8, 0, 1))
    c = mix(c, srgb(84, 64, 44), np.clip((b - 0.58) * 2.4, 0, 0.45))
    c = mix(c, srgb(30, 29, 24), np.clip(pits, 0, 0.7))
    c = mix(c, srgb(146, 142, 120), s * 0.4)
    return dict(z=(a - 0.5) * 3 - pits * 2.2 - s, rgb=c, rough=0.8, metal=0.0, tile=True)


def slate(n=512, seed=71):
    """Near-black speckled stone: the ground of wells and of the menu panels."""
    a = noise(n, n, seed, 1.1, 4, 250)
    sp = np.clip(noise(n, n, seed + 1, 0.2, 60, 255) - 0.76, 0, 1) * 6
    sd = np.clip(noise(n, n, seed + 2, 0.2, 60, 255) - 0.72, 0, 1) * 5
    c = mix(srgb(15, 14, 12), srgb(36, 32, 27), a)
    c = mix(c, srgb(104, 96, 82), np.clip(sp, 0, 0.6))
    c = mix(c, srgb(8, 7, 6), np.clip(sd, 0, 0.8))
    return dict(z=(a - 0.5) * 2.5 + sp * 0.6 - sd, rgb=c, rough=0.75, metal=0.0, tile=True)


def plastic(n=512, seed=91):
    """Warm grey moulded plastic with a fine leather grain, a little yellowed and scuffed: the laptop's casing."""
    grain = noise(n, n, seed, 0.3, 45, 200)
    fine = noise(n, n, seed + 1, 0.2, 90, 255)
    age = noise(n, n, seed + 2, 1.8, 1, 14)
    s = scratches(n, n, seed + 3, 22, (10, 70), 0.3, 1.3)
    c = mix(srgb(84, 80, 72), srgb(104, 99, 89), np.clip(0.5 + (grain - 0.5) * 1.1 + (fine - 0.5) * 0.5, 0, 1))
    c = mix(c, srgb(98, 86, 62), np.clip((age - 0.5) * 1.1, 0, 0.3))
    c = mix(c, srgb(136, 130, 118), s * 0.3)
    return dict(z=(grain - 0.5) * 2.2 + (fine - 0.5) * 0.8 - s * 0.6, rgb=c, rough=0.6, metal=0.0, tile=True)


# ------------------------------------------------------------------------------------------------- framed pieces


def edge(h, w, r=0.0):
    """Distance in px from each pixel to the nearest side of the piece (corner radius r)."""
    y, x = np.mgrid[0:h, 0:w] + 0.5
    qx, qy = np.abs(x - w / 2) - (w / 2 - r), np.abs(y - h / 2) - (h / 2 - r)
    return -(np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r)


def ridge(d, a, b, top, soft):
    """A raised rail between distances a and b, rounded over `soft` px."""
    return top * smooth(a, a + soft, d) * (1 - smooth(b - soft, b, d))


def patina(h, w, z, seed, base, hi, lo):
    """Worn metal: high spots rubbed bright, hollows dark, flecks and scratches."""
    n = noise(h, w, seed, 1.0, 4, 240)
    fl = noise(h, w, seed + 1, 0.6, 30, 250)
    s = scratches(h, w, seed + 2, int(h * w / 2600), (8, 60), 0.6, 1.4)
    blur = z.copy()
    for _ in range(3):
        blur = (blur + np.roll(blur, 2, 0) + np.roll(blur, -2, 0) + np.roll(blur, 2, 1) + np.roll(blur, -2, 1)) / 5
    curve = np.clip((z - blur) * 0.9, -1, 1)
    c = mix(base * 0.75, base * 1.25, n)
    c = mix(c, lo, np.clip(-curve * 1.5 + (n - 0.62) * 1.5, 0, 0.85))
    c = mix(c, hi, np.clip(curve * 1.3 + (fl - 0.66) * 1.8 + s * 0.45, 0, 0.9))
    return c, (n - 0.5) * 1.0 + (fl - 0.5) * 0.9 - s * 0.7


BRONZE = (srgb(112, 80, 62), srgb(200, 160, 128), srgb(34, 21, 16))
GOLD = (srgb(182, 134, 44), srgb(255, 226, 142), srgb(70, 42, 10))
IRON = (srgb(78, 72, 62), srgb(158, 150, 130), srgb(24, 22, 18))


def screw(z, rgb, cx, cy, r, turn, col):
    h, w = z.shape
    y, x = np.mgrid[0:h, 0:w] + 0.5
    dx, dy = x - cx, y - cy
    q = np.hypot(dx, dy)
    head = q < r
    dome = 5.5 * np.sqrt(np.clip(1 - (q / (r * 1.25)) ** 2, 0, 1))
    slot = np.abs(-np.sin(turn) * dx + np.cos(turn) * dy) < r * 0.17
    ring = (q >= r) & (q < r + 3.5)
    z = np.where(head, z + dome - 5.5 * slot, np.where(ring, z - 4, z))
    rgb = np.where(head[..., None], np.where(slot[..., None], col[2], mix(col[0], col[1], np.clip(0.55 - q / r * 0.5, 0, 1))), rgb)
    return z, np.where(ring[..., None], srgb(14, 9, 7), rgb)


def framed(h, w, profile, border, seed, metal_col, r=6.0, floor=None, centre=None, screws=0.0):
    """A border piece. `profile(d)` gives the height; pixels past `border` are left out, or filled with `centre`."""
    d = edge(h, w, r)
    z = profile(d)
    c, bump = patina(h, w, z, seed, *metal_col)
    if floor is not None:
        colour, mask_f = floor(d)
        c = mix(c, colour, mask_f)
        bump = bump * (1 - mask_f * 0.8)
    z = z + bump * 0.7
    if screws:
        o = border * 0.5
        for i, (sx, sy) in enumerate(((o, o), (w - o, o), (o, h - o), (w - o, h - o))):
            z, c = screw(z, c, sx, sy, screws, 0.5 + i * 1.9, IRON)
    keep = (d > 0) & ((d < border) if centre is None else True)
    return dict(z=z, rgb=c, rough=0.46, metal=0.35, mask=keep, tile=False)


def frame():
    """The heavy outer frame: dark lip, broad bronze rail, groove, thin inner rail; a screw in each corner."""
    def prof(d):
        return ridge(d, 2, 34, 13, 7) + ridge(d, 11, 25, -4, 5) + ridge(d, 41, 52, 8, 4.5)

    def dark(d):
        return srgb(18, 11, 8), 1 - np.maximum(ridge(d, 1, 36, 1, 3), ridge(d, 39.5, 53.5, 1, 2))
    return framed(512, 512, prof, 56, 101, BRONZE, 5, dark, screws=9.5)


def plate():
    """The thin bevelled rail around cards and panels."""
    def prof(d):
        return ridge(d, 1.5, 14, 8, 5)

    def dark(d):
        return srgb(20, 12, 9), 1 - ridge(d, 0.5, 15.5, 1, 1.5)
    return framed(384, 384, prof, 20, 131, BRONZE, 4, dark)


def gold():
    """The same rail in gold, for the selected merc."""
    def prof(d):
        return ridge(d, 1, 15, 9, 5.5)

    def dark(d):
        return srgb(34, 20, 6), 1 - ridge(d, 0, 17, 1, 1.5)
    return framed(384, 384, prof, 20, 151, GOLD, 4, dark)


def well():
    """A recess: bronze lip falling to a black floor. The floor is drawn, so a well needs no ground under it."""
    def prof(d):
        return ridge(d, 0.5, 9, 6, 3.5) - 9 * smooth(8, 14, d)

    def dark(d):
        return srgb(3, 3, 2), smooth(8, 12, d)
    return framed(384, 384, prof, 24, 171, BRONZE, 3, dark, centre=True)


def slot():
    """An item slot: thin sunk lip, and the dark strip down its left side that holds the condition bar."""
    def prof(d):
        return ridge(d, 0.5, 8, 5, 3) - 5 * smooth(7, 11, d)

    def dark(d):
        return srgb(24, 20, 15), smooth(7, 10, d)
    p = framed(256, 256, prof, 12, 191, BRONZE, 3, dark)
    y, x = np.mgrid[0:256, 0:256] + 0.5
    d = edge(256, 256, 3)
    strip = (d >= 8) & (x < 24)
    rail = (d >= 8) & (x >= 24) & (x < 28)
    p["z"] = np.where(strip, -6, np.where(rail, 2.5, p["z"]))
    p["rgb"] = np.where(strip[..., None], srgb(17, 14, 11), np.where(rail[..., None], srgb(92, 70, 54), p["rgb"]))
    p["mask"] = p["mask"] | strip | rail
    return p


def button(pressed):
    """A cushion of grey, rendered plain: the renderer turns its light and shade into an overlay for the stone tile."""
    h = w = 256
    d = edge(h, w, 7)
    if pressed:
        z = ridge(d, 0, 7, 5, 3) - 6 * smooth(6, 16, d)
    else:
        z = 12 * smooth(3, 17, d)
    c = np.broadcast_to(srgb(140, 140, 140), (h, w, 3)).copy()
    c = mix(c, srgb(8, 6, 5), 1 - smooth(1.5, 4.5, d))
    return dict(z=z, rgb=c, rough=0.7, metal=0.0, mask=d > 0, tile=False, overlay=srgb(140, 140, 140)[0])


BRASS = (srgb(142, 104, 54), srgb(240, 206, 140), srgb(44, 27, 12))


def rail(vertical):
    """A brass rail with domed studs, 32 dp by 16 dp, that repeats along its length: the frame of the map."""
    h, w = 64, 128
    y, x = np.mgrid[0:h, 0:w] + 0.5
    d = np.minimum(y, h - y)
    z = ridge(d, 3, 40, 9, 6) - 3 * smooth(13, 17, d)
    q = np.hypot(x - w / 2, y - h / 2)
    z = z + 13 * np.sqrt(np.clip(1 - (q / 15) ** 2, 0, 1)) - 4 * ((q >= 15) & (q < 18.5))
    c, bump = patina(h, w, z, 211, *BRASS)
    c = mix(c, srgb(14, 9, 7), np.maximum(1 - smooth(2, 5, d), ((q >= 15) & (q < 18.5)) * 0.8))
    p = dict(z=z + bump * 0.5, rgb=c, rough=0.42, metal=0.4, tile=True)
    if vertical:
        p["z"], p["rgb"] = p["z"].T, p["rgb"].transpose(1, 0, 2)
    return p


def rail_corner():
    """The square block that joins two rails."""
    p = framed(64, 64, lambda d: ridge(d, 3, 60, 13, 7), 60, 231, BRASS, 3, centre=True)
    p["z"], p["rgb"] = screw(p["z"], p["rgb"], 32, 32, 13, 0.7, IRON)
    p["mask"] = p["mask"] | True
    return p


PIECES = {
    "wood": wood, "canvas": canvas, "stone": stone, "slate": slate, "plastic": plastic,
    "frame": frame, "plate": plate, "gold": gold, "well": well, "slot": slot,
    "rail-h": lambda: rail(False), "rail-v": lambda: rail(True), "rail-c": rail_corner,
    "button": lambda: button(False), "button-on": lambda: button(True),
}
