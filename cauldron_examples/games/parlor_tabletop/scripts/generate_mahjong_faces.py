#!/usr/bin/env python3
"""
Generates high-resolution (512x680, 2x supersampled) traditional Japanese Riichi Mahjong
engraved face textures (albedo + carved height/bump map) and a seamless warm ivory texture
for Blender 3D rendering and Cauldron3D UV mapping.
"""

import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FACES_DIR = os.path.join(BASE_DIR, "priv", "assets", "mahjong_faces")
TEX_DIR = os.path.join(BASE_DIR, "priv", "assets", "textures")

W, H = 1024, 1360
OUT_W, OUT_H = 512, 680

FONT_PATH = "/System/Library/Fonts/Supplemental/Songti.ttc"
FONT_INDEX = 2  # Songti TC Bold

IVORY_BASE = (247, 241, 227, 255)
INK_NAVY = (22, 38, 66, 255)
INK_BLACK = (24, 28, 36, 255)
INK_RED = (188, 28, 28, 255)
INK_CRIMSON = (158, 20, 24, 255)
INK_GREEN = (18, 108, 64, 255)
INK_JADE = (26, 138, 82, 255)
INK_GOLD = (196, 148, 44, 255)
INK_BLUE = (24, 72, 138, 255)


def make_ivory_texture(width=512, height=512):
    rng = random.Random(42)
    img = Image.new("RGB", (width, height), (246, 240, 225))
    px = img.load()
    # Subtle warm organic bone/ivory striations
    row_bias = [math.sin(y * 0.09) * 2.2 + math.sin(y * 0.27) * 1.1 for y in range(height)]
    for y in range(height):
        for x in range(width):
            grain = math.sin(x * 0.04 + math.sin(y * 0.03) * 2.0) * 1.8
            speck = rng.uniform(-1.6, 1.6)
            delta = row_bias[y] + grain + speck
            r = max(0, min(255, int(246 + delta)))
            g = max(0, min(255, int(240 + delta * 0.95)))
            b = max(0, min(255, int(224 + delta * 0.85)))
            px[x, y] = (r, g, b)
    return img.filter(ImageFilter.GaussianBlur(radius=0.8))


def new_canvas():
    albedo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    height = Image.new("L", (W, H), 255)
    return albedo, height


def save_face(name, ivory_bg, albedo, height):
    composed = ivory_bg.copy()
    composed.alpha_composite(albedo)
    composed = composed.resize((OUT_W, OUT_H), Image.Resampling.LANCZOS)
    bump = height.filter(ImageFilter.GaussianBlur(radius=2.2)).resize(
        (OUT_W, OUT_H), Image.Resampling.LANCZOS
    )
    composed.convert("RGB").save(os.path.join(FACES_DIR, f"{name}_albedo.png"))
    bump.save(os.path.join(FACES_DIR, f"{name}_bump.png"))


def draw_centered_char(adraw, hdraw, char, cx, cy, size, color):
    font = ImageFont.truetype(FONT_PATH, size, index=FONT_INDEX)
    bbox = adraw.textbbox((0, 0), char, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = cx - tw / 2 - bbox[0]
    ty = cy - th / 2 - bbox[1]
    adraw.text((tx, ty), char, font=font, fill=color)
    hdraw.text((tx, ty), char, font=font, fill=40)


def draw_pin_medallion(adraw, hdraw, cx, cy, r, outer_color, inner_color, big=False):
    # Outer engraved ring
    adraw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=outer_color)
    hdraw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=50)

    # Ivory groove
    r2 = r * 0.80
    adraw.ellipse((cx - r2, cy - r2, cx + r2, cy + r2), fill=IVORY_BASE)
    hdraw.ellipse((cx - r2, cy - r2, cx + r2, cy + r2), fill=220)

    # Scalloped petals
    petals = 8 if big else 6
    pr = r * (0.18 if big else 0.21)
    ring_r = r * 0.56
    for i in range(petals):
        ang = (2 * math.pi * i) / petals - math.pi / 2
        px = cx + math.cos(ang) * ring_r
        py = cy + math.sin(ang) * ring_r
        adraw.ellipse((px - pr, py - pr, px + pr, py + pr), fill=outer_color)
        hdraw.ellipse((px - pr, py - pr, px + pr, py + pr), fill=55)

    # Inner decorative core
    r3 = r * 0.44
    adraw.ellipse((cx - r3, cy - r3, cx + r3, cy + r3), fill=inner_color)
    hdraw.ellipse((cx - r3, cy - r3, cx + r3, cy + r3), fill=35)

    # Ivory dot & center jewel
    r4 = r * 0.24
    adraw.ellipse((cx - r4, cy - r4, cx + r4, cy + r4), fill=IVORY_BASE)
    hdraw.ellipse((cx - r4, cy - r4, cx + r4, cy + r4), fill=215)

    r5 = r * 0.13
    adraw.ellipse((cx - r5, cy - r5, cx + r5, cy + r5), fill=outer_color)
    hdraw.ellipse((cx - r5, cy - r5, cx + r5, cy + r5), fill=40)


