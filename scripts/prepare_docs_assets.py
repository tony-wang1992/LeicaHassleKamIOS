#!/usr/bin/env python3
"""
Generate open-source documentation & GitHub Pages visual assets for LeicaHassleKamIOS v1.0.0:
1. Computes SHA-256 checksums for both v1.0.0 IPAs -> SHA256SUMS.txt
2. Copies all 13 rounded 256x256 icon previews -> docs/assets/icons/
3. Copies 3 sample photos from HassleKamIOS (read-only) -> docs/assets/samples/
4. Renders 3 showcase banners:
   - docs/assets/readme-hero.png (1280x560)
   - docs/assets/readme-icons-grid.png (1200x460)
   - docs/assets/readme-widgets-preview.png (1200x420)
"""

from __future__ import annotations

import hashlib
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
HASSLE_SAMPLES = Path(r"C:\Users\WIN11\.gemini\antigravity\scratch\HassleKamIOS\docs\assets\samples")
FUSION_ASSETS = ROOT / "Resources" / "FusionAssets.xcassets"
DOCS_ASSETS = ROOT / "docs" / "assets"
ICONS_OUT = DOCS_ASSETS / "icons"
SAMPLES_OUT = DOCS_ASSETS / "samples"

ICON_MAP = [
    ("AppIcon", "fusion-default.png", "双镜融合"),
    ("LeicaClassic", "leica-classic.png", "经典黑"),
    ("LeicaRed", "leica-red.png", "徕卡红"),
    ("LeicaSilver", "leica-silver.png", "M11银铬"),
    ("LeicaSafari", "leica-safari.png", "军绿限量"),
    ("LeicaM9", "leica-m9.png", "M9钛灰"),
    ("LeicaNoctilux", "leica-noctilux.png", "夜神光圈"),
    ("HassleDefault", "hassle-default.png", "哈苏默认"),
    ("NoelHat", "noel-hat.png", "圣诞帽"),
    ("NoelSnow", "noel-snow.png", "落雪"),
    ("NoelPine", "noel-pine.png", "松枝"),
    ("NoelNordicRed", "noel-red.png", "北欧红"),
    ("NoelLaurel", "noel-laurel.png", "月桂"),
]


def load_font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = [
        r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
    ]
    for path in candidates:
        p = Path(path)
        if p.exists():
            try:
                return ImageFont.truetype(str(p), size=size)
            except Exception:
                continue
    return ImageFont.load_default()


def fit_cover(img: Image.Image, tw: int, th: int) -> Image.Image:
    sw, sh = img.size
    sr = sw / max(sh, 1)
    tr = tw / max(th, 1)
    if sr > tr:
        nw = int(sh * tr)
        left = (sw - nw) // 2
        crop = img.crop((left, 0, left + nw, sh))
    else:
        nh = int(sw / tr)
        top = (sh - nh) // 2
        crop = img.crop((0, top, sw, top + nh))
    return crop.resize((tw, th), Image.Resampling.LANCZOS)


def sha256_file(path: Path) -> tuple[str, int]:
    h = hashlib.sha256()
    total = 0
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
            total += len(chunk)
    return h.hexdigest(), total


