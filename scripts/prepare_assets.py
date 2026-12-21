#!/usr/bin/env python3
"""
Generate offline assets for LeicaHassleKamIOS (Fusion Edition & Standalone Leica Edition):
1. Renders 6 high-craft Leica app icons + 1 Fusion dual-brand icon at 1024x1024 opaque RGB PNG.
2. Copies HassleKamIOS icons (AppIcon -> HassleDefault, NoelHat, NoelSnow, NoelPine, NoelNordicRed, NoelLaurel)
   without modifying the source repo.
3. Builds Resources/LeicaAssets.xcassets (6 icons + #E20613 AccentColor) and
   Resources/FusionAssets.xcassets (13 icons + #FF6A00 AccentColor) with 256x256 rounded previews.
4. Copies 5 HassleKam WAV sounds and synthesizes 3 Leica WAV sounds into Resources/Sounds/.
5. Writes entitlements plists for Fusion and Standalone Leica targets & widget extensions.
"""

from __future__ import annotations

import json
import math
import random
import shutil
import struct
import wave
from pathlib import Path
from typing import Tuple

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
HASSLE_ROOT = Path(r"C:\Users\WIN11\.gemini\antigravity\scratch\HassleKamIOS")
HASSLE_ASSETS = HASSLE_ROOT / "Resources" / "Assets.xcassets"
HASSLE_SOUNDS = HASSLE_ROOT / "Resources" / "Sounds"

LEICA_ASSETS = ROOT / "Resources" / "LeicaAssets.xcassets"
FUSION_ASSETS = ROOT / "Resources" / "FusionAssets.xcassets"
SOUNDS_DIR = ROOT / "Resources" / "Sounds"
FUSION_RES = ROOT / "Resources" / "Fusion"
LEICA_RES = ROOT / "Resources" / "Leica"