def draw_bamboo_stalk(adraw, hdraw, cx, cy, w, h, color, tilt_deg=0.0):
    # Create rotated stalk patch when tilted (for 8-sou)
    if abs(tilt_deg) > 0.1:
        pad = int(max(w, h) * 1.6)
        patch_a = Image.new("RGBA", (pad, pad), (0, 0, 0, 0))
        patch_h = Image.new("L", (pad, pad), 255)
        draw_bamboo_stalk(
            ImageDraw.Draw(patch_a), ImageDraw.Draw(patch_h), pad / 2, pad / 2, w, h, color, 0.0
        )
        ra = patch_a.rotate(tilt_deg, resample=Image.Resampling.BICUBIC)
        rh = patch_h.rotate(tilt_deg, resample=Image.Resampling.BICUBIC, fillcolor=255)
        ox, oy = int(cx - pad / 2), int(cy - pad / 2)
        adraw._image.alpha_composite(ra, (ox, oy))
        hdraw._image.paste(rh, (ox, oy), rh.point(lambda p: 255 if p < 245 else 0))
        return

    hw = w / 2
    hh = h / 2
    top_y = cy - hh
    bot_y = cy + hh
    mid_y = cy

    # Upper & lower carved bamboo culms
    seg_inset = hw * 0.18
    adraw.rounded_rectangle(
        (cx - hw + seg_inset, top_y + w * 0.28, cx + hw - seg_inset, bot_y - w * 0.28),
        radius=hw * 0.45,
        fill=color,
    )
    hdraw.rounded_rectangle(
        (cx - hw + seg_inset, top_y + w * 0.28, cx + hw - seg_inset, bot_y - w * 0.28),
        radius=hw * 0.45,
        fill=45,
    )

    # Top, middle, and bottom bamboo nodes (flared caps)
    node_h = max(14, w * 0.34)
    for ny in (top_y + node_h * 0.65, mid_y, bot_y - node_h * 0.65):
        adraw.rounded_rectangle(
            (cx - hw, ny - node_h / 2, cx + hw, ny + node_h / 2),
            radius=node_h * 0.45,
            fill=color,
        )
        hdraw.rounded_rectangle(
            (cx - hw, ny - node_h / 2, cx + hw, ny + node_h / 2),
            radius=node_h * 0.45,
            fill=35,
        )

    # Crisp ivory central specular ridge along both segments
    ridge_w = max(5, w * 0.14)
    for sy0, sy1 in ((top_y + node_h * 1.15, mid_y - node_h * 0.65), (mid_y + node_h * 0.65, bot_y - node_h * 1.15)):
        adraw.rounded_rectangle(
            (cx - ridge_w / 2, sy0, cx + ridge_w / 2, sy1),
            radius=ridge_w / 2,
            fill=IVORY_BASE,
        )
        hdraw.rounded_rectangle(
            (cx - ridge_w / 2, sy0, cx + ridge_w / 2, sy1),
            radius=ridge_w / 2,
            fill=225,
        )


