"""STAGE-08: merge the detailed campus into per-cell meshes (render sections + collision together).

Why: the detailed survey campus is ~7300 world-space OBJ components (~12k mesh sections). The engine
has no instancing/batching, so every section is a draw call (twice with shadows).

Engine facts this relies on (checked in Source/Runtime):
  * OBJ material slots = [Default] + `newmtl` entries in mtllib order; `usemtl` runs become sections
    (`ObjImporter.cpp` ParseObj/Cook). A component's `OverrideMaterials[i]` overrides slot i.
  * A static mesh's collision is its `<mesh>.bodysetup` (BoxElems/SphereElems/SphylElems in mesh space),
    or one box from the mesh AABB when the file is missing (`Mesh.cpp` UStaticMesh::GetBodySetup).
  * Player movement sweeps skip hidden components (`CollisionQueryFilterCallback.cpp`), so a hidden
    "collision-only" original would not block. Collision therefore moves into the merged mesh.

  * An override replaces the slot material entirely (`MeshComponent.cpp` GetMaterial), so slots are
    deduplicated by the override entry, or by the mtl block when there is no override.

Merged components carry a translation-only world transform (actor root offset), which is baked into
vertices and collision centers, so the originals are reproduced exactly. Translucent (glass) parts merge
only with translucent parts (`*_Glass` meshes). Kept as-is: physics-simulated props, hidden parts,
rotated/scaled transform chains, and the `_Flat`/`_Terrain` approach pairs.
"""

import json
import posixpath
import re
from collections import OrderedDict, defaultdict

CELL = 32.0                      # meters, XY grid for culling granularity (sections are bounded by ~1.5k distinct materials)
MERGED_DIR = "Content/Models/CampusMerged"
KEEP_ACTOR = re.compile(r"(_Flat|_Terrain)$")
FLAG_KEYS = ("bCastShadow", "bReceiveShadow", "bBlockComponent", "bCastHiddenShadow",
             "TranslucencySortPriority", "bReceivesDecals")


def to_engine(x, y, z):
    return (-z, x, y)            # ObjImporter.cpp ToEngine


def from_engine(x, y, z):
    return (y, z, -x)            # inverse of to_engine


def translation_only(t):
    """Location (engine space) if the transform has no rotation/scale, else None."""
    if not t:
        return (0.0, 0.0, 0.0)
    rot, scl = t.get("Rotation", {}), t.get("Scale", {})
    if any(abs(rot.get(k, 0.0)) > 1e-6 for k in ("Pitch", "Yaw", "Roll")):
        return None
    if any(abs(scl.get(k, 1.0) - 1.0) > 1e-6 for k in "XYZ"):
        return None
    loc = t.get("Location", {})
    return (loc.get("X", 0.0), loc.get("Y", 0.0), loc.get("Z", 0.0))


