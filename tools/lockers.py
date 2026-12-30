#!/usr/bin/env python3
"""Stellt Munitions- und Sanitätsschränke an die Ziele einer fertigen Map-Datei.

Aufruf: python3 tools/lockers.py client/level/flugplatz.txt …   (nur Standardbibliothek)
Die Generatoren rufen das am Ende selbst auf. Die Plätze sind von Hand gewählt und stehen je Map in
tools/lockers/MAP.txt; vorhandene Schränke werden ersetzt. Prüfen: cargo test lockers und
cargo run --release --example spots -- lockers client/level/MAP.txt.
"""
import pathlib
import sys

COMMENT = "# locker ammo|med ziel|hq0|hq1 x z türrichtung [etage]: Schrank am Ziel, aus tools/lockers/"


def add_to(path):
    path = pathlib.Path(path)
    plan = pathlib.Path(__file__).parent / "lockers" / path.name
    spots = [l.strip() for l in plan.read_text(encoding="utf-8").splitlines() if l.startswith("locker ")] if plan.exists() else []
    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if not l.startswith("locker ") and not l.startswith("# locker ammo|med ")]
    if spots:
        lines += [COMMENT] + spots
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(spots)


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        print(f"{arg}: {add_to(arg)} Schränke")