def draw_sou1_bird(adraw, hdraw):
    # Traditional Japanese Riichi 1-Sou ornate peacock / crane
    cx, cy = W / 2, H / 2 + 20

    # Fan of 5 emerald & gold tail feathers behind body
    tail_angles = [-36, -18, 0, 18, 36]
    for idx, deg in enumerate(tail_angles):
        rad = math.radians(deg)
        tip_x = cx + math.sin(rad) * 330
        tip_y = cy + 90 + math.cos(rad) * 340
        pts = [
            (cx + math.sin(rad - 0.18) * 60, cy + 70),
            (cx + math.sin(rad - 0.10) * 260, cy + 80 + math.cos(rad) * 260),
            (tip_x, tip_y),
            (cx + math.sin(rad + 0.10) * 260, cy + 80 + math.cos(rad) * 260),
            (cx + math.sin(rad + 0.18) * 60, cy + 70),
        ]
        col = INK_GREEN if idx % 2 == 0 else INK_BLUE
        adraw.polygon(pts, fill=col)
        hdraw.polygon(pts, fill=45)
        # Peacock eye gem near tip
        gx = cx + math.sin(rad) * 265
        gy = cy + 95 + math.cos(rad) * 265
        adraw.ellipse((gx - 28, gy - 28, gx + 28, gy + 28), fill=IVORY_BASE)
        hdraw.ellipse((gx - 28, gy - 28, gx + 28, gy + 28), fill=215)
        adraw.ellipse((gx - 18, gy - 18, gx + 18, gy + 18), fill=INK_RED)
        hdraw.ellipse((gx - 18, gy - 18, gx + 18, gy + 18), fill=40)

    # Spread stylized wings (left & right)
    for side in (-1, 1):
        wing = [
            (cx + side * 40, cy - 40),
            (cx + side * 320, cy - 170),
            (cx + side * 355, cy - 55),
            (cx + side * 290, cy + 60),
            (cx + side * 95, cy + 85),
        ]
        adraw.polygon(wing, fill=INK_GREEN)
        hdraw.polygon(wing, fill=40)
        # Inner crimson wing feather band
        inner_wing = [
            (cx + side * 85, cy - 25),
            (cx + side * 270, cy - 110),
            (cx + side * 285, cy - 30),
            (cx + side * 220, cy + 35),
            (cx + side * 110, cy + 45),
        ]
        adraw.polygon(inner_wing, fill=INK_RED)
        hdraw.polygon(inner_wing, fill=55)
        # Ivory feather quill notches
        for k in range(3):
            y0 = cy - 60 + k * 42
            adraw.line(
                (cx + side * 115, y0 + 18, cx + side * 255, y0 - 15),
                fill=IVORY_BASE,
                width=11,
            )
            hdraw.line(
                (cx + side * 115, y0 + 18, cx + side * 255, y0 - 15),
                fill=220,
                width=11,
            )

    # Plump sculpted indigo/green body
    adraw.ellipse((cx - 115, cy - 95, cx + 115, cy + 160), fill=INK_NAVY)
    hdraw.ellipse((cx - 115, cy - 95, cx + 115, cy + 160), fill=38)
    adraw.ellipse((cx - 72, cy - 35, cx + 72, cy + 120), fill=INK_GOLD)
    hdraw.ellipse((cx - 72, cy - 35, cx + 72, cy + 120), fill=58)

    # Graceful curved neck & head
    adraw.rounded_rectangle((cx - 46, cy - 290, cx + 46, cy - 60), radius=42, fill=INK_GREEN)
    hdraw.rounded_rectangle((cx - 46, cy - 290, cx + 46, cy - 60), radius=42, fill=40)
    adraw.ellipse((cx - 82, cy - 395, cx + 82, cy - 235), fill=INK_GREEN)
    hdraw.ellipse((cx - 82, cy - 395, cx + 82, cy - 235), fill=38)

    # Crown crest (3 crimson plumes)
    for dx, dy in ((-55, -455), (0, -485), (55, -455)):
        adraw.line((cx, cy - 375, cx + dx, cy + dy), fill=INK_RED, width=16)
        hdraw.line((cx, cy - 375, cx + dx, cy + dy), fill=45, width=16)
        adraw.ellipse((cx + dx - 22, cy + dy - 22, cx + dx + 22, cy + dy + 22), fill=INK_RED)
        hdraw.ellipse((cx + dx - 22, cy + dy - 22, cx + dx + 22, cy + dy + 22), fill=38)

    # Beak & eye
    beak = [(cx + 68, cy - 332), (cx + 158, cy - 305), (cx + 68, cy - 278)]
    adraw.polygon(beak, fill=INK_GOLD)
    hdraw.polygon(beak, fill=48)
    adraw.ellipse((cx + 10, cy - 342, cx + 52, cy - 300), fill=IVORY_BASE)
    hdraw.ellipse((cx + 10, cy - 342, cx + 52, cy - 300), fill=225)
    adraw.ellipse((cx + 22, cy - 330, cx + 44, cy - 308), fill=INK_BLACK)
    hdraw.ellipse((cx + 22, cy - 330, cx + 44, cy - 308), fill=30)


