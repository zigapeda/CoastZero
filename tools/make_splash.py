#!/usr/bin/env python3
"""Baut client/images/menu.jpg und boot-splash.png aus demselben Hintergrund.

Der Hintergrund kommt in 4K hinein (vorher mit Real-ESRGAN, Modell realesrgan-x4plus, vergrößert). Auf das Startbild kommen Logo und die Zeile mit dem Godot-Symbol.

Aufruf: python tools/make_splash.py HINTERGRUND LOGO GODOT_SYMBOL SCHRIFT.ttf      (braucht Pillow)
Das Symbol stammt von https://godotengine.org/press/ (CC BY 4.0, siehe client/licenses/NOTICE.txt).
"""
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 3840, 2160
back, logo, symbol, font = sys.argv[1:5]
images = pathlib.Path(__file__).resolve().parent.parent / "client/images"
scene = Image.open(back).convert("RGB").resize((W, H), Image.LANCZOS)
scene.save(images / "menu.jpg", quality=90)
out = scene.convert("RGBA")


def shade(mask: Image.Image, spread: int, strength: float) -> None:
    """Weicher dunkler Schein, damit sich Logo und Schrift abheben."""
    soft = mask.filter(ImageFilter.GaussianBlur(spread)).point(lambda v: min(255, int(v * strength)))
    out.paste(Image.new("RGBA", (W, H), (8, 14, 20, 255)), (0, 0), soft)


mark = Image.open(logo).convert("RGBA")
mark = mark.crop(mark.getchannel("A").point(lambda v: 255 * (v > 20)).getbbox())
mark = mark.resize((round(mark.width * 880 / mark.height), 880), Image.LANCZOS)
layer = Image.new("RGBA", (W, H))
layer.paste(mark, ((W - mark.width) // 2, 52))
shade(layer.getchannel("A"), 52, .75)
out.alpha_composite(layer)

text, size = "made with AI and Godot Engine", ImageFont.truetype(font, 52)
icon = Image.open(symbol).convert("RGBA").resize((96, 96), Image.LANCZOS)
long = ImageDraw.Draw(out).textlength(text, size)
x, y = round((W - long - 120) / 2), H - 132
layer = Image.new("RGBA", (W, H))
layer.paste(icon, (x, y - 48))
ImageDraw.Draw(layer).text((x + 120, y), text, (255, 240, 212, 255), size, anchor="lm")
shade(layer.getchannel("A"), 28, 1.6)
out.alpha_composite(layer)
out.convert("RGB").save(images / "boot-splash.png", optimize=True)
