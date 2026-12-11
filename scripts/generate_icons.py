#!/usr/bin/env python3
"""Genera el ícono de Pulso Music (PNG en todas las densidades + SVG).

Diseño: fondo negro profundo #0B0B10 con un brillo violeta suave y una onda
de pulso (latido/ecualizador) con degradado coral → fucsia → violeta.
Uso: python3 scripts/generate_icons.py   (requiere Pillow)
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageChops

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
BRAND = ROOT / "assets/branding"

BG = (11, 11, 16)
CORAL = (255, 45, 85)
FUCHSIA = (225, 29, 143)
VIOLET = (124, 58, 237)

# Onda de pulso en un lienzo de 108 unidades (zona segura 21..87).
PULSE = [(22, 56), (37, 56), (43.5, 43), (51, 72), (58.5, 30), (65.5, 66), (71, 50), (75, 56), (86, 56)]


def gradient(size):
    w, h = size
    g = Image.new("RGB", (w, h))
    px = g.load()
    for x in range(w):
        for y in range(h):
            t = (x / max(w - 1, 1)) * 0.8 + (y / max(h - 1, 1)) * 0.2
            if t < 0.5:
                a, b, k = CORAL, FUCHSIA, t / 0.5
            else:
                a, b, k = FUCHSIA, VIOLET, (t - 0.5) / 0.5
            px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3))
    return g


def pulse_layer(S, scale_box=(0, 0, 108), stroke=7.0, glow=True):
    """Capa RGBA con la onda con degradado (y brillo) en un lienzo S×S."""
    ox, oy, span = scale_box
    f = S / span
    pts = [((x - ox) * f, (y - oy) * f) for x, y in PULSE]
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    w = max(int(stroke * f), 2)
    d.line(pts, fill=255, width=w, joint="curve")
    r = w / 2
    for x, y in (pts[0], pts[-1]):
        d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    for x, y in pts[1:-1]:
        d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    grad = gradient((S, S)).convert("RGBA")
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    layer.paste(grad, (0, 0), mask)
    if glow:
        g = mask.filter(ImageFilter.GaussianBlur(S / 26))
        glow_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        glow_layer.paste(grad, (0, 0), g.point(lambda v: int(v * 0.85)))
        out = Image.alpha_composite(glow_layer, layer)
        return out
    return layer


def background(S, rounded=True, circle=False):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    base = Image.new("RGBA", (S, S), BG + (255,))
    # brillo violeta/coral suave
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((S * 0.05, S * 0.15, S * 0.95, S * 1.05), fill=VIOLET + (70,))
    gd.ellipse((S * -0.1, S * -0.2, S * 0.6, S * 0.45), fill=CORAL + (40,))
    glow = glow.filter(ImageFilter.GaussianBlur(S / 6))
    base = Image.alpha_composite(base, glow)
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    if circle:
        md.ellipse((0, 0, S - 1, S - 1), fill=255)
    elif rounded:
        md.rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * 0.23), fill=255)
    else:
        md.rectangle((0, 0, S, S), fill=255)
    img.paste(base, (0, 0), mask)
    return img


def legacy_icon(px, circle=False):
    S = 1024
    bg = background(S, circle=circle)
    # en el ícono clásico la onda ocupa casi todo el ancho
    layer = pulse_layer(S, scale_box=(14, 14, 80), stroke=6.2)
    out = Image.alpha_composite(bg, layer)
    return out.resize((px, px), Image.LANCZOS)


def main():
    BRAND.mkdir(parents=True, exist_ok=True)
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    fg = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for d, px in legacy.items():
        folder = RES / f"mipmap-{d}"
        folder.mkdir(parents=True, exist_ok=True)
        legacy_icon(px).save(folder / "ic_launcher.png")
        legacy_icon(px, circle=True).save(folder / "ic_launcher_round.png")
        # Primer plano del ícono adaptativo (fondo transparente).
        S = 1024
        layer = pulse_layer(S, scale_box=(0, 0, 108), stroke=6.0)
        layer.resize((fg[d], fg[d]), Image.LANCZOS).save(folder / "ic_launcher_foreground.png")
    big = legacy_icon(1024)
    big.save(BRAND / "pulso-music-icon-1024.png")
    legacy_icon(512).save(BRAND / "pulso-music-icon-512.png")
    print("Íconos generados.")


if __name__ == "__main__":
    main()
