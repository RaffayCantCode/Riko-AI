"""
Generates cohesive, cozy top-down 3/4 pixel-art sprites for Riko's room.
All assets share a warm hand-crafted palette (warm espresso outlines, honey wood,
terracotta, sage, cream) so the 2D room and the pixelated 3D chibi Riko blend together.
"""

from pathlib import Path
import math
import random
from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).resolve().parent.parent / "game" / "assets" / "sprites"
OUT_DIR.mkdir(parents=True, exist_ok=True)

# Unified Cozy Palette (RGBA)
OUTLINE = (43, 30, 28, 255)        # #2b1e1c warm espresso
SHADOW  = (35, 22, 20, 115)        # translucent warm shadow

WOOD_DARKEST = (72, 43, 34, 255)
WOOD_DARK    = (104, 63, 46, 255)
WOOD_MID     = (142, 92, 62, 255)
WOOD_LIGHT   = (176, 121, 82, 255)
WOOD_HIGH    = (204, 152, 107, 255)

FLOOR_A = (196, 149, 102, 255)
FLOOR_B = (184, 136, 91, 255)
FLOOR_C = (206, 160, 113, 255)
FLOOR_SEAM = (146, 102, 67, 255)
FLOOR_NAIL = (122, 82, 54, 255)

WALL_TOP    = (238, 223, 200, 255)
WALL_MID    = (224, 205, 178, 255)
WALL_SHADE  = (202, 180, 152, 255)
WAIN_LIGHT  = (132, 86, 58, 255)
WAIN_DARK   = (102, 64, 44, 255)
WAIN_TRIM   = (166, 114, 78, 255)

CREAM       = (246, 238, 220, 255)
CREAM_SHADE = (218, 204, 180, 255)

SAGE_LIGHT  = (150, 186, 146, 255)
SAGE_MID    = (108, 148, 110, 255)
SAGE_DARK   = (74, 108, 80, 255)

TERRA_LIGHT = (224, 136, 104, 255)
TERRA_MID   = (194, 98, 72, 255)
TERRA_DARK  = (146, 68, 50, 255)

GOLD_GLOW   = (255, 235, 168, 255)
GOLD_MID    = (242, 192, 102, 255)
GOLD_DARK   = (184, 132, 64, 255)

SKY_DARK    = (36, 46, 78, 255)
SKY_MID     = (54, 70, 112, 255)
STAR        = (255, 246, 210, 255)

BOOK_COLORS = [
    ((196, 86, 74, 255), (146, 56, 48, 255)),
    ((94, 136, 174, 255), (64, 98, 132, 255)),
    ((108, 154, 108, 255), (76, 114, 78, 255)),
    ((218, 170, 88, 255), (170, 126, 56, 255)),
    ((162, 114, 162, 255), (118, 78, 122, 255)),
    ((228, 212, 184, 255), (186, 168, 140, 255)),
]