class SourceMesh:
    """Parsed OBJ + its mtl blocks, read from the survey git tree."""

    def __init__(self, tree, path):
        self.path = path
        base = posixpath.dirname(path)
        self.v, self.vt, self.vn = [], [], []
        self.sections = []           # [(material name or None, [face token lists])]
        self.mtllibs = []
        cur = [None, []]
        for raw in tree.read(path).decode("utf-8", "replace").splitlines():
            parts = raw.split()
            if not parts:
                continue
            k = parts[0]
            if k == "v":
                self.v.append(raw.strip())
            elif k == "vt":
                self.vt.append(raw.strip())
            elif k == "vn":
                self.vn.append(raw.strip())
            elif k == "f":
                cur[1].append(parts[1:])
            elif k == "usemtl":
                if cur[1]:
                    self.sections.append(tuple(cur))
                cur = [parts[1], []]
            elif k == "mtllib":
                self.mtllibs.extend(posixpath.normpath(posixpath.join(base, m)) for m in parts[1:])
        if cur[1]:
            self.sections.append(tuple(cur))

        # material blocks in slot order (slot 0 = Default)
        self.materials = OrderedDict()   # name -> {"lines": [...], "d": float}
        for lib in self.mtllibs:
            real = tree.resolve(lib)
            if not real:
                continue
            lib_dir = posixpath.dirname(real)
            block = None
            for raw in tree.read(real).decode("utf-8", "replace").splitlines():
                parts = raw.split()
                if not parts:
                    continue
                if parts[0] == "newmtl":
                    block = {"lines": [], "d": 1.0, "maps": []}
                    self.materials.setdefault(parts[1], block)
                elif block is not None:
                    if parts[0].startswith("map_") or parts[0] in ("bump", "norm"):
                        tex = posixpath.normpath(posixpath.join(lib_dir, parts[-1]))
                        block["lines"].append((parts[0], tex))
                        block["maps"].append(tex)
                    else:
                        if parts[0] == "d":
                            block["d"] = float(parts[1])
                        block["lines"].append((parts[0], " ".join(parts[1:])))
        self.slot_of = {name: i + 1 for i, name in enumerate(self.materials)}

        xs = [to_engine(*map(float, l.split()[1:4])) for l in self.v]
        self.aabb = (tuple(min(p[i] for p in xs) for i in range(3)),
                     tuple(max(p[i] for p in xs) for i in range(3))) if xs else None

    def collision(self, tree):
        side = tree.resolve(self.path + ".bodysetup")
        if side:
            d = json.loads(tree.read(side).decode("utf-8"))
            return {k: d.get(k, []) for k in ("BoxElems", "SphereElems", "SphylElems")}
        if not self.aabb:
            return {"BoxElems": [], "SphereElems": [], "SphylElems": []}
        (x0, y0, z0), (x1, y1, z1) = self.aabb
        return {"BoxElems": [{
            "Center": {"X": (x0 + x1) / 2, "Y": (y0 + y1) / 2, "Z": (z0 + z1) / 2},
            "Rotation": {"Pitch": 0.0, "Yaw": 0.0, "Roll": 0.0},
            "X": max(x1 - x0, 0.01), "Y": max(y1 - y0, 0.01), "Z": max(z1 - z0, 0.01),
        }], "SphereElems": [], "SphylElems": []}


def mat_blend(tree, entry):
    for key in ("Asset", "Base"):
        p = entry.get(key) if entry else None
        real = tree.resolve(p) if p else None
        if real:
            try:
                if json.loads(tree.read(real).decode("utf-8")).get("BlendMode", "Opaque") != "Opaque":
                    return False
            except ValueError:
                pass
    return True


def world_offset(actor, comp):
    """World translation of `comp` (engine space) when its whole parent chain is translation-only."""
    by_name = {c["Name"]: c for c in actor.get("Components", [])}
    seen, c = set(), comp
    total = [0.0, 0.0, 0.0]
    while c is not None and c["Name"] not in seen:
        seen.add(c["Name"])
        if c.get("ParentActor"):
            return None
        t = translation_only(c.get("Properties", {}).get("Transform"))
        if t is None:
            return None
        total = [a + b for a, b in zip(total, t)]
        c = by_name.get(c.get("Parent") or "")
    return tuple(total)


def shifted_vertices(src, off):
    if not any(off):
        return src.v
    ox, oy, oz = from_engine(*off)
    out = []
    for line in src.v:
        p = line.split()
        x, y, z = float(p[1]) + ox, float(p[2]) + oy, float(p[3]) + oz
        out.append(" ".join(["v", f"{x:.6f}", f"{y:.6f}", f"{z:.6f}"] + p[4:]))
    return out


def shifted_collision(col, off):
    if not any(off):
        return col
    out = {}
    for k, elems in col.items():
        out[k] = []
        for e in elems:
            e = dict(e)
            if "Center" in e:
                c = e["Center"]
                e["Center"] = {"X": c["X"] + off[0], "Y": c["Y"] + off[1], "Z": c["Z"] + off[2]}
            out[k].append(e)
    return out


