#!/usr/bin/env python3
"""Baut client/images/blocks.png aus quadratischen Kacheln (gras.jpeg, sand.jpeg …).

Aufruf: python tools/make_textures.py ORDNER      (braucht Pillow)
Jede Kachel wird auf ihr Pixelraster heruntergerechnet und mit harten Kanten in den Bogen gesetzt.
Reihenfolge wie LAYERS in client/scripts/surfaces.gd. Die Vorlagen für "busch", "rinde", "deck", "wellblech", "platten" und "jute" liegen in tools/textures/ (erzeugt mit Codex).
"""
import pathlib
import sys

from PIL import Image, ImageEnhance

SIZE, COLUMNS = 320, 4
ROWS = 6
# Weitere Schichten des groben Bogens, damit beide Bögen gleich viele haben: Kopie einer Kachel oder glatt
COPIES = {"palme": "holz", "putz_alt": "beton", "rost": None, "basalt": "fels"}
# Schichten des feinen Bogens aus tools/textures/fein/ (erzeugt mit Codex), für Maps mit `look fein`
FINE_SIZE = 640
FINE = ["gras", "sand", "erde", "fels", "beton", "palme", "putz_alt", "rost", "basalt", "asphalt", "putz", "dach", "holz",
        "metall", "stoff", "sandsack", "rinde", "laub", "busch"]
# Name: (Pixel in x, Pixel in y, Kontrast)
TILES = {
    "gras": (80, 80, 1), "sand": (80, 80, 1), "erde": (80, 80, 1), "fels": (64, 64, 1),
    "beton": (40, 40, 0.6), "asphalt": (80, 80, 0.5), "holz": (160, 80, 1), "stoff": (160, 160, 1),
    "dach": (160, 160, 1), "putz": (80, 80, 0.55), "metall": (160, 160, 1), "laub": (64, 64, 1.2),
    "sandsack": (128, 128, 1), "busch": (64, 64, 1.2), "rinde": (64, 64, 1.1),
    "deck": (160, 160, 1), "wellblech": (160, 160, 1), "platten": (320, 320, 1),
}


def main():
    folder = pathlib.Path(sys.argv[1])
    sheet = Image.new("RGB", (SIZE * COLUMNS, SIZE * ROWS))
    for i, (name, (nx, ny, contrast)) in enumerate(TILES.items()):
        source = Image.open(next(folder.glob(name + ".*"))).convert("RGB")
        tile = source.resize((nx, ny), Image.BOX)
        if contrast != 1:  # Farbe kommt aus dem Spiel, hier zählt nur Hell und Dunkel
            tile = ImageEnhance.Contrast(tile.convert("L").convert("RGB")).enhance(contrast)
        tile = tile.quantize(24, dither=Image.Dither.NONE).convert("RGB")
        sheet.paste(tile.resize((SIZE, SIZE), Image.NEAREST), (i % COLUMNS * SIZE, i // COLUMNS * SIZE))
    extend(sheet)
    out = pathlib.Path(__file__).resolve().parent.parent / "client/images/blocks.png"
    sheet.quantize(256, dither=Image.Dither.NONE).save(out, optimize=True)
    print(out, out.stat().st_size // 1024, "KB")
    fine()
    sacking()


def place(i, size):
    return i % COLUMNS * size, i // COLUMNS * size


def extend(sheet):
    """Schichten hinter TILES anhängen, siehe COPIES."""
    names = list(TILES)
    for i, source in enumerate(COPIES.values(), len(TILES)):
        x, y = place(names.index(source), SIZE) if source else (0, 0)
        tile = sheet.crop((x, y, x + SIZE, y + SIZE)) if source else Image.new("RGB", (SIZE, SIZE), "white")
        sheet.paste(tile, place(i, SIZE))


def fine():
    """Feiner Bogen: der grobe in doppelter Größe, darüber die hoch aufgelösten Kacheln."""
    root = pathlib.Path(__file__).resolve().parent
    images = root.parent / "client/images"
    sheet = Image.open(images / "blocks.png").convert("RGB")
    sheet = sheet.resize((sheet.width * FINE_SIZE // SIZE, sheet.height * FINE_SIZE // SIZE), Image.NEAREST)
    names = list(TILES) + list(COPIES)
    for name in FINE:
        tile = Image.open(root / f"textures/fein/{name}.jpg").convert("RGB")
        sheet.paste(tile.resize((FINE_SIZE, FINE_SIZE), Image.LANCZOS), place(names.index(name), FINE_SIZE))
    out = images / "blocks_fein.webp"
    sheet.save(out, quality=88, method=6)
    print(out, out.stat().st_size // 1024, "KB")


def sacking():
    """Jutegewebe der runden Sandsäcke, ein eigenes Bild außerhalb des Bogens (Surfaces.sacking)."""
    root = pathlib.Path(__file__).resolve().parent
    weave = Image.open(root / "textures/jute.jpg").convert("RGB").resize((512, 512), Image.LANCZOS)
    weave.quantize(64, dither=Image.Dither.NONE).save(root.parent / "client/images/jute.png", optimize=True)


if __name__ == "__main__":
    main()
