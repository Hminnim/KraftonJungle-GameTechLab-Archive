"""STAGE-13: collision for the STAGE-11 lookdev meshes.

The engine uses `<mesh>.obj.bodysetup` as a static mesh's collision and falls back to ONE box around the
whole mesh when the file is missing (`UStaticMesh::GetBodySetup`). STAGE-11 shipped
`Models/CampusLookdevMerged/*.obj` (the render-merged campus cells with lookdev materials) and `Models/CampusProps/*.obj` without bodysetup files, so every 32 m cell became one solid box:
the player floated on top of it and the spring-arm camera hit it.

  * CampusLookdevMerged: copy the matching `Models/CampusMerged/<name>.obj.bodysetup`
    (made by merge_campus_render.py). The lookdev meshes have the same vertices as the originals
    (only materials differ), so the boxes fit as they are. Stairs, floors and walls keep every box.
  * CampusProps: trees and street lamps block with a trunk/pole box, bushes do not block,
    other props keep the default whole-mesh box (no file).

Usage (repo root):  python Tools/Stage/fix_lookdev_collision.py
"""
import json
import os

ROOT = os.path.join(os.path.dirname(__file__), "..", "..", "HitoriProject", "Content", "Models")
LOOKDEV = os.path.join(ROOT, "CampusLookdevMerged")
ORIGINAL = os.path.join(ROOT, "CampusMerged")
PROPS = os.path.join(ROOT, "CampusProps")
TRUNK_PROPS = ("SM_Campus_RealisticTree", "SM_Campus_JungleTree", "SM_Campus_BeechTree", "SM_Campus_StreetLamp")
NO_COLLISION_PROPS = ("SM_Campus_Bush",)
TRUNK_SAMPLE_HEIGHT = 0.8     # m above the lowest vertex used to find the trunk footprint
TRUNK_HEIGHT = 2.5            # m, height of the trunk box
TRUNK_MIN_SIZE = 0.25         # m
EMPTY = {"Properties": {}, "BoneName": "", "PhysicsType": 0, "bOverrideMass": False, "MassInKgOverride": 0,
         "Friction": 0.5, "Restitution": 0.1, "BoxElems": [], "SphereElems": [], "SphylElems": []}


def vertices(path):
    out = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("v "):
                x, y, z = map(float, line.split()[1:4])
                out.append((-z, x, y))          # ObjImporter.cpp ToEngine
    return out


def write(path, body):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(body, f, indent=2)


def fix_merged():
    count = 0
    for name in sorted(os.listdir(LOOKDEV)):
        if not name.endswith(".obj"):
            continue
        src = os.path.join(ORIGINAL, name + ".bodysetup")
        if not os.path.exists(src):
            print(f"  no original collision for {name}, skipped")
            continue
        with open(src, encoding="utf-8") as f:
            write(os.path.join(LOOKDEV, name + ".bodysetup"), json.load(f))
        count += 1
    print(f"CampusLookdevMerged: copied {count} collision files from CampusMerged")


def fix_props():
    for name in sorted(os.listdir(PROPS)):
        if not name.endswith(".obj"):
            continue
        base = name[:-4]
        dst = os.path.join(PROPS, name + ".bodysetup")
        if base in NO_COLLISION_PROPS:
            write(dst, EMPTY)
            print(f"  {base}: no collision")
        elif base in TRUNK_PROPS:
            vs = vertices(os.path.join(PROPS, name))
            zmin = min(v[2] for v in vs)
            low = [v for v in vs if v[2] <= zmin + TRUNK_SAMPLE_HEIGHT]
            x0, x1 = min(v[0] for v in low), max(v[0] for v in low)
            y0, y1 = min(v[1] for v in low), max(v[1] for v in low)
            sx, sy = max(x1 - x0, TRUNK_MIN_SIZE), max(y1 - y0, TRUNK_MIN_SIZE)
            body = dict(EMPTY, BoxElems=[{
                "Center": {"X": (x0 + x1) / 2, "Y": (y0 + y1) / 2, "Z": zmin + TRUNK_HEIGHT / 2},
                "Rotation": {"Pitch": 0.0, "Yaw": 0.0, "Roll": 0.0},
                "X": sx, "Y": sy, "Z": TRUNK_HEIGHT}])
            write(dst, body)
            print(f"  {base}: trunk box {sx:.2f} x {sy:.2f} x {TRUNK_HEIGHT} m")


if __name__ == "__main__":
    fix_merged()
    fix_props()