def load_imachine_ivory(width=512, height=512):
    ref_path = os.path.join(BASE_DIR, "priv", "assets", "imachine_refs", "antique_ivory_texture.jpg")
    if os.path.exists(ref_path):
        im = Image.open(ref_path).convert("RGB")
        iw, ih = im.size
        crop = im.crop((int(iw * 0.06), int(ih * 0.06), int(iw * 0.94), int(ih * 0.94)))
        return crop.resize((width, height), Image.Resampling.LANCZOS)
    return make_ivory_texture(width, height)


def save_imachine_inlay_face(name, ref_filename, ivory_bg, crop_box):
    ref_path = os.path.join(BASE_DIR, "priv", "assets", "imachine_refs", ref_filename)
    if not os.path.exists(ref_path):
        return False
    im = Image.open(ref_path).convert("RGB")
    iw, ih = im.size
    x0, y0, x1, y1 = crop_box
    cropped = im.crop((int(iw * x0), int(ih * y0), int(iw * x1), int(ih * y1)))
    face = cropped.resize((OUT_W, OUT_H), Image.Resampling.LANCZOS)

    # Sample ivory reference from corners of the cropped interior
    px = face.load()
    corners = [
        px[12, 12],
        px[OUT_W - 13, 12],
        px[12, OUT_H - 13],
        px[OUT_W - 13, OUT_H - 13],
    ]
    bg_r = sum(c[0] for c in corners) / 4.0
    bg_g = sum(c[1] for c in corners) / 4.0
    bg_b = sum(c[2] for c in corners) / 4.0

    # Derive carved bump map + feathered blend onto imachine ivory_bg at edges
    base_rgb = ivory_bg.resize((OUT_W, OUT_H), Image.Resampling.LANCZOS).convert("RGB")
    bpx = base_rgb.load()
    bump = Image.new("L", (OUT_W, OUT_H), 255)
    hpx = bump.load()
    out = Image.new("RGB", (OUT_W, OUT_H))
    opx = out.load()

    # Match corner ivory tone to base ivory_bg average
    target = bpx[OUT_W // 2, 16]
    scale_r = target[0] / max(1.0, bg_r)
    scale_g = target[1] / max(1.0, bg_g)
    scale_b = target[2] / max(1.0, bg_b)

    edge_pad = 36.0
    for y in range(OUT_H):
        for x in range(OUT_W):
            r, g, b = px[x, y]
            dist = math.sqrt((r - bg_r) ** 2 + (g - bg_g) ** 2 + (b - bg_b) ** 2)
            # Soft mask for carved emblem vs ivory background
            emb = max(0.0, min(1.0, (dist - 18.0) / 38.0))
            # Edge feather so seam with ivory_bg is invisible
            ex = min(x, OUT_W - 1 - x) / edge_pad
            ey = min(y, OUT_H - 1 - y) / edge_pad
            ef = max(0.0, min(1.0, min(ex, ey)))
            alpha = max(emb, ef * 0.72)

            mr = max(0, min(255, int(r * (1.0 - (1.0 - scale_r) * (1.0 - emb)))))
            mg = max(0, min(255, int(g * (1.0 - (1.0 - scale_g) * (1.0 - emb)))))
            mb = max(0, min(255, int(b * (1.0 - (1.0 - scale_b) * (1.0 - emb)))))

            br, bg_c, bb = bpx[x, y]
            opx[x, y] = (
                int(br * (1.0 - alpha) + mr * alpha),
                int(bg_c * (1.0 - alpha) + mg * alpha),
                int(bb * (1.0 - alpha) + mb * alpha),
            )
            hpx[x, y] = int(255 - emb * 215)

    bump = bump.filter(ImageFilter.GaussianBlur(radius=1.4))
    out.save(os.path.join(FACES_DIR, f"{name}_albedo.png"))
    bump.save(os.path.join(FACES_DIR, f"{name}_bump.png"))
    return True


def build_all():
    os.makedirs(FACES_DIR, exist_ok=True)
    os.makedirs(TEX_DIR, exist_ok=True)

    ivory_tile = load_imachine_ivory(512, 512)
    ivory_tile.save(os.path.join(TEX_DIR, "ivory_texture.png"))
    ivory_bg = ivory_tile.resize((W, H), Image.Resampling.BICUBIC).convert("RGBA")

    # 1. Manzu (1-9 Characters)
    man_nums = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
    for i, ch in enumerate(man_nums, 1):
        a, h = new_canvas()
        ad, hd = ImageDraw.Draw(a), ImageDraw.Draw(h)
        draw_centered_char(ad, hd, ch, W / 2, H * 0.30, 410, INK_NAVY)
        draw_centered_char(ad, hd, "萬", W / 2, H * 0.72, 430, INK_RED)
        save_face(f"man_{i}", ivory_bg, a, h)

    # 2. Pinzu (1-9 Circles/Coins)
    pin_layouts = {
        1: [(0.50, 0.50, 290, INK_RED, INK_GREEN, True)],
        2: [(0.50, 0.30, 175, INK_GREEN, INK_RED, False), (0.50, 0.70, 175, INK_BLUE, INK_RED, False)],
        3: [
            (0.28, 0.24, 145, INK_BLUE, INK_RED, False),
            (0.50, 0.50, 145, INK_RED, INK_GREEN, False),
            (0.72, 0.76, 145, INK_GREEN, INK_RED, False),
        ],
        4: [
            (0.30, 0.28, 155, INK_BLUE, INK_RED, False),
            (0.70, 0.28, 155, INK_GREEN, INK_RED, False),
            (0.30, 0.72, 155, INK_GREEN, INK_RED, False),
            (0.70, 0.72, 155, INK_BLUE, INK_RED, False),
        ],
        5: [
            (0.28, 0.24, 138, INK_BLUE, INK_RED, False),
            (0.72, 0.24, 138, INK_GREEN, INK_RED, False),
            (0.50, 0.50, 138, INK_RED, INK_GREEN, False),
            (0.28, 0.76, 138, INK_GREEN, INK_RED, False),
            (0.72, 0.76, 138, INK_BLUE, INK_RED, False),
        ],
        6: [
            (0.30, 0.22, 135, INK_GREEN, INK_RED, False),
            (0.70, 0.22, 135, INK_GREEN, INK_RED, False),
            (0.30, 0.55, 135, INK_RED, INK_GREEN, False),
            (0.70, 0.55, 135, INK_RED, INK_GREEN, False),
            (0.30, 0.80, 135, INK_RED, INK_GREEN, False),
            (0.70, 0.80, 135, INK_RED, INK_GREEN, False),
        ],
        7: [
            (0.24, 0.19, 118, INK_GREEN, INK_RED, False),
            (0.50, 0.27, 118, INK_GREEN, INK_RED, False),
            (0.76, 0.35, 118, INK_GREEN, INK_RED, False),
            (0.30, 0.60, 128, INK_RED, INK_GREEN, False),
            (0.70, 0.60, 128, INK_RED, INK_GREEN, False),
            (0.30, 0.83, 128, INK_RED, INK_GREEN, False),
            (0.70, 0.83, 128, INK_RED, INK_GREEN, False),
        ],
        8: [
            (0.30, 0.18, 118, INK_BLUE, INK_RED, False),
            (0.70, 0.18, 118, INK_BLUE, INK_RED, False),
            (0.30, 0.39, 118, INK_BLUE, INK_RED, False),
            (0.70, 0.39, 118, INK_BLUE, INK_RED, False),
            (0.30, 0.61, 118, INK_BLUE, INK_RED, False),
            (0.70, 0.61, 118, INK_BLUE, INK_RED, False),
            (0.30, 0.82, 118, INK_BLUE, INK_RED, False),
            (0.70, 0.82, 118, INK_BLUE, INK_RED, False),
        ],
        9: [
            (0.24, 0.21, 118, INK_GREEN, INK_RED, False),
            (0.50, 0.21, 118, INK_GREEN, INK_RED, False),
            (0.76, 0.21, 118, INK_GREEN, INK_RED, False),
            (0.24, 0.50, 118, INK_RED, INK_GREEN, False),
            (0.50, 0.50, 118, INK_RED, INK_GREEN, False),
            (0.76, 0.50, 118, INK_RED, INK_GREEN, False),
            (0.24, 0.79, 118, INK_BLUE, INK_RED, False),
            (0.50, 0.79, 118, INK_BLUE, INK_RED, False),
            (0.76, 0.79, 118, INK_BLUE, INK_RED, False),
        ],
    }
    for i, specs in pin_layouts.items():
        if i == 1 and save_imachine_inlay_face(
            "pin_1", "pin_1_rosette_tile.jpg", ivory_bg, (0.14, 0.14, 0.86, 0.85)
        ):
            continue
        a, h = new_canvas()
        ad, hd = ImageDraw.Draw(a), ImageDraw.Draw(h)
        for fx, fy, r, oc, ic, big in specs:
            draw_pin_medallion(ad, hd, W * fx, H * fy, r, oc, ic, big)
        save_face(f"pin_{i}", ivory_bg, a, h)

    # 3. Souzu (1-9 Bamboo)
    if not save_imachine_inlay_face(
        "sou_1", "sou_1_peacock_tile.jpg", ivory_bg, (0.15, 0.13, 0.85, 0.86)
    ):
        a1, h1 = new_canvas()
        draw_sou1_bird(ImageDraw.Draw(a1), ImageDraw.Draw(h1))
        save_face("sou_1", ivory_bg, a1, h1)

    sou_layouts = {
        2: [(0.50, 0.29, 128, 390, INK_BLUE, 0), (0.50, 0.71, 128, 390, INK_GREEN, 0)],
        3: [
            (0.50, 0.27, 115, 360, INK_BLUE, 0),
            (0.30, 0.71, 115, 360, INK_GREEN, 0),
            (0.70, 0.71, 115, 360, INK_GREEN, 0),
        ],
        4: [
            (0.31, 0.29, 118, 370, INK_BLUE, 0),
            (0.69, 0.29, 118, 370, INK_GREEN, 0),
            (0.31, 0.71, 118, 370, INK_GREEN, 0),
            (0.69, 0.71, 118, 370, INK_BLUE, 0),
        ],
        5: [
            (0.26, 0.29, 108, 360, INK_GREEN, 0),
            (0.74, 0.29, 108, 360, INK_BLUE, 0),
            (0.50, 0.50, 108, 360, INK_RED, 0),
            (0.26, 0.71, 108, 360, INK_BLUE, 0),
            (0.74, 0.71, 108, 360, INK_GREEN, 0),
        ],
        6: [
            (0.25, 0.29, 106, 360, INK_GREEN, 0),
            (0.50, 0.29, 106, 360, INK_GREEN, 0),
            (0.75, 0.29, 106, 360, INK_GREEN, 0),
            (0.25, 0.71, 106, 360, INK_BLUE, 0),
            (0.50, 0.71, 106, 360, INK_BLUE, 0),
            (0.75, 0.71, 106, 360, INK_BLUE, 0),
        ],
        7: [
            (0.50, 0.19, 98, 280, INK_RED, 0),
            (0.25, 0.50, 98, 285, INK_GREEN, 0),
            (0.50, 0.50, 98, 285, INK_BLUE, 0),
            (0.75, 0.50, 98, 285, INK_GREEN, 0),
            (0.25, 0.80, 98, 285, INK_GREEN, 0),
            (0.50, 0.80, 98, 285, INK_BLUE, 0),
            (0.75, 0.80, 98, 285, INK_GREEN, 0),
        ],
        8: [
            (0.22, 0.27, 94, 330, INK_GREEN, 0),
            (0.41, 0.28, 90, 310, INK_BLUE, 28),
            (0.59, 0.28, 90, 310, INK_BLUE, -28),
            (0.78, 0.27, 94, 330, INK_GREEN, 0),
            (0.22, 0.73, 94, 330, INK_GREEN, 0),
            (0.41, 0.72, 90, 310, INK_BLUE, -28),
            (0.59, 0.72, 90, 310, INK_BLUE, 28),
            (0.78, 0.73, 94, 330, INK_GREEN, 0),
        ],
        9: [
            (0.24, 0.20, 96, 285, INK_RED, 0),
            (0.50, 0.20, 96, 285, INK_BLUE, 0),
            (0.76, 0.20, 96, 285, INK_GREEN, 0),
            (0.24, 0.50, 96, 285, INK_RED, 0),
            (0.50, 0.50, 96, 285, INK_BLUE, 0),
            (0.76, 0.50, 96, 285, INK_GREEN, 0),
            (0.24, 0.80, 96, 285, INK_RED, 0),
            (0.50, 0.80, 96, 285, INK_BLUE, 0),
            (0.76, 0.80, 96, 285, INK_GREEN, 0),
        ],
    }
    for i, specs in sou_layouts.items():
        a, h = new_canvas()
        ad, hd = ImageDraw.Draw(a), ImageDraw.Draw(h)
        for fx, fy, sw, sh, col, tilt in specs:
            draw_bamboo_stalk(ad, hd, W * fx, H * fy, sw, sh, col, tilt)
        save_face(f"sou_{i}", ivory_bg, a, h)

    # 4. Winds
    for name, ch in [("wind_east", "東"), ("wind_south", "南"), ("wind_west", "西"), ("wind_north", "北")]:
        a, h = new_canvas()
        ad, hd = ImageDraw.Draw(a), ImageDraw.Draw(h)
        draw_centered_char(ad, hd, ch, W / 2, H * 0.50, 620, INK_BLACK)
        save_face(name, ivory_bg, a, h)

    # 5. Dragons
    # White Dragon (Haku) — classic ornate blue carved frame
    aw, hw = new_canvas()
    adw, hdw = ImageDraw.Draw(aw), ImageDraw.Draw(hw)
    adw.rounded_rectangle((145, 170, W - 145, H - 170), radius=48, outline=INK_BLUE, width=28)
    hdw.rounded_rectangle((145, 170, W - 145, H - 170), radius=48, outline=45, width=28)
    adw.rounded_rectangle((198, 224, W - 198, H - 224), radius=30, outline=INK_BLUE, width=12)
    hdw.rounded_rectangle((198, 224, W - 198, H - 224), radius=30, outline=75, width=12)
    for cx_k, cy_k in [(215, 240), (W - 215, 240), (215, H - 240), (W - 215, H - 240)]:
        adw.ellipse((cx_k - 24, cy_k - 24, cx_k + 24, cy_k + 24), outline=INK_BLUE, width=10)
        hdw.ellipse((cx_k - 24, cy_k - 24, cx_k + 24, cy_k + 24), outline=55, width=10)
    save_face("dragon_white", ivory_bg, aw, hw)

    for name, ch, col in [("dragon_green", "發", INK_GREEN), ("dragon_red", "中", INK_RED)]:
        a, h = new_canvas()
        ad, hd = ImageDraw.Draw(a), ImageDraw.Draw(h)
        draw_centered_char(ad, hd, ch, W / 2, H * 0.50, 640, col)
        save_face(name, ivory_bg, a, h)

    print("Generated 34 engraved Mahjong face albedo + bump maps in", FACES_DIR)


if __name__ == "__main__":
    build_all()