def merge(tree, scene, prefix, write_file):
    """Rewrite `scene` in place. `write_file(content_path, bytes)` stores generated assets.
    Returns (stats dict, list of source content paths the merged assets still reference)."""
    level = scene["World"]["PersistentLevel"]
    cache = {}
    groups = defaultdict(list)          # key -> [(SourceMesh, overrides)]
    kept_reasons = defaultdict(int)
    remove = {}                         # id(actor) -> set(component names merged)

    for actor in level["Actors"]:
        if not actor["Name"].startswith(prefix) or KEEP_ACTOR.search(actor["Name"]):
            continue
        for comp in actor.get("Components", []):
            if comp.get("Class") != "UStaticMeshComponent":
                continue
            props = comp.get("Properties", {})
            mesh = props.get("StaticMesh")
            reason = None
            if not mesh:
                reason = "no mesh"
            elif props.get("bSimulatePhysics"):
                reason = "physics"
            elif not props.get("bVisible", True) or props.get("bHiddenInGame"):
                reason = "hidden"
            else:
                off = world_offset(actor, comp)
                if off is None:
                    reason = "transform"
            if not reason:
                path = tree.resolve(mesh if mesh.startswith("Content/") else "Content/" + mesh)
                if not path:
                    reason = "missing"
            translucent = False
            if not reason:
                src = cache.get(path) or cache.setdefault(path, SourceMesh(tree, path))
                ovr = comp.get("OverrideMaterials") or []
                for name, _faces in src.sections:
                    slot = src.slot_of.get(name, 0)
                    entry = ovr[slot] if slot < len(ovr) else {}
                    blk = src.materials.get(name)
                    if (not entry and blk and blk["d"] < 1.0) or not mat_blend(tree, entry):
                        translucent = True
                        break
            if reason:
                kept_reasons[reason] += 1
                continue
            (x0, y0, _), (x1, y1, _) = src.aabb
            cell = (int(((x0 + x1) / 2 + off[0]) // CELL), int(((y0 + y1) / 2 + off[1]) // CELL))
            flags = tuple(props.get(k) for k in FLAG_KEYS)
            coll = actor.get("Properties", {}).get("bActorEnableCollision", True)
            # translucent (glass) merges only with translucent, so opaque meshes keep their own sorting
            groups[(cell, flags, coll, translucent)].append((src, comp.get("OverrideMaterials") or [], off))
            remove.setdefault(id(actor), set()).add(comp["Name"])

    # write merged meshes
    refs = set()
    new_actors = []
    sections_after = 0
    for gi, ((cell, flags, coll, translucent), members) in enumerate(sorted(groups.items(), key=lambda kv: str(kv[0]))):
        name = f"Merged_{cell[0]}_{cell[1]}_{gi:03d}" + ("_Glass" if translucent else "")
        obj_path = f"{MERGED_DIR}/{name}.obj"
        mats = OrderedDict()            # material key -> (index, block, override entry)
        faces_by_mat = defaultdict(list)
        v, vt, vn = [], [], []
        boxes = {"BoxElems": [], "SphereElems": [], "SphylElems": []}
        for src, ovr, off in members:
            ov, ot, on = len(v), len(vt), len(vn)
            v += shifted_vertices(src, off)
            vt += src.vt
            vn += src.vn
            col = shifted_collision(src.collision(tree), off)
            for k in boxes:
                boxes[k] += col.get(k, [])
            for mname, faces in src.sections:
                slot = src.slot_of.get(mname, 0)
                entry = ovr[slot] if slot < len(ovr) else {}
                blk = src.materials.get(mname)
                # an override replaces the slot material entirely (MeshComponent.cpp GetMaterial)
                key = json.dumps(["ovr", entry] if entry else ["mtl", blk["lines"] if blk else None],
                                 sort_keys=True)
                if key not in mats:
                    mats[key] = (len(mats) + 1, blk, entry)
                idx = mats[key][0]
                for f in faces:
                    out = []
                    for tok in f:
                        p = tok.split("/")
                        for i, off in enumerate((ov, ot, on)[:len(p)]):
                            if p[i]:
                                p[i] = str(int(p[i]) + off)
                        out.append("/".join(p))
                    faces_by_mat[idx].append(" ".join(out))
        sections_after += len(mats)

        mtl_lines, overrides = [], [{}]
        for key, (idx, blk, entry) in mats.items():
            mtl_lines.append(f"newmtl M{idx}")
            for k, val in (blk["lines"] if blk else []):
                if k.startswith("map_") or k in ("bump", "norm"):
                    refs.add(val)
                    val = posixpath.relpath(val, MERGED_DIR)
                mtl_lines.append(f"{k} {val}")
            overrides.append(entry or {})
            for k in ("Asset", "Base"):
                if entry and entry.get(k):
                    refs.add(entry[k])
        obj = [f"mtllib {name}.mtl", f"o {name}"] + v + vt + vn
        for idx in sorted(faces_by_mat):
            obj.append(f"usemtl M{idx}")
            obj += ["f " + f for f in faces_by_mat[idx]]
        write_file(obj_path, ("\n".join(obj) + "\n").encode("utf-8"))
        write_file(f"{MERGED_DIR}/{name}.mtl", ("\n".join(mtl_lines) + "\n").encode("utf-8"))
        body = {"Properties": {}, "BoneName": "", "PhysicsType": 0, "bOverrideMass": False,
                "MassInKgOverride": 0, "Friction": 0.5, "Restitution": 0.1, **boxes}
        write_file(obj_path + ".bodysetup", json.dumps(body, indent=2).encode("utf-8"))

        comp_props = {
            "StaticMesh": obj_path[len("Content/"):],
            "Transform": {"Location": {"X": 0.0, "Y": 0.0, "Z": 0.0},
                          "Rotation": {"Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0},
                          "Scale": {"X": 1.0, "Y": 1.0, "Z": 1.0}},
            "bAutoActivate": True, "bGenerateOverlapEvents": False, "bHiddenInGame": False,
            "bSimulatePhysics": False, "bUseCCD": False, "bVisible": True,
        }
        comp_props.update({k: val for k, val in zip(FLAG_KEYS, flags) if val is not None})
        new_actors.append({
            "Class": "AStaticMeshActor",
            "Name": f"{prefix}{name}",
            "Components": [
                {"Class": "USceneComponent", "Name": "DefaultSceneRoot", "Parent": "", "ParentActor": "",
                 "Properties": {"Transform": comp_props["Transform"], "bAutoActivate": True,
                                "bHiddenInGame": False, "bVisible": True}},
                {"Class": "UStaticMeshComponent", "Name": "UStaticMeshComponent", "Parent": "DefaultSceneRoot",
                 "ParentActor": "", "OverrideMaterials": overrides, "Properties": comp_props},
            ],
            "Properties": {"FolderPath": "Campus/Detailed/Merged", "ScriptPath": "",
                           "bActorEnableCollision": coll},
        })

    # drop merged components; drop actors left with nothing but scene components
    kept_actors = []
    removed_actors = 0
    for actor in level["Actors"]:
        gone = remove.get(id(actor))
        if gone:
            parent_of = {c["Name"]: c.get("Parent", "") for c in actor["Components"]}
            actor["Components"] = [c for c in actor["Components"] if c["Name"] not in gone]
            for c in actor["Components"]:        # re-attach children of removed components
                while c.get("Parent") in gone:
                    c["Parent"] = parent_of.get(c["Parent"], "")
            if all(c["Class"] == "USceneComponent" for c in actor["Components"]):
                removed_actors += 1
                continue
        kept_actors.append(actor)
    level["Actors"] = kept_actors + new_actors

    stats = {
        "merged_components": sum(len(m) for m in groups.values()),
        "merged_meshes": len(groups),
        "sections_after": sections_after,
        "removed_actors": removed_actors,
        "kept": dict(kept_reasons),
    }
    return stats, sorted(refs)