def new_img(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def rect(draw, x0, y0, x1, y1, fill, outline=None):
    draw.rectangle([x0, y0, x1, y1], fill=fill, outline=outline)


def make_room_backdrop():
    """Creates the complete cozy 288x184 room shell (walls, floor planks, window, wall art, vines)."""
    w, h = 288, 184
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rng = random.Random(42)

    # Outer wooden wall frame
    rect(d, 0, 0, w - 1, h - 1, WOOD_DARKEST, OUTLINE)
    rect(d, 2, 2, w - 3, h - 3, WOOD_DARK)
    rect(d, 4, 4, w - 5, h - 5, WOOD_MID)
    rect(d, 6, 6, w - 7, h - 7, OUTLINE)

    # Inner room bounds: x = 7..280, y = 7..176
    ix0, iy0, ix1, iy1 = 7, 7, w - 8, h - 8
    wall_bottom = 54

    # Upper plaster wall
    rect(d, ix0, iy0, ix1, wall_bottom - 18, WALL_TOP)
    rect(d, ix0, wall_bottom - 20, ix1, wall_bottom - 18, WALL_MID)
    # Subtle vertical timber beams on wall
    for bx in (ix0 + 18, ix0 + 96, ix0 + 178, ix1 - 22):
        rect(d, bx, iy0, bx + 5, wall_bottom, WOOD_DARK)
        rect(d, bx + 1, iy0, bx + 3, wall_bottom, WOOD_MID)
        d.line([(bx, iy0), (bx, wall_bottom)], fill=OUTLINE)
        d.line([(bx + 5, iy0), (bx + 5, wall_bottom)], fill=OUTLINE)

    # Wainscoting lower wall
    rect(d, ix0, wall_bottom - 17, ix1, wall_bottom, WAIN_LIGHT)
    rect(d, ix0, wall_bottom - 17, ix1, wall_bottom - 15, WAIN_TRIM)
    d.line([(ix0, wall_bottom - 18), (ix1, wall_bottom - 18)], fill=OUTLINE)
    for px in range(ix0 + 4, ix1, 8):
        d.line([(px, wall_bottom - 14), (px, wall_bottom - 2)], fill=WAIN_DARK)
    # Baseboard
    rect(d, ix0, wall_bottom - 2, ix1, wall_bottom, WOOD_DARKEST)
    d.line([(ix0, wall_bottom + 1), (ix1, wall_bottom + 1)], fill=OUTLINE)

    # Cozy Window (centered on back wall)
    wx, wy, ww, wh = 126, 12, 36, 26
    rect(d, wx - 2, wy - 2, wx + ww + 1, wy + wh + 2, OUTLINE)
    rect(d, wx - 1, wy - 1, wx + ww, wy + wh + 1, WOOD_MID)
    rect(d, wx + 1, wy + 1, wx + ww - 2, wy + wh - 2, SKY_DARK)
    rect(d, wx + 1, wy + wh // 2, wx + ww - 2, wy + wh - 2, SKY_MID)
    # Tiny crescent moon & stars
    for sx, sy in [(wx + 6, wy + 5), (wx + 14, wy + 9), (wx + 27, wy + 6), (wx + 22, wy + 15)]:
        img.putpixel((sx, sy), STAR)
    rect(d, wx + 28, wy + 4, wx + 31, wy + 7, GOLD_GLOW)
    rect(d, wx + 27, wy + 4, wx + 29, wy + 6, SKY_DARK)
    # Window muntins
    rect(d, wx + ww // 2 - 1, wy + 1, wx + ww // 2, wy + wh - 2, WOOD_DARK)
    rect(d, wx + 1, wy + wh // 2 - 1, wx + ww - 2, wy + wh // 2, WOOD_DARK)
    # Cozy curtains on sides
    for side in (0, 1):
        cx0 = wx + 1 if side == 0 else wx + ww - 7
        cx1 = wx + 6 if side == 0 else wx + ww - 2
        rect(d, cx0, wy + 1, cx1, wy + wh - 2, TERRA_LIGHT)
        d.line([(cx0 + 2, wy + 1), (cx0 + 2, wy + wh - 2)], fill=TERRA_MID)
        d.line([(cx0 + 4, wy + 1), (cx0 + 4, wy + wh - 2)], fill=TERRA_DARK)
    # Windowsill
    rect(d, wx - 3, wy + wh, wx + ww + 2, wy + wh + 3, WOOD_LIGHT, OUTLINE)

    # Small framed picture on left wall
    px, py = 62, 16
    rect(d, px, py, px + 18, py + 20, WOOD_MID, OUTLINE)
    rect(d, px + 2, py + 2, px + 16, py + 18, CREAM)
    # Tiny flower inside frame
    rect(d, px + 8, py + 10, px + 9, py + 16, SAGE_DARK)
    rect(d, px + 6, py + 12, px + 7, py + 13, SAGE_MID)
    rect(d, px + 10, py + 13, px + 11, py + 14, SAGE_MID)
    rect(d, px + 7, py + 6, px + 10, py + 9, TERRA_LIGHT)
    rect(d, px + 8, py + 7, px + 9, py + 8, GOLD_GLOW)

    # Hanging cozy vines along top wall
    for vx, vlen in [(30, 18), (44, 13), (206, 16), (222, 11)]:
        for dy in range(0, vlen, 3):
            ox = -1 if (dy // 3) % 2 == 0 else 1
            rect(d, vx + ox, iy0 + dy, vx + ox + 2, iy0 + dy + 2, SAGE_MID)
            img.putpixel((vx + ox, iy0 + dy), SAGE_LIGHT)
            img.putpixel((vx + ox + 2, iy0 + dy + 2), SAGE_DARK)

    # Walkable Wooden Plank Floor
    plank_h = 8
    plank_w = 24
    fy0 = wall_bottom + 2
    for row, y in enumerate(range(fy0, iy1 + 1, plank_h)):
        y_end = min(y + plank_h - 1, iy1)
        offset = (row % 2) * (plank_w // 2)
        for x in range(ix0 - offset, ix1 + 1, plank_w):
            x0 = max(ix0, x)
            x1 = min(ix1, x + plank_w - 1)
            if x1 < x0:
                continue
            tone = rng.choice([FLOOR_A, FLOOR_B, FLOOR_C, FLOOR_A])
            rect(d, x0, y, x1, y_end, tone)
            # Subtle wood grain line
            if y + 3 <= y_end:
                d.line([(x0 + 2, y + 3), (x1 - 2, y + 3)], fill=FLOOR_B if tone != FLOOR_B else FLOOR_A)
            # Plank seams
            d.line([(x0, y_end), (x1, y_end)], fill=FLOOR_SEAM)
            if x >= ix0:
                d.line([(x, y), (x, y_end)], fill=FLOOR_SEAM)
                if y + 2 <= y_end and x + 2 <= x1:
                    img.putpixel((x + 2, y + 2), FLOOR_NAIL)

    # Subtle ambient wall shadow on top of floor
    for dy in range(4):
        alpha = 60 - dy * 14
        for x in range(ix0, ix1 + 1):
            base = img.getpixel((x, fy0 + dy))
            img.putpixel(
                (x, fy0 + dy),
                (max(0, base[0] - alpha // 2), max(0, base[1] - alpha // 2), max(0, base[2] - alpha // 2), 255),
            )

    # Bottom doorway mat hint (warm entry mat at bottom center)
    mx, my = 128, iy1 - 14
    rect(d, mx, my, mx + 32, my + 12, CREAM_SHADE, OUTLINE)
    rect(d, mx + 2, my + 2, mx + 30, my + 10, CREAM)
    rect(d, mx + 4, my + 4, mx + 28, my + 8, TERRA_LIGHT)

    img.save(OUT_DIR / "room_backdrop.png")


def make_rug():
    """68x44 woven cozy rug."""
    w, h = 68, 44
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    # Fringe on left and right
    for y in range(4, h - 4, 3):
        rect(d, 0, y, 2, y + 1, CREAM_SHADE)
        rect(d, w - 3, y, w - 1, y + 1, CREAM_SHADE)
    rect(d, 3, 2, w - 4, h - 3, TERRA_DARK, OUTLINE)
    rect(d, 5, 4, w - 6, h - 5, TERRA_MID)
    rect(d, 8, 7, w - 9, h - 8, CREAM_SHADE)
    rect(d, 10, 9, w - 11, h - 10, TERRA_LIGHT)
    # Decorative diamond motifs
    for cx in (22, 34, 46):
        cy = h // 2
        d.polygon([(cx, cy - 6), (cx + 5, cy), (cx, cy + 6), (cx - 5, cy)], fill=CREAM, outline=TERRA_DARK)
        rect(d, cx - 1, cy - 1, cx + 1, cy + 1, SAGE_MID)
    img.save(OUT_DIR / "rug.png")


def make_bed():
    """44x52 cozy wooden bed with pillows and patchwork quilt."""
    w, h = 44, 52
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    # Floor shadow
    rect(d, 3, h - 5, w - 4, h - 1, SHADOW)
    # Headboard
    rect(d, 3, 2, w - 4, 15, WOOD_DARK, OUTLINE)
    rect(d, 5, 4, w - 6, 13, WOOD_MID)
    rect(d, 2, 1, 6, 6, WOOD_LIGHT, OUTLINE)
    rect(d, w - 7, 1, w - 3, 6, WOOD_LIGHT, OUTLINE)
    # Mattress & pillows
    rect(d, 4, 13, w - 5, h - 6, CREAM, OUTLINE)
    rect(d, 7, 14, 20, 22, CREAM, OUTLINE)
    rect(d, 8, 19, 19, 21, CREAM_SHADE)
    rect(d, 23, 14, 36, 22, CREAM, OUTLINE)
    rect(d, 24, 19, 35, 21, CREAM_SHADE)
    # Folded blanket top
    rect(d, 5, 23, w - 6, 27, CREAM_SHADE)
    d.line([(5, 23), (w - 6, 23)], fill=OUTLINE)
    # Cozy patchwork quilt
    colors = [SAGE_MID, TERRA_LIGHT, GOLD_MID, SAGE_LIGHT]
    for r in range(3):
        for c in range(4):
            qx0 = 5 + c * 8
            qy0 = 27 + r * 6
            qx1 = min(w - 6, qx0 + 7)
            qy1 = min(h - 9, qy0 + 5)
            col = colors[(r + c) % len(colors)]
            rect(d, qx0, qy0, qx1, qy1, col)
            d.line([(qx0, qy1), (qx1, qy1)], fill=WOOD_DARK)
    # Footboard
    rect(d, 3, h - 11, w - 4, h - 4, WOOD_DARK, OUTLINE)
    rect(d, 5, h - 9, w - 6, h - 6, WOOD_MID)
    rect(d, 3, h - 5, 7, h - 2, WOOD_DARKEST, OUTLINE)
    rect(d, w - 8, h - 5, w - 4, h - 2, WOOD_DARKEST, OUTLINE)
    img.save(OUT_DIR / "bed.png")


def make_desk():
    """48x32 cozy wooden desk with open book, quill, and small mug."""
    w, h = 48, 32
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    # Floor shadow
    rect(d, 2, h - 5, w - 3, h - 1, SHADOW)
    # Desk legs & drawers
    rect(d, 3, 14, 15, h - 3, WOOD_DARK, OUTLINE)
    rect(d, 5, 16, 13, 21, WOOD_MID, OUTLINE)
    rect(d, 5, 22, 13, 27, WOOD_MID, OUTLINE)
    rect(d, 8, 18, 10, 19, GOLD_MID)
    rect(d, 8, 24, 10, 25, GOLD_MID)
    rect(d, w - 8, 14, w - 4, h - 3, WOOD_DARK, OUTLINE)
    # Desk tabletop
    rect(d, 1, 4, w - 2, 17, WOOD_LIGHT, OUTLINE)
    rect(d, 3, 6, w - 4, 15, WOOD_HIGH)
    rect(d, 2, 15, w - 3, 17, WOOD_MID)
    # Open notebook
    rect(d, 16, 7, 30, 14, CREAM, OUTLINE)
    d.line([(23, 7), (23, 14)], fill=WOOD_DARK)
    d.line([(18, 9), (21, 9)], fill=WOOD_MID)
    d.line([(18, 11), (21, 11)], fill=WOOD_MID)
    d.line([(25, 9), (28, 9)], fill=WOOD_MID)
    # Little mug
    rect(d, 35, 7, 40, 12, TERRA_LIGHT, OUTLINE)
    rect(d, 36, 8, 39, 9, WOOD_DARK)
    # Stack of 2 tiny books on left
    rect(d, 5, 6, 13, 10, SAGE_MID, OUTLINE)
    rect(d, 6, 10, 13, 13, TERRA_MID, OUTLINE)
    img.save(OUT_DIR / "desk.png")


def make_chair():
    """20x24 wooden desk chair facing the desk (backrest on the room side so it wraps behind Riko's back)."""
    w, h = 20, 24
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rect(d, 3, h - 4, w - 4, h - 1, SHADOW)
    # Seat cushion tucked toward the desk (north side)
    rect(d, 3, 5, w - 4, 11, WOOD_LIGHT, OUTLINE)
    rect(d, 5, 6, w - 6, 10, SAGE_MID)
    # Wooden backrest on the south/room side (behind Riko's back when seated!)
    rect(d, 3, 9, w - 4, 18, WOOD_DARK, OUTLINE)
    rect(d, 5, 11, w - 6, 16, WOOD_MID)
    d.line([(5, 10), (w - 6, 10)], fill=WOOD_LIGHT)
    # Back legs
    rect(d, 4, 18, 6, h - 2, WOOD_DARKEST, OUTLINE)
    rect(d, w - 7, 18, w - 5, h - 2, WOOD_DARKEST, OUTLINE)
    img.save(OUT_DIR / "chair.png")


def make_bookshelf():
    """40x52 walnut bookshelf packed with colorful books + top plant."""
    w, h = 40, 52
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rng = random.Random(7)
    rect(d, 3, h - 4, w - 4, h - 1, SHADOW)
    # Main cabinet
    rect(d, 2, 8, w - 3, h - 3, WOOD_DARK, OUTLINE)
    rect(d, 4, 10, w - 5, h - 5, WOOD_DARKEST)
    # 3 shelves of books
    for shelf_y in (12, 24, 36):
        rect(d, 4, shelf_y + 9, w - 5, shelf_y + 11, WOOD_MID)
        bx = 5
        while bx < w - 8:
            bw = rng.choice([3, 4, 4, 5])
            if bx + bw > w - 5:
                break
            bh = rng.choice([7, 8, 9])
            col_main, col_shade = rng.choice(BOOK_COLORS)
            by0 = shelf_y + 9 - bh
            rect(d, bx, by0, bx + bw - 1, shelf_y + 8, col_main)
            d.line([(bx + bw - 1, by0), (bx + bw - 1, shelf_y + 8)], fill=col_shade)
            img.putpixel((bx + 1, by0 + 2), CREAM)
            bx += bw
    # Top lip
    rect(d, 1, 7, w - 2, 10, WOOD_LIGHT, OUTLINE)
    # Cute little potted plant on top-right
    rect(d, 25, 3, 33, 8, TERRA_MID, OUTLINE)
    rect(d, 24, 2, 34, 4, TERRA_LIGHT, OUTLINE)
    for lx, ly in [(26, 0), (29, 0), (31, 1), (27, 1)]:
        rect(d, lx, ly, lx + 2, ly + 2, SAGE_MID)
        img.putpixel((lx, ly), SAGE_LIGHT)
    img.save(OUT_DIR / "bookshelf.png")


def make_lamp():
    """20x34 warm standing lamp."""
    w, h = 20, 34
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rect(d, 4, h - 4, w - 5, h - 1, SHADOW)
    # Base & pole
    rect(d, 6, h - 6, 13, h - 2, GOLD_DARK, OUTLINE)
    rect(d, 9, 14, 10, h - 6, GOLD_DARK)
    # Lampshade
    d.polygon([(5, 4), (14, 4), (17, 14), (2, 14)], fill=GOLD_GLOW, outline=OUTLINE)
    d.line([(6, 6), (13, 6)], fill=CREAM)
    d.line([(4, 12), (15, 12)], fill=GOLD_MID)
    img.save(OUT_DIR / "lamp.png")


def make_armchair():
    """30x30 plush reading armchair."""
    w, h = 30, 30
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rect(d, 3, h - 4, w - 4, h - 1, SHADOW)
    # Backrest
    rect(d, 4, 2, w - 5, 14, TERRA_DARK, OUTLINE)
    rect(d, 6, 4, w - 7, 12, TERRA_MID)
    # Cushion
    rect(d, 6, 12, w - 7, 23, TERRA_LIGHT, OUTLINE)
    # Armrests
    rect(d, 2, 10, 7, 25, TERRA_MID, OUTLINE)
    rect(d, w - 8, 10, w - 3, 25, TERRA_MID, OUTLINE)
    # Wooden feet
    rect(d, 4, 25, 7, h - 2, WOOD_DARKEST, OUTLINE)
    rect(d, w - 8, 25, w - 5, h - 2, WOOD_DARKEST, OUTLINE)
    img.save(OUT_DIR / "armchair.png")


def make_plant():
    """18x24 potted leafy plant."""
    w, h = 18, 24
    img = new_img(w, h)
    d = ImageDraw.Draw(img)
    rect(d, 4, h - 4, w - 5, h - 1, SHADOW)
    # Pot
    rect(d, 5, 13, 12, 21, TERRA_MID, OUTLINE)
    rect(d, 4, 12, 13, 15, TERRA_LIGHT, OUTLINE)
    # Leaves
    for cx, cy, rx, ry, col in [
        (9, 8, 4, 4, SAGE_DARK),
        (5, 9, 3, 2, SAGE_MID),
        (13, 9, 3, 2, SAGE_MID),
        (9, 5, 3, 3, SAGE_LIGHT),
        (7, 7, 2, 2, SAGE_LIGHT),
        (11, 7, 2, 2, SAGE_MID),
    ]:
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=col, outline=OUTLINE)
    img.save(OUT_DIR / "plant.png")


def make_shadow_and_light():
    """Soft contact shadow for Riko + radial warm glow texture for lamps."""
    # Contact shadow 24x12
    sw, sh = 24, 12
    s_img = new_img(sw, sh)
    sd = ImageDraw.Draw(s_img)
    sd.ellipse([2, 2, sw - 3, sh - 3], fill=(35, 22, 20, 95))
    sd.ellipse([5, 4, sw - 6, sh - 5], fill=(35, 22, 20, 125))
    s_img.save(OUT_DIR / "riko_shadow.png")

    # Warm radial glow 128x128
    lw = 128
    l_img = new_img(lw, lw)
    cx = cy = lw / 2.0
    max_r = lw / 2.0
    px = l_img.load()
    for y in range(lw):
        for x in range(lw):
            dist = math.hypot(x - cx, y - cy) / max_r
            if dist < 1.0:
                falloff = (1.0 - dist) ** 2.2
                a = int(falloff * 180)
                px[x, y] = (255, 214, 138, a)
    l_img.save(OUT_DIR / "warm_glow.png")


if __name__ == "__main__":
    make_room_backdrop()
    make_rug()
    make_bed()
    make_desk()
    make_chair()
    make_bookshelf()
    make_lamp()
    make_armchair()
    make_plant()
    make_shadow_and_light()
    print(f"Generated cozy pixel-art assets in {OUT_DIR}")