def write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def write_accent(assets_dir: Path, r: float, g: float, b: float) -> None:
    write_json(
        assets_dir / "AccentColor.colorset" / "Contents.json",
        {
            "colors": [
                {
                    "color": {
                        "color-space": "srgb",
                        "components": {
                            "alpha": "1.000",
                            "red": f"{r:.3f}",
                            "green": f"{g:.3f}",
                            "blue": f"{b:.3f}",
                        },
                    },
                    "idiom": "universal",
                }
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )


def make_rounded_preview_256(opaque_1024: Image.Image) -> Image.Image:
    sq = opaque_1024.resize((256, 256), Image.Resampling.LANCZOS).convert("RGBA")
    mask = Image.new("L", (256, 256), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([(0, 0), (255, 255)], radius=56, fill=255)
    out = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    out.paste(sq, (0, 0), mask=mask)
    return out


def save_iconset(assets_dir: Path, set_name: str, img_1024: Image.Image, preview_name: str | None = None) -> None:
    rgb = img_1024.convert("RGB")
    if rgb.size != (1024, 1024):
        rgb = rgb.resize((1024, 1024), Image.Resampling.LANCZOS)

    iconset_dir = assets_dir / f"{set_name}.appiconset"
    iconset_dir.mkdir(parents=True, exist_ok=True)
    png_name = f"{set_name}.png"
    rgb.save(iconset_dir / png_name, format="PNG", optimize=True)
    write_json(
        iconset_dir / "Contents.json",
        {
            "images": [
                {
                    "filename": png_name,
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )

    p_name = preview_name or set_name
    preview_256 = make_rounded_preview_256(rgb)
    preview_dir = assets_dir / f"IconPreview_{p_name}.imageset"
    preview_dir.mkdir(parents=True, exist_ok=True)
    preview_file = f"IconPreview_{p_name}.png"
    preview_256.save(preview_dir / preview_file, format="PNG", optimize=True)
    write_json(
        preview_dir / "Contents.json",
        {
            "images": [
                {"filename": preview_file, "idiom": "universal", "scale": "1x"},
                {"idiom": "universal", "scale": "2x"},
                {"idiom": "universal", "scale": "3x"},
            ],
            "info": {"author": "xcode", "version": 1},
        },
    )


def load_font(size: int, bold: bool = True) -> ImageFont.ImageFont:
    candidates = [
        r"C:\Windows\Fonts\georgia.ttf" if not bold else r"C:\Windows\Fonts\georgiab.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
        r"C:\Windows\Fonts\segoeui.ttf",
    ]
    for path in candidates:
        p = Path(path)
        if p.exists():
            try:
                return ImageFont.truetype(str(p), size=size)
            except Exception:
                pass
    return ImageFont.load_default()


def draw_radial_glow(base: Image.Image, center: Tuple[int, int], max_r: int, color: Tuple[int, int, int], max_alpha: int) -> None:
    overlay = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    cx, cy = center
    steps = 28
    for i in range(steps, 0, -1):
        frac = i / steps
        r = int(max_r * frac)
        alpha = int(max_alpha * (1.0 - frac) ** 2.2)
        if alpha > 0:
            d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(*color, alpha))
    base.alpha_composite(overlay)


def draw_brushed_bg(size: int, top_rgb: Tuple[int, int, int], bot_rgb: Tuple[int, int, int], grain: int = 5) -> Image.Image:
    img = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(img)
    rng = random.Random(1914)
    for y in range(size):
        t = y / max(1, size - 1)
        r = int(top_rgb[0] * (1 - t) + bot_rgb[0] * t)
        g = int(top_rgb[1] * (1 - t) + bot_rgb[1] * t)
        b = int(top_rgb[2] * (1 - t) + bot_rgb[2] * t)
        delta = rng.randint(-grain, grain)
        r = max(0, min(255, r + delta))
        g = max(0, min(255, g + delta))
        b = max(0, min(255, b + delta))
        d.line([(0, y), (size, y)], fill=(r, g, b, 255))
    return img


def render_leica_icon(
    top_rgb: Tuple[int, int, int],
    bot_rgb: Tuple[int, int, int],
    ring_outer: Tuple[int, int, int],
    ring_inner: Tuple[int, int, int],
    accent_dot: Tuple[int, int, int],
    blade_color: Tuple[int, int, int],
    badge_text: str | None = None,
    badge_color: Tuple[int, int, int] = (240, 240, 240),
    top_strip_rgb: Tuple[int, int, int] | None = None,
    dot_pos: Tuple[int, int] = (772, 232),
    dot_r: int = 64,
    aperture_amber: bool = False,
) -> Image.Image:
    S = 1024
    img = draw_brushed_bg(S, top_rgb, bot_rgb, grain=4)
    d = ImageDraw.Draw(img)

    # Optional chrome/brass top plate accent band
    if top_strip_rgb is not None:
        d.rectangle((0, 0, S, 185), fill=(*top_strip_rgb, 255))
        d.line([(0, 185), (S, 185)], fill=(255, 255, 255, 45), width=3)
        d.line([(0, 188), (S, 188)], fill=(0, 0, 0, 75), width=4)

    # Subtle leatherette center band texture
    cx, cy = S // 2, 540 if top_strip_rgb is not None else S // 2 + 12

    # Soft studio light glow behind lens
    glow_col = (245, 168, 60) if aperture_amber else accent_dot
    draw_radial_glow(img, (cx, cy), 410, glow_col, 42)
    d = ImageDraw.Draw(img)

    # Rangefinder viewfinder window on top left
    d.rounded_rectangle((146, 200, 310, 296), radius=24, fill=(14, 14, 16, 255), outline=(*ring_outer, 180), width=6)
    d.rounded_rectangle((164, 218, 292, 278), radius=14, fill=(28, 38, 52, 255))
    d.line([(178, 230), (242, 230)], fill=(180, 210, 245, 95), width=5)

    # Subtle drop shadow under lens barrel
    draw_radial_glow(img, (cx, cy + 28), 355, (0, 0, 0), 150)
    d = ImageDraw.Draw(img)

    # Outer metallic bezel
    d.ellipse((cx - 320, cy - 320, cx + 320, cy + 320), fill=(*ring_outer, 255))
    d.ellipse((cx - 300, cy - 300, cx + 300, cy + 300), fill=(26, 26, 28, 255))

    # Knurled lens ring ticks
    for deg in range(0, 360, 6):
        rad = math.radians(deg)
        r1, r2 = 282, 298
        x1, y1 = cx + math.cos(rad) * r1, cy + math.sin(rad) * r1
        x2, y2 = cx + math.cos(rad) * r2, cy + math.sin(rad) * r2
        col = (195, 195, 200, 120) if deg % 30 == 0 else (110, 110, 115, 70)
        d.line([(x1, y1), (x2, y2)], fill=col, width=4 if deg % 30 == 0 else 2)

    # Secondary inner metallic chamfer
    d.ellipse((cx - 266, cy - 266, cx + 266, cy + 266), fill=(*ring_inner, 255))
    d.ellipse((cx - 242, cy - 242, cx + 242, cy + 242), fill=(12, 12, 15, 255))

    # Inner deep glass element with coating tint
    d.ellipse((cx - 208, cy - 208, cx + 208, cy + 208), fill=(18, 22, 32, 255))

    # Aperture blades polygon
    blade_count = 9 if aperture_amber else 8
    blade_pts = []
    for i in range(blade_count):
        ang = math.radians(i * (360.0 / blade_count) + 12)
        rad = 152
        blade_pts.append((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
        ang2 = math.radians(i * (360.0 / blade_count) + 34)
        blade_pts.append((cx + math.cos(ang2) * 195, cy + math.sin(ang2) * 195))
    # Draw individual overlapping aperture fins
    for i in range(blade_count):
        a0 = math.radians(i * (360.0 / blade_count))
        a1 = math.radians((i + 1) * (360.0 / blade_count) + 10)
        r_in = 84 if aperture_amber else 94
        r_out = 204
        poly = [
            (cx + math.cos(a0) * r_in, cy + math.sin(a0) * r_in),
            (cx + math.cos(a0 - 0.16) * r_out, cy + math.sin(a0 - 0.16) * r_out),
            (cx + math.cos(a1) * r_out, cy + math.sin(a1) * r_out),
            (cx + math.cos(a1) * r_in, cy + math.sin(a1) * r_in),
        ]
        shade = 1.0 - (i % 2) * 0.16
        bc = tuple(max(0, min(255, int(c * shade))) for c in blade_color)
        d.polygon(poly, fill=(*bc, 255), outline=(8, 8, 10, 210))

    # Deep center optical pupil
    pupil_r = 86 if aperture_amber else 96
    d.ellipse((cx - pupil_r, cy - pupil_r, cx + pupil_r, cy + pupil_r), fill=(6, 7, 10, 255))

    # Coating reflections (emerald / magenta / amber optical flare)
    if aperture_amber:
        draw_radial_glow(img, (cx - 48, cy - 52), 92, (255, 196, 86), 95)
        draw_radial_glow(img, (cx + 58, cy + 56), 66, (226, 6, 19), 65)
    else:
        draw_radial_glow(img, (cx - 52, cy - 52), 90, (90, 200, 170), 82)
        draw_radial_glow(img, (cx + 54, cy + 58), 72, (160, 88, 220), 68)
    d = ImageDraw.Draw(img)

    # Crisp glass specular arcs
    d.ellipse((cx - 140, cy - 148, cx - 80, cy - 92), fill=(255, 255, 255, 130))
    d.ellipse((cx - 64, cy - 166, cx - 34, cy - 138), fill=(255, 255, 255, 85))
    d.ellipse((cx + 52, cy + 68, cx + 82, cy + 96), fill=(255, 232, 205, 85))

    # Iconic Leica Red Dot
    dx, dy = dot_pos
    draw_radial_glow(img, (dx, dy), dot_r + 36, accent_dot, 95)
    d = ImageDraw.Draw(img)
    d.ellipse((dx - dot_r - 5, dy - dot_r - 5, dx + dot_r + 5, dy + dot_r + 5), fill=(255, 255, 255, 210))
    d.ellipse((dx - dot_r, dy - dot_r, dx + dot_r, dy + dot_r), fill=(*accent_dot, 255))
    # Tiny red-dot specular highlight
    d.ellipse((dx - int(dot_r * 0.45), dy - int(dot_r * 0.55), dx - int(dot_r * 0.05), dy - int(dot_r * 0.18)), fill=(255, 255, 255, 130))

    # Subtle Leica / M9 emblem on top-right or inside dot
    if badge_text:
        font = load_font(38 if len(badge_text) <= 3 else 30, bold=True)
        bbox = d.textbbox((0, 0), badge_text, font=font)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        d.text((dx - tw / 2, dy - th / 2 - 4), badge_text, fill=(*badge_color, 255), font=font)
    else:
        font = load_font(42, bold=True)
        txt = "L"
        bbox = d.textbbox((0, 0), txt, font=font)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        d.text((dx - tw / 2, dy - th / 2 - 6), txt, fill=(255, 255, 255, 245), font=font)

    return img.convert("RGB")


def render_fusion_icon() -> Image.Image:
    """Custom dual-brand Hasselblad (#FF6A00) × Leica (#E20613) obsidian optical ring icon."""
    S = 1024
    img = draw_brushed_bg(S, (28, 32, 30), (12, 12, 14), grain=4)
    cx, cy = S // 2, S // 2

    # Split dual-brand ambient glow
    draw_radial_glow(img, (cx - 140, cy), 420, (255, 106, 0), 72)
    draw_radial_glow(img, (cx + 140, cy), 420, (226, 6, 19), 76)
    d = ImageDraw.Draw(img)

    # Outer split dual-color ring
    bbox_out = (cx - 340, cy - 340, cx + 340, cy + 340)
    d.arc(bbox_out, start=92, end=268, fill=(255, 106, 0, 255), width=26)   # Hasselblad Orange left
    d.arc(bbox_out, start=272, end=88, fill=(226, 6, 19, 255), width=26)    # Leica Red right

    # Inner dark machined barrel
    d.ellipse((cx - 302, cy - 302, cx + 302, cy + 302), fill=(20, 21, 24, 255))
    d.ellipse((cx - 278, cy - 278, cx + 278, cy + 278), outline=(140, 142, 148, 175), width=6)

    # Precision dial ticks
    for deg in range(0, 360, 10):
        rad = math.radians(deg)
        r1 = 248 if deg % 30 == 0 else 258
        r2 = 274
        x1, y1 = cx + math.cos(rad) * r1, cy + math.sin(rad) * r1
        x2, y2 = cx + math.cos(rad) * r2, cy + math.sin(rad) * r2
        col = (245, 206, 140, 210) if deg % 30 == 0 else (150, 152, 158, 105)
        d.line([(x1, y1), (x2, y2)], fill=col, width=5 if deg % 30 == 0 else 2)

    # Glass core
    d.ellipse((cx - 224, cy - 224, cx + 224, cy + 224), fill=(10, 12, 16, 255))
    draw_radial_glow(img, (cx - 60, cy - 60), 140, (255, 160, 64), 60)
    draw_radial_glow(img, (cx + 68, cy + 68), 130, (226, 6, 19), 58)
    d = ImageDraw.Draw(img)

    # Center typography: H × L
    f_big = load_font(128, bold=True)
    f_mid = load_font(74, bold=False)

    hb = d.textbbox((0, 0), "H", font=f_big)
    lb = d.textbbox((0, 0), "L", font=f_big)
    xb = d.textbbox((0, 0), "×", font=f_mid)

    d.text((cx - 122 - (hb[2] - hb[0]) / 2, cy - (hb[3] - hb[1]) / 2 - 18), "H", fill=(255, 128, 32, 255), font=f_big)
    d.text((cx - (xb[2] - xb[0]) / 2, cy - (xb[3] - xb[1]) / 2 - 12), "×", fill=(245, 206, 140, 240), font=f_mid)
    d.text((cx + 122 - (lb[2] - lb[0]) / 2, cy - (lb[3] - lb[1]) / 2 - 18), "L", fill=(240, 28, 42, 255), font=f_big)

    # Corner Leica red dot & Hasselblad orange dot
    d.ellipse((cx + 258 - 44, cy - 294 - 44, cx + 258 + 44, cy - 294 + 44), fill=(255, 255, 255, 220))
    d.ellipse((cx + 258 - 38, cy - 294 - 38, cx + 258 + 38, cy - 294 + 38), fill=(226, 6, 19, 255))
    d.rounded_rectangle((cx - 298, cy - 306, cx - 218, cy - 282), radius=12, fill=(255, 106, 0, 255))

    return img.convert("RGB")


def copy_hassle_icon(source_set: str, dest_assets: Path, dest_set: str) -> None:
    src_png = HASSLE_ASSETS / f"{source_set}.appiconset" / f"{source_set}.png"
    if not src_png.exists():
        raise FileNotFoundError(f"Missing HassleKamIOS icon: {src_png}")
    img = Image.open(src_png).convert("RGB")
    save_iconset(dest_assets, dest_set, img, preview_name=dest_set)
    print(f"[icon] Copied {source_set} -> {dest_assets.name}/{dest_set}")


def generate_all_icons() -> None:
    # Build the 6 Leica master icons
    leica_specs = {
        "LeicaClassic": render_leica_icon(
            top_rgb=(36, 36, 38),
            bot_rgb=(14, 14, 16),
            ring_outer=(192, 194, 198),
            ring_inner=(92, 94, 98),
            accent_dot=(226, 6, 19),
            blade_color=(42, 44, 48),
        ),
        "LeicaRed": render_leica_icon(
            top_rgb=(156, 14, 24),
            bot_rgb=(74, 6, 12),
            ring_outer=(228, 226, 224),
            ring_inner=(42, 40, 42),
            accent_dot=(226, 6, 19),
            blade_color=(36, 32, 34),
            badge_text="L",
        ),
        "LeicaSilver": render_leica_icon(
            top_rgb=(220, 222, 225),
            bot_rgb=(162, 164, 170),
            ring_outer=(244, 244, 246),
            ring_inner=(70, 72, 76),
            accent_dot=(226, 6, 19),
            blade_color=(48, 50, 56),
            top_strip_rgb=(234, 236, 238),
        ),
        "LeicaSafari": render_leica_icon(
            top_rgb=(88, 96, 68),
            bot_rgb=(46, 52, 36),
            ring_outer=(198, 172, 114),
            ring_inner=(74, 70, 56),
            accent_dot=(212, 36, 28),
            blade_color=(44, 48, 38),
            top_strip_rgb=(112, 120, 84),
        ),
        "LeicaM9": render_leica_icon(
            top_rgb=(98, 102, 108),
            bot_rgb=(48, 50, 54),
            ring_outer=(208, 210, 214),
            ring_inner=(68, 70, 74),
            accent_dot=(226, 6, 19),
            blade_color=(52, 54, 60),
            badge_text="M9",
            dot_r=70,
        ),
        "LeicaNoctilux": render_leica_icon(
            top_rgb=(20, 18, 18),
            bot_rgb=(8, 8, 10),
            ring_outer=(216, 172, 88),
            ring_inner=(110, 86, 44),
            accent_dot=(226, 6, 19),
            blade_color=(72, 58, 34),
            aperture_amber=True,
        ),
    }

    # --- 1. Standalone Leica Asset Catalog ---
    if LEICA_ASSETS.exists():
        shutil.rmtree(LEICA_ASSETS)
    write_json(LEICA_ASSETS / "Contents.json", {"info": {"author": "xcode", "version": 1}})
    write_accent(LEICA_ASSETS, 0.886, 0.024, 0.075)  # #E20613 Leica Red

    save_iconset(LEICA_ASSETS, "AppIcon", leica_specs["LeicaClassic"], preview_name="AppIcon")
    for name in ("LeicaRed", "LeicaSilver", "LeicaSafari", "LeicaM9", "LeicaNoctilux"):
        save_iconset(LEICA_ASSETS, name, leica_specs[name], preview_name=name)
    print("[assets] Prepared LeicaAssets.xcassets (6 icons + Leica Red accent)")

    # --- 2. Fusion Asset Catalog (13 icons) ---
    if FUSION_ASSETS.exists():
        shutil.rmtree(FUSION_ASSETS)
    write_json(FUSION_ASSETS / "Contents.json", {"info": {"author": "xcode", "version": 1}})
    write_accent(FUSION_ASSETS, 1.000, 0.416, 0.000)  # #FF6A00 Hasselblad Orange

    fusion_primary = render_fusion_icon()
    save_iconset(FUSION_ASSETS, "AppIcon", fusion_primary, preview_name="AppIcon")

    for name, img in leica_specs.items():
        save_iconset(FUSION_ASSETS, name, img, preview_name=name)

    copy_hassle_icon("AppIcon", FUSION_ASSETS, "HassleDefault")
    for name in ("NoelHat", "NoelSnow", "NoelPine", "NoelNordicRed", "NoelLaurel"):
        copy_hassle_icon(name, FUSION_ASSETS, name)
    print("[assets] Prepared FusionAssets.xcassets (13 icons + Hasselblad Orange accent)")


def write_wav(path: Path, samples: list[float], sample_rate: int = 44100) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.88 / max(peak, 1e-6)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        frames = bytearray()
        for s in samples:
            val = int(max(-1.0, min(1.0, s * scale)) * 32767)
            frames += struct.pack("<h", val)
        wf.writeframes(bytes(frames))


def prepare_sounds() -> None:
    SOUNDS_DIR.mkdir(parents=True, exist_ok=True)
    for wav_name in ("shutter_x2d.wav", "shutter_xpan.wav", "focus_lock.wav", "timer_tick.wav", "boot_x2d.wav"):
        src = HASSLE_SOUNDS / wav_name
        if not src.exists():
            raise FileNotFoundError(f"Missing HassleKamIOS sound: {src}")
        shutil.copy2(src, SOUNDS_DIR / wav_name)

    sr = 44100
    rng = random.Random(1925)

    # 1. shutter_leica_m.wav: damped cloth focal-plane rangefinder whisper (~110ms)
    n = int(sr * 0.112)
    s = [0.0] * n
    for i in range(n):
        t = i / sr
        val = 0.0
        if t < 0.022:
            env = math.exp(-t * 240.0)
            val += (rng.uniform(-1.0, 1.0) * 0.48 + math.sin(2 * math.pi * 620 * t) * 0.42 + math.sin(2 * math.pi * 240 * t) * 0.50) * env
        if 0.036 <= t < 0.072:
            t2 = t - 0.036
            env2 = math.exp(-t2 * 185.0)
            val += (rng.uniform(-1.0, 1.0) * 0.42 + math.sin(2 * math.pi * 510 * t2) * 0.36) * env2 * 0.65
        val += math.sin(2 * math.pi * 1380 * t) * math.exp(-t * 140.0) * 0.06
        s[i] = val
    write_wav(SOUNDS_DIR / "shutter_leica_m.wav", s, sr)

    # 2. shutter_leica_classic.wav: crisp metallic SL / M6 shutter click (~130ms)
    n = int(sr * 0.132)
    s = [0.0] * n
    for i in range(n):
        t = i / sr
        val = 0.0
        if t < 0.026:
            env = math.exp(-t * 205.0)
            val += (rng.uniform(-1.0, 1.0) * 0.72 + math.sin(2 * math.pi * 1880 * t) * 0.32 + math.sin(2 * math.pi * 460 * t) * 0.44) * env
        val += math.sin(2 * math.pi * 2760 * t) * math.exp(-t * 115.0) * 0.09
        if 0.046 <= t < 0.095:
            t2 = t - 0.046
            env2 = math.exp(-t2 * 165.0)
            val += (rng.uniform(-1.0, 1.0) * 0.58 + math.sin(2 * math.pi * 1420 * t2) * 0.28 + math.sin(2 * math.pi * 340 * t2) * 0.48) * env2 * 0.82
        s[i] = val
    write_wav(SOUNDS_DIR / "shutter_leica_classic.wav", s, sr)

    # 3. boot_leica.wav: precision Leica glass harmonic chime (~460ms)
    n = int(sr * 0.460)
    s = [0.0] * n
    for i in range(n):
        t = i / sr
        env = (1.0 - math.exp(-t * 36.0)) * math.exp(-t * 5.8)
        f1 = math.sin(2 * math.pi * 196.00 * t) * 0.38  # G3
        f2 = math.sin(2 * math.pi * 293.66 * t) * 0.30  # D4
        f3 = math.sin(2 * math.pi * 587.33 * t) * 0.19  # D5
        f4 = math.sin(2 * math.pi * 1174.66 * t) * 0.08 * math.exp(-t * 10.0)
        s[i] = (f1 + f2 + f3 + f4) * env
    write_wav(SOUNDS_DIR / "boot_leica.wav", s, sr)
    print("[sound] Copied 5 HassleKam WAVs + synthesized 3 Leica WAVs in Resources/Sounds/")


def write_entitlements() -> None:
    def plist(group_id: str) -> str:
        return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.security.application-groups</key>
\t<array>
\t\t<string>{group_id}</string>
\t</array>
</dict>
</plist>
"""

    FUSION_RES.mkdir(parents=True, exist_ok=True)
    LEICA_RES.mkdir(parents=True, exist_ok=True)

    (FUSION_RES / "HassleLeicaKamIOS.entitlements").write_text(plist("group.com.tony.hassleleica.shared"), encoding="utf-8")
    (FUSION_RES / "HassleLeicaWidgets.entitlements").write_text(plist("group.com.tony.hassleleica.shared"), encoding="utf-8")
    (LEICA_RES / "LeicaKamIOS.entitlements").write_text(plist("group.com.tony.leicakam.shared"), encoding="utf-8")
    (LEICA_RES / "LeicaKamWidgets.entitlements").write_text(plist("group.com.tony.leicakam.shared"), encoding="utf-8")
    print("[entitlements] Wrote 4 entitlements files")


if __name__ == "__main__":
    generate_all_icons()
    prepare_sounds()
    write_entitlements()
    print("[done] All assets generated successfully.")
