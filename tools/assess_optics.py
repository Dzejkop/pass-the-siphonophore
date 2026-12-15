"""Regression test for distorted transmission of the seabed and a rear swimmer.

Run in the imported project with a graphical Godot editor binary:
    godot --resolution 1440x900 --script res://tools/test_optics.gd
    python -m pip install numpy pillow
    python tools/assess_optics.py [capture_directory ...]

Default capture directory is CAPTURE_DIR or build/optics. Exit 0 means every
capture passed. Missing frames, incomplete captures and regressions exit 1.
"""

import argparse
import json
import os
from pathlib import Path

import numpy as np
from PIL import Image


def correlation(x, y):
    """Compute per-channel Pearson r across pixels, optionally for many shifts."""
    x = x - x.mean(axis=-2, keepdims=True)
    y = y - y.mean(axis=-2, keepdims=True)
    dot = (x * y).sum(axis=-2)
    norm = np.sqrt((x * x).sum(axis=-2) * (y * y).sum(axis=-2))
    return dot / np.maximum(norm, 1e-6)


def read_capture(directory):
    metadata = json.loads((directory / "optics.json").read_text(encoding="utf-8"))
    if metadata.get("incomplete"):
        raise ValueError("Capture stopped before all eight frames were written")
    with Image.open(directory / "bare_a.png") as im:
        size = im.size
    scale = np.array(size) / metadata["span"]
    center = np.multiply(metadata["front"], scale) - 0.5
    rear = np.multiply(metadata["rear"], scale) - 0.5
    radius = metadata["radius"] * scale[0]
    if not np.isclose(scale[0], scale[1], rtol=0.01) or not radius >= 45:
        raise ValueError("Use a larger, uniformly scaled window, e.g. 1440x900")
    # Keep only a small area around the front swimmer plus the lens footprint.
    limit = np.ceil(1.5 * radius + 3)
    lo, hi = np.floor(center - limit).astype(int), np.ceil(center + limit).astype(int)
    if np.any(lo < 0) or np.any(hi > size):
        raise ValueError("Calibration target extends beyond the viewport")

    def rgb(name):
        with Image.open(directory / name) as image:
            if image.size != size:
                raise ValueError(f"Frame dimensions changed at {name}")
            crop = image.crop((*lo, *hi)).convert("RGB")
            return np.asarray(crop, dtype=np.float32)

    # Subtract complementary charts to cancel additive lighting and organelles.
    pairs = {}
    for tag in ("bare", "front", "rear", "both"):
        pairs[tag] = rgb(f"{tag}_a.png") - rgb(f"{tag}_b.png")
    print(f"{directory}: {size[0]}x{size[1]}, projected radius {radius:.1f} px")
    return pairs, center - lo, rear - lo, radius


def find_shift(bare, front, radius, dx, dy, r, xs, ys, train, bands, ysign):
    # Search radial shifts independently for RGB. Exclude near-zero offsets
    # so ordinary alpha blending can't masquerade as displaced transmission.
    offsets = np.arange(-0.50 * radius, 0.50 * radius, max(0.75, radius / 240))
    offsets = offsets[np.abs(offsets) > max(0.052 * radius, 4.0)]
    shifts, scores = [], []
    for band in bands:
        sel = train & (abs(r / radius - band) < 0.03)
        x, y = xs[sel], ys[sel]
        px = x - np.outer(offsets, dx[sel] / r[sel])
        py = y - np.outer(offsets, dy[sel] / r[sel]) * ysign
        refs = bare[np.rint(py).astype(int), np.rint(px).astype(int)]
        fit = correlation(refs, front[y, x])
        shifts.append(offsets[fit.argmax(axis=0)])
        scores.append(fit.max(axis=0))
    return np.array(shifts), np.mean(scores)


def warp(image, x, y):
    """Bilinearly sample a measured displacement map, one UV per color."""
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - ix, y - iy
    c = np.arange(3)
    a = image[iy, ix, c] * (1 - fx) + image[iy, ix + 1, c] * fx
    b = image[iy + 1, ix, c] * (1 - fx) + image[iy + 1, ix + 1, c] * fx
    return (1 - fy) * a + fy * b


