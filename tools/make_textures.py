#!/usr/bin/env python3
"""Baut client/images/blocks.png aus quadratischen Kacheln (gras.jpeg, sand.jpeg …).

Aufruf: python tools/make_textures.py ORDNER      (braucht Pillow)
Jede Kachel wird auf ihr Pixelraster heruntergerechnet und mit harten Kanten in den Bogen gesetzt.
Reihenfolge wie LAYERS in client/scripts/surfaces.gd. Die Vorlagen für "busch", "rinde" und "deck" liegen in tools/textures/ (erzeugt mit Codex).
"""
import pathlib
import sys

from PIL import Image, ImageEnhance

SIZE, COLUMNS = 320, 4
# Name: (Pixel in x, Pixel in y, Kontrast)
TILES = {
    "gras": (80, 80, 1), "sand": (80, 80, 1), "erde": (80, 80, 1), "fels": (64, 64, 1),
    "beton": (40, 40, 0.6), "asphalt": (80, 80, 0.5), "holz": (160, 80, 1), "stoff": (160, 160, 1),
    "dach": (160, 160, 1), "putz": (80, 80, 0.55), "metall": (160, 160, 1), "laub": (64, 64, 1.2),
    "sandsack": (128, 128, 1), "busch": (64, 64, 1.2), "rinde": (64, 64, 1.1),
    "deck": (160, 160, 1),
}


def main():
    folder = pathlib.Path(sys.argv[1])
    sheet = Image.new("RGB", (SIZE * COLUMNS, SIZE * -(-len(TILES) // COLUMNS)))
    for i, (name, (nx, ny, contrast)) in enumerate(TILES.items()):
        source = Image.open(next(folder.glob(name + ".*"))).convert("RGB")
        tile = source.resize((nx, ny), Image.BOX)
        if contrast != 1:  # Farbe kommt aus dem Spiel, hier zählt nur Hell und Dunkel
            tile = ImageEnhance.Contrast(tile.convert("L").convert("RGB")).enhance(contrast)
        tile = tile.quantize(24, dither=Image.Dither.NONE).convert("RGB")
        sheet.paste(tile.resize((SIZE, SIZE), Image.NEAREST), (i % COLUMNS * SIZE, i // COLUMNS * SIZE))
    out = pathlib.Path(__file__).resolve().parent.parent / "client/images/blocks.png"
    sheet.quantize(256, dither=Image.Dither.NONE).save(out, optimize=True)
    print(out, out.stat().st_size // 1024, "KB")


main()
