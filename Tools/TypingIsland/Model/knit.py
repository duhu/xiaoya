"""Bake a seamless 8 × 8 stockinette tile. Run with Blender's python3 + NumPy.

    /Applications/Blender.app/Contents/Resources/*/python/bin/python3.* Tools/TypingIsland/Model/knit.py

Knit.png is a neutral multiplier for dyed wool. KnitNormal.png is linear
tangent-space data with +Y pointing toward the top of the image (OpenGL).
"""

import struct
import zlib
from pathlib import Path

import numpy as np

STITCHES = 8
SIZE = 512
PITCH = 2 * SIZE // STITCHES  # Bake at 2× and average for smooth yarn edges.


def write_png(path, data):
    """Write 8-bit grayscale or RGB without a profile, using only stdlib."""
    def chunk(tag, payload):
        crc = zlib.crc32(tag + payload)
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    h, w = data.shape[:2]
    header = struct.pack(">IIBBBBB", w, h, 8, 0 if data.ndim == 2 else 2, 0, 0, 0)
    lines = b"".join(b"\0" + row.tobytes() for row in data)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(lines, 9)) + chunk(b"IEND", b""))


def knit():
    """Project the two visible legs of each loop onto a periodic height field."""
    rng = np.random.default_rng(731)
    n = STITCHES * PITCH
    surface = np.full((n, n), -0.14)
    fibers = np.zeros_like(surface)
    # Vertical coordinate increases upward, so the two legs form a V.
    for i, j in np.ndindex(STITCHES, STITCHES):
        rows = np.arange(-PITCH // 2, 3 * PITCH // 2) + j * PITCH
        cols = np.arange(-PITCH // 4, 5 * PITCH // 4) + i * PITCH
        region = np.ix_(n - 1 - rows % n, cols % n)
        x = ((cols + 0.5) / PITCH - i - 0.5) - rng.normal(0, 0.017)
        y = ((rows[:, None] + 0.5) / PITCH - j) - rng.normal(0, 0.03)
        for side in (-1, 1):
            # Slight variation in tension keeps the yarn from looking stamped.
            slope = rng.normal(0.33, 0.021)
            dx = x - side * (0.25 + slope * (y - 0.5))
            t = y + side * slope * dx / (1 + slope ** 2)
            across = dx / np.sqrt(1 + slope ** 2) + side * 0.019 * np.sin(5 * t)
            radius = rng.normal(0.244, 0.008)
            u = np.clip(across / radius, -1, 1)
            # Round yarn dives under the next loop at both ends.
            depth = radius * np.sqrt(1 - u * u) - 0.43 * (t - 0.5) ** 2
            # Three twisted plies with finer filaments following the helix.
            angle = np.arcsin(u)
            phase = 3 * angle + rng.uniform(12, 16) * t + rng.uniform(0, 2 * np.pi)
            phase += 0.39 * np.sin(angle * 3 + t * 8)
            groove = (0.5 - 0.5 * np.cos(phase)) ** 3
            grain = np.sin(7 * phase + 0.9 * np.sin(3 * angle + 13 * t))
            grain += np.cos(11 * phase + 2 * np.sin(5 * t))
            depth -= 0.045 * groove + 0.0025 * grain
            depth += rng.normal(0, 0.006)
            front = (np.abs(across) < radius) & (depth > surface[region])
            surface[region] = np.where(front, depth, surface[region])
            fibers[region] = np.where(front, 0.046 * grain - 0.10 * groove, fibers[region])
    fibers += rng.normal(0, 0.085, surface.shape)
    return surface, fibers


def bake():
    surface, fibers = knit()
    # Periodic Gaussian filters keep occlusion and tangent normals seamless.
    n = surface.shape[0]
    spectrum = np.fft.rfft2(surface)
    freq2 = np.fft.fftfreq(n)[:, None] ** 2 + np.fft.rfftfreq(n) ** 2

    def blur(width):
        kernel = np.exp(-2 * np.pi ** 2 * (width * PITCH) ** 2 * freq2)
        return np.fft.irfft2(spectrum * kernel)

    relief = blur(0.013)
    occlusion = np.maximum(0, blur(0.15) - relief)
    shade = 1.00 - 0.73 * (0.24 - relief) - 1.55 * occlusion + fibers
    dx = np.roll(relief, -1, axis=1) - np.roll(relief, 1, axis=1)
    dy = np.roll(relief, -1, axis=0) - np.roll(relief, 1, axis=0)
    slope = PITCH * 0.5 * 0.34
    normal = np.stack((-slope * dx, slope * dy, np.ones_like(relief)), axis=-1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)

    def resolve(image):
        image = image.reshape(SIZE, 2, SIZE, 2, *image.shape[2:]).mean(axis=(1, 3))
        return np.rint(255 * np.clip(image, 0, 1)).astype(np.uint8)

    return resolve(np.maximum(shade, 0.3)), resolve(0.5 * normal + 0.5)


if __name__ == "__main__":
    resources = Path(__file__).resolve().parents[1] / "Resources"
    wool, normals = bake()
    write_png(resources / "Knit.png", wool)
    write_png(resources / "KnitNormal.png", normals)
