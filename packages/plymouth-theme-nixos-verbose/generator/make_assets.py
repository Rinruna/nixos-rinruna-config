#!/usr/bin/env python3
"""Build the PNG assets for the nixos-verbose Plymouth theme.

Uses the official two-tone blue NixOS snowflake icon from nixos-icons:

    SNOWFLAKE=/nix/store/...-nixos-icons/share/icons/hicolor/1024x1024/apps/nix-snowflake.png \
        python3 generator/make_assets.py

Assets are committed to the repository so the Nix build does not need Python.
"""
import os
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SNOWFLAKE = Path(os.environ.get(
    "SNOWFLAKE",
    "/nix/store/rjmd8lyf9drn0zh7i90xwcywsizvi5yl-nixos-icons-0-unstable-2025-06-28"
    "/share/icons/hicolor/1024x1024/apps/nix-snowflake.png",
))

# Official NixOS palette: Nix blue #5277C3 and NixOS cyan #7EBAE4.
NIXOS_BLUE = (0x52 / 255, 0x77 / 255, 0xC3 / 255)
NIXOS_CYAN = (0x7E / 255, 0xBA / 255, 0xE4 / 255)


def snowflake_rgba(canvas: int, margin: float) -> Image.Image:
    src = Image.open(SNOWFLAKE).convert("RGBA")
    src = src.crop(src.getchannel("A").getbbox())
    w, h = src.size
    inner = round(canvas * (1 - 2 * margin))
    scale = inner / max(w, h)
    src = src.resize((round(w * scale), round(h * scale)), Image.Resampling.LANCZOS)
    layer = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    layer.alpha_composite(src, ((canvas - src.width) // 2, (canvas - src.height) // 2))
    return layer


def with_opacity(rgba: Image.Image, gain: float) -> Image.Image:
    layer = rgba.copy()
    layer.putalpha(rgba.getchannel("A").point(lambda p: min(255, round(p * gain))))
    return layer


def alpha_layer(alpha: Image.Image, gain: float, rgb) -> Image.Image:
    layer = Image.new("RGBA", alpha.size, (round(rgb[0] * 255), round(rgb[1] * 255), round(rgb[2] * 255), 0))
    layer.putalpha(alpha.point(lambda p: min(255, round(p * gain))))
    return layer


def make_watermark():
    size = 1536
    rgba = snowflake_rgba(size, margin=0.11)
    alpha = rgba.getchannel("A")
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    glow_wide = alpha.filter(ImageFilter.GaussianBlur(size * 0.045))
    glow_tight = alpha.filter(ImageFilter.GaussianBlur(size * 0.012))
    out = Image.alpha_composite(out, alpha_layer(glow_wide, 0.22, NIXOS_CYAN))
    out = Image.alpha_composite(out, alpha_layer(glow_tight, 0.24, NIXOS_CYAN))
    out = Image.alpha_composite(out, with_opacity(rgba, 0.46))
    out.save(ROOT / "watermark.png", optimize=True)


def make_logo():
    size = 1024
    rgba = snowflake_rgba(size, margin=0.07)
    alpha = rgba.getchannel("A")
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    glow_wide = alpha.filter(ImageFilter.GaussianBlur(size * 0.040))
    glow_tight = alpha.filter(ImageFilter.GaussianBlur(size * 0.010))
    out = Image.alpha_composite(out, alpha_layer(glow_wide, 0.22, NIXOS_CYAN))
    out = Image.alpha_composite(out, alpha_layer(glow_tight, 0.28, NIXOS_CYAN))
    out = Image.alpha_composite(out, with_opacity(rgba, 0.98))
    out.save(ROOT / "logo.png", optimize=True)


def pill(width: int, height: int, rgb, alpha: float) -> Image.Image:
    im = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    draw.rounded_rectangle([0, 0, width - 1, height - 1], radius=height / 2, fill=(*rgb, round(255 * alpha)))
    return im


def make_bar():
    # Stored at 2x so high-DPI (4K) scaling stays crisp.
    pill(1040, 10, (255, 255, 255), 0.16).save(ROOT / "bar-track.png", optimize=True)
    pill(1040, 10, (244, 247, 251), 0.94).save(ROOT / "bar-fill.png", optimize=True)


def make_cursor():
    w, h, r, ss = 16, 48, 4, 4
    im = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    draw.rounded_rectangle([0, 0, w * ss - 1, h * ss - 1], radius=r * ss, fill=(242, 246, 252, 255))
    im.resize((w, h), Image.Resampling.LANCZOS).save(ROOT / "cursor.png", optimize=True)


def make_password():
    # FileVault-style passphrase field, stored 2x for 440x52 at 1080p.
    w, h, ss = 880, 104, 2
    im = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    radius = h * ss // 2
    draw.rounded_rectangle(
        [0, 0, w * ss - 1, h * ss - 1],
        radius=radius,
        fill=(17, 22, 33, 204),
        outline=(126, 186, 228, 150),
        width=3 * ss,
    )
    draw.rounded_rectangle(
        [4 * ss, 4 * ss, w * ss - 1 - 4 * ss, h * ss - 1 - 4 * ss],
        radius=radius - 4 * ss,
        outline=(255, 255, 255, 22),
        width=1 * ss,
    )
    im.resize((w, h), Image.Resampling.LANCZOS).save(ROOT / "entry.png", optimize=True)

    # Passphrase bullet, stored 2x for 10x10 at 1080p.
    w, h, ss = 20, 20, 4
    im = Image.new("RGBA", (w * ss, h * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    draw.ellipse([1 * ss, 1 * ss, (w - 1) * ss - 1, (h - 1) * ss - 1], fill=(244, 248, 255, 255))
    im.resize((w, h), Image.Resampling.LANCZOS).save(ROOT / "bullet.png", optimize=True)


def make_message_bg():
    # Opaque black strip scaled behind display-message text so it clears the
    # full-screen log line underneath (the screen background is pure black).
    Image.new("RGBA", (8, 8), (0, 0, 0, 255)).save(ROOT / "message-bg.png", optimize=True)


if __name__ == "__main__":
    make_watermark()
    make_logo()
    make_bar()
    make_cursor()
    make_password()
    make_message_bg()
    print("assets written to", ROOT)
