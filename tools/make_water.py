#!/usr/bin/env python3
"""Baut client/images/wasser.png für das feine Wasser (client/scripts/water.gd, Maps mit `look fein`).

Aufruf: python tools/make_water.py      (braucht numpy und Pillow)
Rot und Grün: Neigung der Kräuselwellen in x und z, Blau: Schaumnetz. Alles kachelt nahtlos.
"""
import pathlib

import numpy as np
from PIL import Image

N = 512
rng = np.random.default_rng(1944)


def ripples() -> tuple[np.ndarray, np.ndarray]:
    """Neigung einer zufälligen Wasserfläche aus einem Wellenspektrum mit Vorzugsrichtung."""
    k = np.fft.fftfreq(N, 1 / N)
    kx, kz = np.meshgrid(k, k)
    length = np.hypot(kx, kz)
    length[0, 0] = 1
    along = (kx * 0.45 + kz * 0.89) / length
    power = length ** -2.1 * np.exp(-((length / 70) ** 2)) * np.exp(-((3 / length) ** 2)) * (0.25 + 0.75 * along**2)
    power[0, 0] = 0
    waves = np.fft.fft2(rng.standard_normal((N, N))) * power
    dx, dz = (np.real(np.fft.ifft2(1j * a * waves)) for a in (kx, kz))
    scale = 3.2 * np.std(np.stack([dx, dz]))
    return dx / scale, dz / scale


def lace() -> np.ndarray:
    """Schaumnetz: hell an den Grenzen zwischen verzerrten Zellen (Abstand zum zweitnächsten minus nächsten Punkt)."""
    y, x = np.mgrid[0:N, 0:N] / N
    for f, a in ((2, 0.022), (5, 0.011), (11, 0.005)):
        p = rng.uniform(0, 2 * np.pi, 4)
        x, y = x + a * np.sin(2 * np.pi * f * y + p[0]) + a * np.cos(2 * np.pi * f * (x + y) + p[1]), \
            y + a * np.sin(2 * np.pi * f * x + p[2]) + a * np.cos(2 * np.pi * f * (x - y) + p[3])
    out = np.zeros((N, N))
    for count, weight in ((60, 0.6), (260, 0.4)):
        near = np.full((2, N, N), 9.0)
        for px, py in rng.uniform(0, 1, (count, 2)):
            dx, dy = np.abs((x - px + 0.5) % 1 - 0.5), np.abs((y - py + 0.5) % 1 - 0.5)
            d = np.hypot(dx, dy)
            near[1] = np.minimum(near[1], np.maximum(near[0], d))
            near[0] = np.minimum(near[0], d)
        gap = (near[1] - near[0]) * np.sqrt(count)
        out += weight * np.exp(-gap * 4.5)
    rank = np.argsort(np.argsort(out.ravel())).reshape(N, N) / N**2  # gleichverteilt: Schwelle = bedeckter Anteil
    return rank


dx, dz = ripples()
rgb = np.stack([dx * 0.5 + 0.5, dz * 0.5 + 0.5, lace()], -1)
out = pathlib.Path(__file__).resolve().parent.parent / "client/images/wasser.png"
Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)).save(out, optimize=True)
print(out, out.stat().st_size // 1024, "KB")
