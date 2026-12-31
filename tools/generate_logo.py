"""Generates a cohesive, cozy 32x32 pixel-art logo for Riko AI.

Outputs:
- game/assets/icon.png       (256x256 crisp nearest-neighbor PNG for Godot window/taskbar)
- game/assets/icon.ico       (multi-size 16..256 Windows ICO for Riko.exe)
- docs/media/riko-logo.png   (256x256 crisp PNG for the GitHub README header)
"""

from pathlib import Path
from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parent.parent
GAME_ASSETS = REPO_ROOT / "game" / "assets"
DOCS_MEDIA = REPO_ROOT / "docs" / "media"
GAME_ASSETS.mkdir(parents=True, exist_ok=True)
DOCS_MEDIA.mkdir(parents=True, exist_ok=True)

# Exact Riko AI cozy palette
OUTLINE      = (43, 30, 28, 255)      # #2b1e1c warm espresso
WOOD_DARK    = (104, 63, 46, 255)     # #683f2e
WOOD_MID     = (142, 92, 62, 255)     # #8e5c3e
WOOD_LIGHT   = (186, 134, 92, 255)    # #ba865c

SKY_TOP      = (34, 45, 78, 255)      # #222d4e starry night sky
SKY_BOT      = (56, 72, 114, 255)     # #384872
GOLD_STAR    = (255, 232, 152, 255)   # #ffe898
CREAM        = (250, 242, 224, 255)   # #faf2e0

SKIN         = (247, 214, 188, 255)   # #f7d6bc
SKIN_SHADE   = (230, 188, 158, 255)
BLUSH        = (232, 140, 120, 255)   # #e88c78
HAIR_DARK    = (64, 42, 35, 255)      # #402a23
HAIR_MID     = (86, 58, 46, 255)      # #563a2e
HAIR_HI      = (114, 78, 60, 255)     # #724e3c

SWEATER      = (111, 153, 116, 255)   # #6f9974 cozy sage
SWEATER_DARK = (82, 120, 88, 255)
SCARF        = (217, 115, 84, 255)    # #d97354 warm terracotta
SCARF_DARK   = (176, 82, 58, 255)


def px(img: Image.Image, x: int, y: int, col):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), col)


def fill_rect(d: ImageDraw.ImageDraw, x0: int, y0: int, x1: int, y1: int, col):
    d.rectangle([x0, y0, x1, y1], fill=col)


def build_logo_32() -> Image.Image:
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # 1. Cozy rounded wooden medallion / window badge
    d.rounded_rectangle([1, 1, 30, 30], radius=6, fill=WOOD_MID, outline=OUTLINE, width=1)
    d.rounded_rectangle([2, 2, 29, 29], radius=5, fill=WOOD_LIGHT, outline=WOOD_DARK, width=1)
    d.rounded_rectangle([4, 4, 27, 27], radius=4, fill=SKY_TOP, outline=OUTLINE, width=1)

    # Lower sky twilight gradient band
    fill_rect(d, 5, 16, 26, 26, SKY_BOT)

    # Tiny crescent moon & twinkling pixel stars in background
    px(img, 7, 7, GOLD_STAR)
    px(img, 24, 9, GOLD_STAR)
    px(img, 22, 6, CREAM)
    # Little crescent moon top-left
    fill_rect(d, 6, 6, 8, 8, GOLD_STAR)
    px(img, 6, 6, SKY_TOP)
    px(img, 7, 6, SKY_TOP)

    # 2. Riko's cozy sage sweater & terracotta scarf at bottom of medallion
    d.rounded_rectangle([9, 22, 22, 27], radius=2, fill=SWEATER, outline=OUTLINE, width=1)
    fill_rect(d, 10, 25, 21, 26, SWEATER_DARK)
    # Terracotta scarf + tiny hanging tail
    fill_rect(d, 10, 21, 21, 23, SCARF)
    fill_rect(d, 10, 23, 21, 23, SCARF_DARK)
    fill_rect(d, 18, 23, 20, 26, SCARF)
    px(img, 20, 24, SCARF_DARK)
    px(img, 20, 25, SCARF_DARK)

    # 3. Riko's adorable chibi head
    # Outer hair silhouette
    d.rounded_rectangle([7, 8, 24, 21], radius=5, fill=HAIR_DARK, outline=OUTLINE, width=1)
    # Cute bouncy hair tuft (ahoge) on top!
    fill_rect(d, 15, 5, 17, 7, HAIR_MID)
    px(img, 16, 4, OUTLINE)
    px(img, 17, 5, OUTLINE)
    px(img, 14, 6, OUTLINE)
    px(img, 15, 6, HAIR_HI)

    # Hair highlight band
    fill_rect(d, 10, 9, 21, 11, HAIR_MID)
    fill_rect(d, 12, 9, 19, 10, HAIR_HI)

    # Face oval
    d.rounded_rectangle([9, 12, 22, 21], radius=3, fill=SKIN, outline=OUTLINE, width=1)
    # Subtle chin shade
    fill_rect(d, 10, 20, 21, 20, SKIN_SHADE)

    # Sweeping pixel bangs over forehead
    fill_rect(d, 9, 11, 22, 13, HAIR_DARK)
    fill_rect(d, 11, 11, 20, 12, HAIR_MID)
    px(img, 13, 13, SKIN)
    px(img, 18, 13, SKIN)

    # Side hair locks framing cheeks
    fill_rect(d, 8, 13, 9, 19, HAIR_DARK)
    fill_rect(d, 22, 13, 23, 19, HAIR_DARK)

    # Expressive eyes with warm cream catchlights
    fill_rect(d, 11, 15, 12, 17, OUTLINE)
    fill_rect(d, 19, 15, 20, 17, OUTLINE)
    px(img, 12, 15, CREAM)
    px(img, 20, 15, CREAM)

    # Rosy terracotta blush cheeks
    fill_rect(d, 10, 18, 11, 18, BLUSH)
    fill_rect(d, 20, 18, 21, 18, BLUSH)

    # Cute gentle smile
    fill_rect(d, 15, 19, 16, 19, OUTLINE)

    # Clean re-stroke of inner medallion border so shoulders sit neatly inside the frame
    d.rounded_rectangle([4, 4, 27, 27], radius=4, outline=OUTLINE, width=1)

    return img


def main():
    base32 = build_logo_32()
    logo_256 = base32.resize((256, 256), Image.Resampling.NEAREST)

    icon_png = GAME_ASSETS / "icon.png"
    logo_256.save(icon_png)
    print(f"Saved {icon_png}")

    docs_logo = DOCS_MEDIA / "riko-logo.png"
    logo_256.save(docs_logo)
    print(f"Saved {docs_logo}")

    # Multi-size Windows ICO (crisp nearest-neighbor at every standard Windows Explorer/taskbar size!)
    icon_ico = GAME_ASSETS / "icon.ico"
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    logo_256.save(icon_ico, format="ICO", sizes=sizes)
    print(f"Saved {icon_ico}")


if __name__ == "__main__":
    main()
