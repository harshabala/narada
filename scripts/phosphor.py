#!/usr/bin/env python3
"""Write menubar/Sources/Narada/PhosphorPaths.swift from Phosphor's SVG files.

The list of icons is the NaradaIconName enum. To add one, add its case there and run:

    npm pack @phosphor-icons/core@2.1.1 && tar xf phosphor-icons-core-2.1.1.tgz
    python3 -I scripts/phosphor.py package/assets

Curves and arcs become absolute cubic segments, so the app needs only M, L, C and Z.
"""
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NAMES = ROOT / "menubar/Sources/Narada/IconName.swift"
OUT = ROOT / "menubar/Sources/Narada/PhosphorPaths.swift"
ARGS = {"M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "T": 2, "A": 7, "Z": 0}


def tokens(d):
    """Yield (command, numbers), splitting repeated arguments and packed arc flags."""
    for cmd, body in re.findall(r"([a-zA-Z])([^a-zA-Z]*)", d):
        size = ARGS[cmd.upper()]
        if size == 0:
            yield cmd, []
            continue
        values, i = [], 0
        number = re.compile(r"[\s,]*([+-]?(?:\d+\.?\d*|\.\d+))")
        flag = re.compile(r"[\s,]*([01])")
        while body[i:].strip(" ,\n"):
            in_flag = cmd in "aA" and len(values) % 7 in (3, 4)
            m = (flag if in_flag else number).match(body, i)
            values.append(float(m.group(1)))
            i = m.end()
        for k in range(0, len(values), size):
            yield cmd, values[k:k + size]
            cmd = {"M": "L", "m": "l"}.get(cmd, cmd)


def arc(x0, y0, rx, ry, rotation, large, sweep, x, y):
    """SVG 1.1 F.6: endpoint arc to cubic segments of at most a quarter turn."""
    if (x0, y0) == (x, y) or rx == 0 or ry == 0:
        return [(x0, y0, x, y, x, y)]
    phi = math.radians(rotation)
    cos, sin = math.cos(phi), math.sin(phi)
    dx, dy = (x0 - x) / 2, (y0 - y) / 2
    x1, y1 = cos * dx + sin * dy, -sin * dx + cos * dy
    rx, ry = abs(rx), abs(ry)
    grow = math.sqrt(max(1, (x1 / rx) ** 2 + (y1 / ry) ** 2))
    rx, ry = rx * grow, ry * grow
    top = max(0, (rx * ry) ** 2 - (rx * y1) ** 2 - (ry * x1) ** 2)
    k = math.sqrt(top / ((rx * y1) ** 2 + (ry * x1) ** 2)) * (-1 if large == sweep else 1)
    cx1, cy1 = k * rx * y1 / ry, -k * ry * x1 / rx
    cx, cy = cos * cx1 - sin * cy1 + (x0 + x) / 2, sin * cx1 + cos * cy1 + (y0 + y) / 2
    start = math.atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
    end = math.atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx)
    turn = end - start
    if sweep and turn < 0:
        turn += 2 * math.pi
    if not sweep and turn > 0:
        turn -= 2 * math.pi
    n = max(1, math.ceil(abs(turn) / (math.pi / 2) - 1e-9))
    step = turn / n
    t = 4 / 3 * math.tan(step / 4)

    def at(px, py):
        return cos * rx * px - sin * ry * py + cx, sin * rx * px + cos * ry * py + cy

    out = []
    for i in range(n):
        a, b = start + i * step, start + (i + 1) * step
        out.append((
            *at(math.cos(a) - t * math.sin(a), math.sin(a) + t * math.cos(a)),
            *at(math.cos(b) + t * math.sin(b), math.sin(b) - t * math.cos(b)),
            *at(math.cos(b), math.sin(b)),
        ))
    return out


def flatten(d):
    x = y = sx = sy = 0.0
    last = None
    out = []

    def emit(cmd, *values):
        out.append(cmd + " ".join(f"{v:.1f}".rstrip("0").rstrip(".") for v in values))

    for cmd, v in tokens(d):
        up = cmd.upper()
        rel = cmd != up
        ox, oy = (x, y) if rel else (0.0, 0.0)
        curve = None
        if up == "M":
            x, y = v[0] + ox, v[1] + oy
            sx, sy = x, y
            emit("M", x, y)
        elif up in "LHV":
            if up != "V":
                x = v[0] + ox
            if up != "H":
                y = v[-1] + oy
            emit("L", x, y)
        elif up in "CS":
            p = [n + (ox if i % 2 == 0 else oy) for i, n in enumerate(v)]
            if up == "S":
                p = [*(last or (x, y)), *p]
            emit("C", *p)
            curve = (2 * p[4] - p[2], 2 * p[5] - p[3])
            x, y = p[4], p[5]
        elif up in "QT":
            raise SystemExit("quadratic segments are not used by Phosphor; add them if that changes")
        elif up == "A":
            ex, ey = v[5] + ox, v[6] + oy
            for c in arc(x, y, *v[:5], ex, ey):
                emit("C", *c)
            x, y = ex, ey
        else:
            emit("Z")
            x, y = sx, sy
        last = curve
    return "".join(out)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    assets = Path(sys.argv[1])
    cases = re.findall(r'^    case (\w+)(?: = "([^"]+)")?$', NAMES.read_text(), re.M)
    rows = []
    for swift, raw in cases:
        name = raw or swift
        pair = []
        for weight, file in (("regular", name), ("bold", f"{name}-bold")):
            svg = (assets / weight / f"{file}.svg").read_text()
            paths = re.findall(r'<path d="([^"]+)"', svg)
            if not paths:
                raise SystemExit(f"{file} has no <path> elements")
            pair.append("".join(flatten(p) for p in paths))
        rows.append(
            f'        .{swift}: (\n            regular: "{pair[0]}",\n            bold: "{pair[1]}"\n        ),'
        )
    OUT.write_text(
        "// Written by scripts/phosphor.py. Do not edit by hand.\n"
        "// Phosphor Icons 2.1.1, MIT licence, https://phosphoricons.com\n"
        "enum PhosphorPaths {\n"
        "    static let all: [NaradaIconName: (regular: String, bold: String)] = [\n"
        + "\n".join(rows)
        + "\n    ]\n}\n"
    )
    print(f"{len(rows)} icons written to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