def check(name, reference, actual, x, y, sx, sy):
    if len(x) < 200:
        raise ValueError(f"{name}: insufficient overlap")
    target = actual[y, x]
    fixed = reference[y, x]
    shifted = warp(reference, sx, sy)
    if fixed.std() < 12:
        raise ValueError(f"{name}: missing reference signal")
    direct = correlation(target, fixed).mean()
    displaced = correlation(target, shifted).mean()
    energy = target.std() / fixed.std()
    print(f"  {name} ({len(target)} held-out px): direct r={direct:.3f}, "
          f"displaced r={displaced:.3f}, RMS output/input={energy:.3f}")
    # A mixture of direct and refracted light can still correlate well with a
    # displaced reference. Fit both coefficients to catch that separate failure.
    design = np.stack([fixed.ravel(), shifted.ravel()], axis=1)
    leak, bent = np.linalg.lstsq(design, target.ravel(), rcond=None)[0]
    print(f"    fitted scale direct {leak:.3f}, displaced {bent:.3f}")

    # Intentionally loose relative to the reference capture (~0.74 displaced
    # correlation, ~0.53 displaced gain, near-zero direct response).
    failures = []
    if not (displaced >= 0.40 and bent >= 0.15):
        failures.append(f"{name}: weak or absent refracted detail")
    if not (abs(direct) <= 0.28 and abs(leak) <= 0.15):
        failures.append(f"{name}: substantial undisplaced leakage")
    return failures


def assess(directory):
    pairs, center, rear, radius = read_capture(directory)
    bare, front = pairs["bare"], pairs["front"]
    # Hold out alternating angular sectors from the radial lens fit. Only use
    # the single-swimmer pair for fitting. Reuse this exact model for overlap.
    ys, xs = np.mgrid[-int(radius):int(radius), -int(radius):int(radius)]
    xs += round(center[0])
    ys += round(center[1])
    dx, dy = xs - center[0], ys - center[1]
    r = np.hypot(dx, dy)
    sectors = np.cos(9 * np.arctan2(dy, dx))
    train = sectors > 0.2
    test = (sectors < -0.2) & (r > 0.23 * radius) & (r < 0.86 * radius)
    bands = np.arange(0.22, 0.90, 0.06)
    args = bare, front, radius, dx, dy, r, xs, ys, train, bands
    shifts, fit = find_shift(*args, 1)
    _, mirrored = find_shift(*args, -1)
    print(f"  annular fit, standard / mirrored Y: {fit:.3f} / {mirrored:.3f}")
    print("  signed inward shift in px (median RGB):", np.round(np.median(shifts, axis=0), 1))
    x, y = xs[test], ys[test]
    shift = np.stack([np.interp(r[test] / radius, bands, q) for q in shifts.T], axis=1)
    sx = x[:, None] - shift * (dx[test] / r[test])[:, None]
    sy = y[:, None] - shift * (dy[test] / r[test])[:, None]

    failures = check("chart through front", bare, front, x, y, sx, sy)
    if fit <= mirrored:
        failures.append("the vertical UV direction may be flipped")
    # Remove the front-only response. The remaining effect of adding a rear
    # swimmer should match a displaced version of that swimmer over the plate.
    overlap = np.hypot(x - rear[0], y - rear[1]) < 0.85 * radius
    overlap &= (np.hypot(sx - rear[0], sy - rear[1]) < 0.85 * radius).all(axis=1)
    failures += check(
        "rear change through front", pairs["rear"] - bare, pairs["both"] - front,
        x[overlap], y[overlap], sx[overlap], sy[overlap]
    )
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directories", nargs="*", type=Path)
    dirs = parser.parse_args().directories or [Path(os.getenv("CAPTURE_DIR") or "build/optics")]
    passed = True
    for directory in dirs:
        try:
            failures = assess(directory)
        except (OSError, ValueError, KeyError, IndexError, TypeError) as error:
            failures = [f"{directory}: {error}"]
        if failures:
            passed = False
            for reason in failures:
                print("FAIL", reason)
        else:
            print("PASS", directory)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