def write_checksums() -> None:
    lines = []
    for name in ("HassleLeicaKamIOS-Fusion-v1.0.0.ipa", "LeicaKamIOS-Standalone-v1.0.0.ipa"):
        p = ROOT / "dist" / name
        digest, size = sha256_file(p)
        lines.append(f"{digest}  {name}")
        print(f"[sha256] {name}: {digest} ({size:,} bytes)")
    (ROOT / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")


def copy_icons_and_samples() -> None:
    ICONS_OUT.mkdir(parents=True, exist_ok=True)
    for asset_key, out_name, _ in ICON_MAP:
        src = FUSION_ASSETS / f"IconPreview_{asset_key}.imageset" / f"IconPreview_{asset_key}.png"
        if not src.exists():
            raise FileNotFoundError(f"Missing icon preview: {src}")
        shutil.copy2(src, ICONS_OUT / out_name)
    print(f"[icons] Copied {len(ICON_MAP)} rounded icon previews to docs/assets/icons/")

    SAMPLES_OUT.mkdir(parents=True, exist_ok=True)
    for fname in ("xpan-65-24.jpg", "x2d-4-3.jpg", "starburst.jpg"):
        src = HASSLE_SAMPLES / fname
        if not src.exists():
            raise FileNotFoundError(f"Missing sample: {src}")
        shutil.copy2(src, SAMPLES_OUT / fname)
    print("[samples] Copied 3 reference samples to docs/assets/samples/")


def generate_readme_hero() -> None:
    W, H = 1280, 560
    canvas = Image.new("RGBA", (W, H), (8, 9, 10, 255))
    draw = ImageDraw.Draw(canvas)

    # Obsidian background with subtle top-left crimson & right amber depth
    for y in range(H):
        t = y / H
        r = int(12 + 10 * (1 - t))
        g = int(11 + 8 * (1 - t))
        b = int(13 + 8 * (1 - t))
        draw.line([(0, y), (W, y)], fill=(r, g, b, 255))

    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([(-80, 40), (460, 520)], fill=(226, 6, 19, 44))      # Leica Red glow
    gd.ellipse([(700, 10), (1260, 490)], fill=(255, 106, 0, 42))    # Hasselblad Orange glow
    gd.ellipse([(520, 260), (980, 580)], fill=(244, 207, 141, 22))  # Gold glow
    glow = glow.filter(ImageFilter.GaussianBlur(72))
    canvas = Image.alpha_composite(canvas, glow)
    draw = ImageDraw.Draw(canvas)

    # Right showcase: Leica Instant M9 Gallery Card (tilted subtly behind)
    m9_src = SAMPLES_OUT / "x2d-4-3.jpg"
    if m9_src.exists():
        m9_photo = fit_cover(Image.open(m9_src).convert("RGB"), 340, 255)
        card = Image.new("RGBA", (376, 336), (245, 241, 233, 255))
        cd = ImageDraw.Draw(card)
        card.paste(m9_photo, (18, 18))
        cd.rectangle([(18, 18), (358, 273)], outline=(40, 40, 42, 70), width=1)
        # Red dot
        cd.ellipse([(22, 286), (62, 326)], fill=(226, 6, 19, 255))
        cd.text((31, 297), "L", fill=(255, 255, 255, 255), font=load_font(18, bold=True))
        cd.text((76, 288), "LEICA M9 · INSTANT", fill=(24, 24, 26, 255), font=load_font(15, bold=True))
        cd.text((76, 310), "Xiaomi 17 Ultra by Leica", fill=(104, 102, 98, 255), font=load_font(12))
        canvas.paste(card, (844, 70), card)

    # Right foreground showcase: XPAN 65:24 Film Strip
    xpan_src = SAMPLES_OUT / "xpan-65-24.jpg"
    if xpan_src.exists():
        xp = fit_cover(Image.open(xpan_src).convert("RGB"), 516, 191)
        strip = Image.new("RGBA", (544, 244), (16, 16, 18, 255))
        sd = ImageDraw.Draw(strip)
        for i in range(12):
            sx = 16 + i * 44
            sd.rounded_rectangle([(sx, 8), (sx + 18, 17)], radius=3, fill=(52, 52, 56, 255))
            sd.rounded_rectangle([(sx, 227), (sx + 18, 236)], radius=3, fill=(52, 52, 56, 255))
        strip.paste(xp, (14, 26))
        sd.rectangle([(14, 26), (530, 217)], outline=(244, 207, 141, 110), width=1)
        canvas.paste(strip, (676, 262), strip)

    # Dual icons side-by-side (Fusion + Standalone Leica)
    fusion_ic = Image.open(ICONS_OUT / "fusion-default.png").convert("RGBA").resize((98, 98), Image.Resampling.LANCZOS)
    leica_ic = Image.open(ICONS_OUT / "leica-classic.png").convert("RGBA").resize((98, 98), Image.Resampling.LANCZOS)
    canvas.paste(fusion_ic, (68, 78), fusion_ic)
    draw.text((180, 112), "×", fill=(244, 207, 141, 220), font=load_font(28, bold=True))
    canvas.paste(leica_ic, (214, 78), leica_ic)

    # Pill top-right
    draw.rounded_rectangle([(676, 76), (826, 110)], radius=17, fill=(226, 6, 19, 55), outline=(226, 6, 19, 200), width=1)
    draw.text((696, 84), "v1.0.0 双版本", fill=(255, 232, 232, 255), font=load_font(15, bold=True))

    # Main typography
    draw.text((68, 198), "NATIVE iOS 16+  ·  DUAL-EDITION RELEASE  ·  MIT", fill=(244, 207, 141, 255), font=load_font(15, bold=True))
    draw.text((68, 228), "Hassle × Leica", fill=(255, 255, 255, 255), font=load_font(56, bold=True))
    draw.text((68, 306), "徕卡红标与哈苏中画幅，一次装进 iPhone", fill=(228, 228, 230, 255), font=load_font(22))
    draw.text((68, 348), "融合版 (Hassle×Leica)  +  单独徕卡版 (Leica Kam)", fill=(166, 170, 176, 255), font=load_font(17))

    # Feature chips
    chips = [
        ("徕卡经典 / 生动 / M9", (226, 6, 19)),
        ("ESP 背屏 16:10", (226, 6, 19)),
        ("XPAN & X2D II", (255, 106, 0)),
        ("13 款图标 · 6 款小部件", (244, 207, 141)),
    ]
    cx, cy = 68, 404
    fb = load_font(15, bold=True)
    for idx, (label, col) in enumerate(chips):
        if idx == 2:
            cx = 68
            cy = 448
        tb = draw.textbbox((0, 0), label, font=fb)
        cw = tb[2] - tb[0] + 28
        draw.rounded_rectangle([(cx, cy), (cx + cw, cy + 36)], radius=18, fill=(*col, 42), outline=(*col, 195), width=1)
        draw.text((cx + 14, cy + 8), label, fill=(248, 248, 248, 255), font=fb)
        cx += cw + 12

    # Bottom accent bars
    draw.rectangle([(68, 512), (112, 517)], fill=(255, 106, 0, 255))
    draw.rectangle([(118, 512), (162, 517)], fill=(226, 6, 19, 255))
    draw.text((178, 504), "github.com/tony-wang1992/LeicaHassleKamIOS", fill=(144, 148, 152, 255), font=load_font(15))

    out = DOCS_ASSETS / "readme-hero.png"
    canvas.convert("RGB").save(out, format="PNG", optimize=True)
    print(f"[banner] Created {out.name} ({W}x{H})")


def generate_readme_icons_grid() -> None:
    W, H = 1200, 470
    canvas = Image.new("RGB", (W, H), (12, 13, 15))
    draw = ImageDraw.Draw(canvas)

    draw.text((48, 26), "13 款原生应用图标（融合版 13 款 · 单独徕卡版 6 款）", fill=(244, 207, 141), font=load_font(22, bold=True))
    draw.text((48, 58), "全部为 1024×1024 纯 RGB 无透明通道 PNG，首次启动与设置页均可一键切换", fill=(166, 170, 174), font=load_font(15))

    f_label = load_font(15, bold=True)
    cell_w, gap = 144, 18

    # Row 1: 7 icons (Fusion + 6 Leica)
    row1 = ICON_MAP[:7]
    sx1 = (W - (len(row1) * cell_w + (len(row1) - 1) * gap)) // 2
    for col, (_, fname, label) in enumerate(row1):
        x = sx1 + col * (cell_w + gap)
        y = 104
        is_leica = col >= 1
        border = (226, 6, 19) if is_leica else (255, 106, 0)
        draw.rounded_rectangle([(x, y), (x + cell_w, y + 148)], radius=18, fill=(22, 23, 27), outline=border, width=1)
        ic = Image.open(ICONS_OUT / fname).convert("RGBA").resize((106, 106), Image.Resampling.LANCZOS)
        canvas.paste(ic, (x + (cell_w - 106) // 2, y + 12), ic)
        tb = draw.textbbox((0, 0), label, font=f_label)
        draw.text((x + (cell_w - (tb[2] - tb[0])) // 2, y + 122), label, fill=(238, 238, 240), font=f_label)

    # Row 2: 6 icons (Hassle Default + 5 Noel)
    row2 = ICON_MAP[7:]
    sx2 = (W - (len(row2) * cell_w + (len(row2) - 1) * gap)) // 2
    for col, (_, fname, label) in enumerate(row2):
        x = sx2 + col * (cell_w + gap)
        y = 276
        draw.rounded_rectangle([(x, y), (x + cell_w, y + 148)], radius=18, fill=(22, 25, 23), outline=(72, 82, 76), width=1)
        ic = Image.open(ICONS_OUT / fname).convert("RGBA").resize((106, 106), Image.Resampling.LANCZOS)
        canvas.paste(ic, (x + (cell_w - 106) // 2, y + 12), ic)
        tb = draw.textbbox((0, 0), label, font=f_label)
        draw.text((x + (cell_w - (tb[2] - tb[0])) // 2, y + 122), label, fill=(238, 238, 240), font=f_label)

    out = DOCS_ASSETS / "readme-icons-grid.png"
    canvas.save(out, format="PNG", optimize=True)
    print(f"[banner] Created {out.name} ({W}x{H})")


def generate_readme_widgets_preview() -> None:
    W, H = 1200, 420
    canvas = Image.new("RGB", (W, H), (12, 13, 15))
    draw = ImageDraw.Draw(canvas)

    draw.text((48, 26), "6 款 iOS 桌面小部件（WidgetKit · 深色 / 浅色双主题）", fill=(244, 207, 141), font=load_font(22, bold=True))
    draw.text((48, 58), "支持 Deep Link 一键直达徕卡拍照 / 人像 / 一瞬M9 / 大头贴 / XPAN / X2D II", fill=(166, 170, 174), font=load_font(15))

    xpan_img = fit_cover(Image.open(SAMPLES_OUT / "xpan-65-24.jpg").convert("RGB"), 300, 110)

    # Card 1: Film Strip Dark
    c1 = (48, 112, 396, 356)
    draw.rounded_rectangle(c1, radius=24, fill=(18, 18, 21), outline=(226, 6, 19), width=1)
    for i in range(10):
        sx = 74 + i * 31
        draw.rounded_rectangle([(sx, 128), (sx + 15, 136)], radius=2, fill=(58, 58, 62))
        draw.rounded_rectangle([(sx, 332), (sx + 15, 340)], radius=2, fill=(58, 58, 62))
    canvas.paste(xpan_img, (72, 150))
    draw.text((74, 276), "4:3  23mm  f/1.8  1/125s  ISO 100", fill=(226, 6, 19), font=load_font(13, bold=True))
    draw.text((74, 300), "Xiaomi 17 Ultra by Leica · 徕卡经典", fill=(195, 195, 200), font=load_font(12))
    draw.text((130, 368), "胶片条小部件（深色 / 浅色）", fill=(160, 164, 170), font=load_font(14, bold=True))

    # Card 2: Mode Quick Bar Dark
    c2 = (426, 112, 774, 356)
    draw.rounded_rectangle(c2, radius=24, fill=(18, 19, 22), outline=(88, 92, 98), width=1)
    draw.ellipse([(450, 136), (464, 150)], fill=(226, 6, 19))
    draw.text((472, 133), "HASSLE × LEICA · 快捷栏", fill=(242, 242, 245), font=load_font(13, bold=True))
    tiles = [("XPAN", "65:24", (255, 106, 0)), ("X2D II", "4:3", (240, 240, 242)), ("徕卡", "经典", (226, 6, 19)), ("M9", "一瞬", (244, 207, 141))]
    tx = 448
    for title, sub, col in tiles:
        draw.rounded_rectangle([(tx, 176), (tx + 70, 304)], radius=14, fill=(32, 34, 38))
        draw.ellipse([(tx + 24, 198), (tx + 46, 220)], fill=col)
        draw.text((tx + 16, 242), title, fill=(245, 245, 246), font=load_font(14, bold=True))
        draw.text((tx + 18, 268), sub, fill=(150, 154, 160), font=load_font(12))
        tx += 78
    draw.text((506, 368), "模式快捷栏（深色 / 浅色）", fill=(160, 164, 170), font=load_font(14, bold=True))

    # Card 3: Mechanical Shutter Dial Light
    c3 = (804, 112, 1152, 356)
    draw.rounded_rectangle(c3, radius=24, fill=(244, 241, 235), outline=(210, 206, 198), width=1)
    # Dial circle
    cx, cy, r = 898, 234, 68
    draw.ellipse([(cx - r, cy - r), (cx + r, cy + r)], fill=(255, 255, 255), outline=(185, 182, 176), width=3)
    draw.rounded_rectangle([(cx - 3, cy - r + 8), (cx + 3, cy - r + 24)], radius=3, fill=(226, 6, 19))
    draw.text((cx - 26, cy - 18), "AUTH", fill=(226, 6, 19), font=load_font(18, bold=True))
    draw.text((cx - 28, cy + 8), "徕卡经典", fill=(40, 40, 44), font=load_font(13, bold=True))
    draw.text((988, 152), "快门拨盘 · 色彩直达", fill=(28, 28, 32), font=load_font(13, bold=True))
    p_items = [("徕卡经典", True), ("哈苏电影", False), ("徕卡 M9", False), ("Portra", False)]
    for i, (name, active) in enumerate(p_items):
        px = 988 + (i % 2) * 74
        py = 192 + (i // 2) * 44
        bg = (226, 6, 19) if active else (228, 224, 218)
        fg = (255, 255, 255) if active else (40, 40, 44)
        draw.rounded_rectangle([(px, py), (px + 68, py + 34)], radius=9, fill=bg)
        draw.text((px + 8, py + 8), name, fill=fg, font=load_font(12, bold=active))
    draw.text((882, 368), "快门拨盘小部件（深色 / 浅色）", fill=(160, 164, 170), font=load_font(14, bold=True))

    out = DOCS_ASSETS / "readme-widgets-preview.png"
    canvas.save(out, format="PNG", optimize=True)
    print(f"[banner] Created {out.name} ({W}x{H})")


if __name__ == "__main__":
    write_checksums()
    copy_icons_and_samples()
    generate_readme_hero()
    generate_readme_icons_grid()
    generate_readme_widgets_preview()
    print("[done] All docs assets ready.")
