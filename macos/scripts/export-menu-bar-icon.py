#!/usr/bin/env python3
"""The menu bar's Wortel mark, exported from the app icon's own layers.

The mark is the app icon (`docs/brand.md`): never redrawn, restyled or
approximated. The menu bar takes one colour, a template image that macOS
tints for a light or dark bar, so the tile is left out and the mark's visible
layers (the w and the cursor) are put down as they are in
`Wortel/AppIcon.icon`: each layer's own SVG paths, at the scale and place
its `icon.json` gives (a translation of the layer's centre from the 1024pt
canvas's centre, y down), filled black, the picture cropped to them.

Checked 2026-12-11 against the icon as Icon Composer draws it (`ictool`,
1024px): the w measured 388 by 317px centred at 367.0, 657.5 and the cursor
139 by 500px centred at 673.5, 641.0, against 390 by 318 at 367.8, 657.7
and 140 by 500 at 673.4, 640.7 from the file.

Run it again when the icon changes:

    scripts/export-menu-bar-icon.py    # writes Resources/MenuBarIcon.svg
"""

import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent.parent
ICON = HERE / "Wortel" / "AppIcon.icon"
OUT = HERE / "Resources" / "MenuBarIcon.svg"
CANVAS = 1024.0


def layer_svg(name):
    text = (ICON / "Assets" / name).read_text()
    width = float(re.search(r'<svg[^>]*\swidth="([\d.]+)"', text).group(1))
    height = float(re.search(r'<svg[^>]*\sheight="([\d.]+)"', text).group(1))
    shapes = re.findall(r"<(?:path|rect|circle|ellipse|polygon)\b[^>]*?/>", text)
    if not shapes:
        sys.exit(f"{name}: no shapes found")
    cleaned = []
    for shape in shapes:
        shape = re.sub(r'\s(?:fill|style|fill-opacity)="[^"]*"', "", shape)
        cleaned.append(shape)
    return width, height, cleaned


def main():
    icon = json.loads((ICON / "icon.json").read_text())
    groups, bounds = [], [float("inf"), float("inf"), float("-inf"), float("-inf")]
    for group in icon["groups"]:
        for layer in group["layers"]:
            if layer.get("hidden"):
                continue
            width, height, shapes = layer_svg(layer["image-name"])
            position = layer.get("position", {})
            scale = position.get("scale", 1)
            tx, ty = position.get("translation-in-points", [0, 0])
            left = CANVAS / 2 + tx - width * scale / 2
            top = CANVAS / 2 + ty - height * scale / 2
            bounds = [min(bounds[0], left), min(bounds[1], top),
                      max(bounds[2], left + width * scale), max(bounds[3], top + height * scale)]
            groups.append(f'<g transform="translate({left:.3f} {top:.3f}) scale({scale:g})">'
                          + "".join(shapes) + "</g>")
    x0, y0, x1, y1 = bounds
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{x1 - x0:.3f}" height="{y1 - y0:.3f}" '
           f'viewBox="{x0:.3f} {y0:.3f} {x1 - x0:.3f} {y1 - y0:.3f}" fill="#000">\n'
           f"<!-- Exported from Wortel/AppIcon.icon by scripts/export-menu-bar-icon.py. Don't edit by hand. -->\n"
           + "\n".join(groups) + "\n</svg>\n")
    OUT.write_text(svg)
    print(f"{OUT.relative_to(HERE)}: {x1 - x0:.1f} by {y1 - y0:.1f} on the icon's canvas")


if __name__ == "__main__":
    main()
