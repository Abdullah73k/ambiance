#!/usr/bin/env python3
"""Generate Ambiance's cloudy minimal macOS AppIcon.icns and menu-bar @2x icons."""

from __future__ import annotations

import math
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets"


def draw_cloud_shape(draw: ImageDraw.ImageDraw, cx: float, cy: float, scale: float, fill: tuple[int, int, int, int]) -> None:
    """Draw a soft balanced minimalist cloud silhouette centered near (cx, cy)."""
    # Base pill + three overlapping circular lobes
    w = 240.0 * scale
    h = 74.0 * scale
    y_base = cy + 36.0 * scale
    draw.rounded_rectangle(
        [cx - w * 0.5, y_base - h, cx + w * 0.5, y_base],
        radius=h * 0.5,
        fill=fill,
    )
    lobes = [
        (cx - 64.0 * scale, y_base - 52.0 * scale, 56.0 * scale),
        (cx + 2.0 * scale, y_base - 76.0 * scale, 72.0 * scale),
        (cx + 72.0 * scale, y_base - 48.0 * scale, 50.0 * scale),
    ]
    for lx, ly, lr in lobes:
        draw.ellipse([lx - lr, ly - lr, lx + lr, ly + lr], fill=fill)


def render_app_icon(size: int = 1024) -> Image.Image:
    """Render a calm translucent twilight-mist macOS squircle icon with soft clouds."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # 1. Soft atmospheric gradient background
    bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = bg.load()
    for y in range(size):
        ny = y / float(size - 1)
        for x in range(size):
            nx = x / float(size - 1)
            # Subtle diagonal twilight slate-to-warm-mist gradient
            t = 0.65 * ny + 0.35 * nx
            dx = nx - 0.5
            dy = ny - 0.38
            glow = max(0.0, 1.0 - math.sqrt(dx * dx + dy * dy) * 1.45)
            r = int(min(255, 19 + t * 28 + glow * 44))
            g = int(min(255, 25 + t * 34 + glow * 48))
            b = int(min(255, 38 + t * 44 + glow * 54))
            px[x, y] = (r, g, b, 255)

    # Rounded macOS icon mask
    mask = Image.new("L", (size, size), 0)
    mdraw = ImageDraw.Draw(mask)
    pad = int(size * 0.08)
    rad = int(size * 0.21)
    mdraw.rounded_rectangle([pad, pad, size - pad, size - pad], radius=rad, fill=255)
    img.paste(bg, (0, 0), mask)

    # 2. Soft backlit atmospheric mist halo
    halo = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    hdraw = ImageDraw.Draw(halo)
    draw_cloud_shape(hdraw, size * 0.50, size * 0.54, size / 440.0, (206, 184, 152, 86))
    halo = halo.filter(ImageFilter.GaussianBlur(radius=size * 0.055))
    img = Image.alpha_composite(img, halo)

    # 3. Back translucent cloud layer
    back_cloud = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(back_cloud)
    draw_cloud_shape(bdraw, size * 0.45, size * 0.50, size / 500.0, (226, 234, 246, 128))
    back_cloud = back_cloud.filter(ImageFilter.GaussianBlur(radius=size * 0.008))
    img = Image.alpha_composite(img, back_cloud)

    # 4. Crisp foreground cloud silhouette
    fg_cloud = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    fdraw = ImageDraw.Draw(fg_cloud)
    draw_cloud_shape(fdraw, size * 0.52, size * 0.55, size / 485.0, (244, 248, 254, 236))
    img = Image.alpha_composite(img, fg_cloud)

    # 5. Subtle 3-bar sound mist whisper below cloud
    wave = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    wdraw = ImageDraw.Draw(wave)
    bar_specs = [(-44, 22), (-22, 34), (0, 46), (22, 34), (44, 22)]
    for ox, bh in bar_specs:
        bx = size * 0.5 + ox * (size / 512.0)
        by = size * 0.72
        bw = 6.5 * (size / 512.0)
        hh = bh * 0.5 * (size / 512.0)
        wdraw.rounded_rectangle(
            [bx - bw, by - hh, bx + bw, by + hh],
            radius=bw,
            fill=(206, 180, 142, 220),
        )
    img = Image.alpha_composite(img, wave)

    # 6. Whisper hairline inner rim
    rim = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    rdraw = ImageDraw.Draw(rim)
    rdraw.rounded_rectangle(
        [pad + 2, pad + 2, size - pad - 2, size - pad - 2],
        radius=rad - 2,
        outline=(255, 255, 255, 42),
        width=max(2, size // 256),
    )
    img = Image.alpha_composite(img, rim)

    # Re-apply icon mask so outer corners remain transparent
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def render_menubar_icon(active: bool) -> Image.Image:
    """Render a crisp 36x36 (18pt @2x) macOS template menu-bar cloud icon."""
    hi = 144
    canvas = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)
    if active:
        draw_cloud_shape(d, hi * 0.50, hi * 0.47, hi / 315.0, (0, 0, 0, 255))
        # Tiny sound ripple dots underneath when actively playing
        for ox, rad in [(-24, 5.5), (0, 7.0), (24, 5.5)]:
            cx = hi * 0.50 + ox
            cy = hi * 0.78
            d.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=(0, 0, 0, 255))
    else:
        # Hollow clean cloud silhouette (outer filled, inner punched)
        outer = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
        od = ImageDraw.Draw(outer)
        draw_cloud_shape(od, hi * 0.50, hi * 0.54, hi / 305.0, (0, 0, 0, 255))
        inner = Image.new("L", (hi, hi), 0)
        idraw = ImageDraw.Draw(inner)
        draw_cloud_shape(idraw, hi * 0.50, hi * 0.515, hi / 375.0, 255)
        opx = outer.load()
        ipx = inner.load()
        for y in range(hi):
            for x in range(hi):
                if ipx[x, y] > 128:
                    opx[x, y] = (0, 0, 0, 0)
        canvas = outer

    return canvas.resize((36, 36), Image.Resampling.LANCZOS)


def main() -> int:
    ASSETS.mkdir(parents=True, exist_ok=True)
    icon_1024 = render_app_icon(1024)
    icon_1024.resize((128, 128), Image.Resampling.LANCZOS).save(ASSETS / "logo_128.png")
    render_menubar_icon(active=False).save(ASSETS / "menubar@2x.png")
    render_menubar_icon(active=True).save(ASSETS / "menubar-active@2x.png")

    if shutil.which("iconutil"):
        with tempfile.TemporaryDirectory() as td:
            iconset = Path(td) / "AppIcon.iconset"
            iconset.mkdir()
            for sz in [16, 32, 128, 256, 512]:
                icon_1024.resize((sz, sz), Image.Resampling.LANCZOS).save(iconset / f"icon_{sz}x{sz}.png")
                icon_1024.resize((sz * 2, sz * 2), Image.Resampling.LANCZOS).save(iconset / f"icon_{sz}x{sz}@2x.png")
            subprocess.run(
                ["iconutil", "-c", "icns", str(iconset), "-o", str(ASSETS / "AppIcon.icns")],
                check=True,
            )
    else:
        icon_1024.save(ASSETS / "AppIcon-1024.png")

    print(f"Generated Ambiance icons in {ASSETS}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
