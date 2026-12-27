#!/usr/bin/env python3
"""Narada design system verifier (Dark Obsidian & Ice Blue + Light Crisp Cobalt).

1. Contrast: every text color in DarkHex and LightHex clears >= 4.5:1 on every surface
   (rail, canvas, card, elevated, hover, and 12%/10% status washes).
2. Hygiene: flags stock Aqua `.roundedBorder` text fields, sub-11pt font sizes,
   and decorative sparkle symbols in menubar/Sources/Narada/.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "menubar/Sources/Narada"
THEME = SOURCES / "Theme.swift"
MINIMUM = 4.5


def rgb(value: str):
    return tuple(int(value[i : i + 2], 16) / 255 for i in (0, 2, 4))


def over(top, alpha: float, base):
    return tuple(t * alpha + b * (1 - alpha) for t, b in zip(top, base))


def luminance(color):
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in color]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a, b) -> float:
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def extract_enum(text: str, name: str) -> dict[str, str]:
    m = re.search(rf"enum {name}\s*\{{(.*?)\n    \}}", text, re.S)
    if not m:
        return {}
    return dict(re.findall(r"static let (\w+)\s*:\s*UInt32\s*=\s*0x([0-9A-Fa-f]{6})", m.group(1)))


def check_mode(label: str, hexes: dict[str, str], wash_alpha: float) -> list[str]:
    surfaces = ["rail", "canvas", "card", "elevated", "hover"]
    texts = ["ink", "body", "muted", "accent", "success", "warning", "danger"]
    missing = [n for n in surfaces + texts + ["onAccent"] if n not in hexes]
    if missing:
        return [f"Theme.swift ({label}): missing tokens: {', '.join(missing)}"]

    failures = []
    for t in texts:
        tc = rgb(hexes[t])
        for s in surfaces:
            ratio = contrast(tc, rgb(hexes[s]))
            if ratio < MINIMUM:
                failures.append(f"{label} contrast: {t} (#{hexes[t]}) on {s} (#{hexes[s]}) is {ratio:.2f}:1 (< {MINIMUM}:1)")
    on_acc = contrast(rgb(hexes["onAccent"]), rgb(hexes["accent"]))
    if on_acc < MINIMUM:
        failures.append(f"{label} contrast: onAccent (#{hexes['onAccent']}) on accent (#{hexes['accent']}) is {on_acc:.2f}:1 (< {MINIMUM}:1)")
    for t in ("accent", "success", "warning", "danger"):
        tc = rgb(hexes[t])
        for s in ("card", "elevated"):
            fill = over(tc, wash_alpha, rgb(hexes[s]))
            ratio = contrast(tc, fill)
            if ratio < MINIMUM:
                failures.append(f"{label} contrast: {t} on {int(wash_alpha*100)}% wash/{s} is {ratio:.2f}:1 (< {MINIMUM}:1)")
    return failures


def check_hygiene() -> list[str]:
    patterns = [
        (r"\.textFieldStyle\(\.roundedBorder\)", "Aqua roundedBorder text field; use .naradaInputField()"),
        (r'systemName:\s*"sparkles"', "decorative sparkles SF Symbol"),
    ]
    failures = []
    for path in sorted(SOURCES.glob("*.swift")):
        if path.name == "PhosphorPaths.swift":
            continue
        for lineno, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            for pat, msg in patterns:
                if re.search(pat, line):
                    failures.append(f"{path.name}:{lineno}: {msg}")
            if re.search(r"\.font\(\.system\(size:\s*(?:[0-9]|10)(?:\.\d+)?\b", line):
                failures.append(f"{path.name}:{lineno}: sub-11pt font size")
    return failures


def main():
    text = THEME.read_text()
    failures = (
        check_mode("Dark", extract_enum(text, "DarkHex"), 0.12)
        + check_mode("Light", extract_enum(text, "LightHex"), 0.10)
        + check_hygiene()
    )
    for f in failures:
        print(f)
    if failures:
        sys.exit(f"check_design: FAIL ({len(failures)} issue(s))")
    print("check_design: OK (Dark Obsidian/Ice Blue + Light Crisp Cobalt >= 4.5:1 across all surfaces & washes)")


if __name__ == "__main__":
    main()
