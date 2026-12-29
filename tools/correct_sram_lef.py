import os
import re
from pathlib import Path
from decimal import Decimal as D

import klayout.db as db

source = Path(os.environ["SRAM_LEF"])

destination = Path(
    "src/macros/RM_IHPSG13_1P_256x16_c2_bm_bist.lef"
)

text = source.read_text()

# Previously identified empty Metal4 corridors.
corridors = [
    ("4.26", "7.07"),
    ("26.74", "29.55"),
    ("49.22", "52.03"),
    ("71.70", "74.51"),
    ("151.05", "153.86"),
    ("173.53", "176.34"),
    ("184.77", "187.58"),
    ("196.01", "198.82"),
    ("229.73", "232.54"),
]

corridors = [(D(a), D(b)) for a, b in corridors]

y1 = D("39.085")
y2 = D("45.205")

# Recheck the physical geometry before editing.
layout = db.Layout()
layout.read(os.environ["SRAM_GDS"])

cell = layout.cell("RM_IHPSG13_1P_256x16_c2_bm_bist")
assert cell is not None

for number, (a, b) in enumerate(corridors, 1):

    box = db.DBox(
        float(a), float(y1),
        float(b), float(y2)
    )

    query = db.Region(box.to_itype(layout.dbu))

    # Check Metal4 drawing/fill and adjacent via layers.
    for layer, datatype in [
        (50, 0), (50, 22), (49, 0), (66, 0)
    ]:
        index = layout.find_layer(layer, datatype)

        if index is None:
            continue

        geometry = db.Region(
            cell.begin_shapes_rec(index)
        )

        if not (geometry & query).is_empty():
            raise RuntimeError(
                f"Physical geometry in corridor {number}, "
                f"layer {layer}/{datatype}"
            )

print("All nine corridors passed geometry checks")

# Modify only Metal4 OBS rectangles.
in_obs = False
layer = None

output = []
modified = 0
covered = [D("0")] * len(corridors)

rect_pattern = re.compile(
    r"^(\s*)RECT\s+"
    r"(-?[\d.]+)\s+(-?[\d.]+)\s+"
    r"(-?[\d.]+)\s+(-?[\d.]+)\s*;"
)

for line in text.splitlines():

    fields = line.strip().split()

    if fields and fields[0] == "OBS":
        in_obs = True

    elif fields and fields[0] == "END":
        in_obs = False

    elif fields and fields[0] == "LAYER":
        layer = fields[1]

    if in_obs and layer == "Metal4":

        match = rect_pattern.fullmatch(line)

        if match:

            indent = match.group(1)

            x1, low, x2, high = map(
                D, match.groups()[1:]
            )

            if low == y1 and high == y2:

                segments = [(x1, x2)]

                for i, (a, b) in enumerate(corridors):

                    updated = []

                    for left, right in segments:

                        lo = max(left, a)
                        hi = min(right, b)

                        if lo >= hi:
                            updated.append((left, right))
                            continue

                        covered[i] += hi - lo

                        if left < lo:
                            updated.append((left, lo))

                        if hi < right:
                            updated.append((hi, right))

                    segments = updated

                if segments != [(x1, x2)]:

                    modified += 1

                    for left, right in segments:

                        output.append(
                            f"{indent}RECT {left} {low} "
                            f"{right} {high} ;"
                        )

                    continue

    output.append(line)

# Require every corridor to have been accounted for.
for i, (a, b) in enumerate(corridors):

    if covered[i] != b - a:
        raise RuntimeError(
            f"Unexpected obstruction coverage "
            f"for corridor {i + 1}"
        )

assert modified > 0

destination.parent.mkdir(
    parents=True, exist_ok=True
)

destination.write_text(
    "\n".join(output) + "\n"
)

print("Modified obstruction rectangles:", modified)
print("Corrected LEF:", destination)
print("Original PDK LEF remains unchanged")