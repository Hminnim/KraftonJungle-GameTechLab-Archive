"""Optimize JRPG_JungleCampus.scene high-poly foliage props (Option A + Option B).

Option A: Decimate foliage/bark islands on SM_Campus_Bush, SM_Campus_JungleTree,
          SM_Campus_RealisticTree, and SM_Campus_BeechTree in place while
          preserving all material slots, UVs, normals, and silhouette volume.
          Deletes stale .obj.bin caches so the engine recooks on next load.

Option B: Merge CampusDetail_Prop_* (Bush/Tree/Bench) actors in JRPG_JungleCampus.scene
          into 32m spatial cells under Content/Models/CampusPropsMerged/, baking full
          parent+child Location/Rotation/Scale transforms (exact FTransform/FQuat match)
          and deduplicating OverrideMaterials slots.
"""

import json
import math
import os
import posixpath
from collections import OrderedDict, defaultdict

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CONTENT_DIR = os.path.join(REPO_ROOT, "HitoriProject", "Content")
SCENE_PATH = os.path.join(CONTENT_DIR, "Scenes", "JRPG_JungleCampus.scene")
PROPS_DIR = os.path.join(CONTENT_DIR, "Models", "CampusProps")
MERGED_REL_DIR = "Models/CampusPropsMerged"
MERGED_ABS_DIR = os.path.join(CONTENT_DIR, "Models", "CampusPropsMerged")

CELL_SIZE = 32.0
FLAG_KEYS = (
    "bCastShadow",
    "bReceiveShadow",
    "bBlockComponent",
    "bCastHiddenShadow",
    "TranslucencySortPriority",
    "bReceivesDecals",
)

TARGET_MERGE_MESHES = {
    "Models/CampusProps/SM_Campus_Bush.obj",
    "Models/CampusProps/SM_Campus_JungleTree.obj",
    "Models/CampusProps/SM_Campus_RealisticTree.obj",
    "Models/CampusProps/SM_Campus_BeechTree.obj",
    "Models/CampusProps/SM_Campus_WoodenBench.obj",
}

# Decimation policy per prop OBJ and material name:
#   mode="thin":  spatial-uniform island thinning to keep_ratio, scaling kept islands around their centroid
#   mode="trunk": keep largest islands first until target_ratio of faces is reached (preserves main trunk)
#   mode="keep":  keep 100%
DECIMATE_CONFIG = {
    "SM_Campus_Bush.obj": {
        "Leaf_Mat":    {"mode": "thin",  "keep_ratio": 0.16, "scale": 1.45},
        "Leaf2_Mat":   {"mode": "thin",  "keep_ratio": 0.16, "scale": 1.45},
        "Leaf_v2_Mat": {"mode": "thin",  "keep_ratio": 0.16, "scale": 1.45},
        "Leaf_v3_Mat": {"mode": "thin",  "keep_ratio": 0.16, "scale": 1.45},
        "Leaf_v4_Mat": {"mode": "thin",  "keep_ratio": 0.16, "scale": 1.45},
        "Bark_Mat":    {"mode": "trunk", "keep_ratio": 0.035, "scale": 1.0},
    },
    "SM_Campus_JungleTree.obj": {
        "LEAFS":    {"mode": "thin", "keep_ratio": 0.085, "scale": 1.40},
        "branches": {"mode": "keep"},
        "trunk":    {"mode": "keep"},
    },
    "SM_Campus_RealisticTree.obj": {
        "normal_leaves": {"mode": "thin",  "keep_ratio": 0.22, "scale": 1.35},
        "trunk":         {"mode": "trunk", "keep_ratio": 0.35, "scale": 1.0},
    },
    "SM_Campus_BeechTree.obj": {
        "Beech_Leaf": {"mode": "thin",  "keep_ratio": 0.65, "scale": 1.15},
        "Beech_Bark": {"mode": "trunk", "keep_ratio": 0.45, "scale": 1.0},
    },
}


# ---------------------------------------------------------------------------
# Engine Math (exact match to Source/Runtime/Math/Quat.cpp, Rotator.cpp, Transform.cpp)
# ---------------------------------------------------------------------------

def to_engine(x, y, z):
    return (-z, x, y)


def from_engine(x, y, z):
    return (y, z, -x)


def quat_from_rotator(pitch_deg, yaw_deg, roll_deg):
    pr = math.radians(pitch_deg) * 0.5
    yr = math.radians(yaw_deg) * 0.5
    rr = math.radians(roll_deg) * 0.5
    sp, cp = math.sin(pr), math.cos(pr)
    sy, cy = math.sin(yr), math.cos(yr)
    sr, cr = math.sin(rr), math.cos(rr)
    qx = sr * cp * cy - cr * sp * sy
    qy = cr * sp * cy + sr * cp * sy
    qz = cr * cp * sy - sr * sp * cy
    qw = cr * cp * cy + sr * sp * sy
    return (qx, qy, qz, qw)


def quat_to_matrix3(q):
    x, y, z, w = q
    return [
        [1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + w * z),       2.0 * (x * z - w * y)],
        [2.0 * (x * y - w * z),       1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + w * x)],
        [2.0 * (x * z + w * y),       2.0 * (y * z - w * x),       1.0 - 2.0 * (x * x + y * y)],
    ]


def transform_to_matrix4(t):
    if not t:
        return [
            [1.0, 0.0, 0.0, 0.0],
            [0.0, 1.0, 0.0, 0.0],
            [0.0, 0.0, 1.0, 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ]
    loc = t.get("Location", {})
    rot = t.get("Rotation", {})
    scl = t.get("Scale", {})
    lx, ly, lz = loc.get("X", 0.0), loc.get("Y", 0.0), loc.get("Z", 0.0)
    sx, sy, sz = scl.get("X", 1.0), scl.get("Y", 1.0), scl.get("Z", 1.0)
    r = quat_to_matrix3(quat_from_rotator(rot.get("Pitch", 0.0), rot.get("Yaw", 0.0), rot.get("Roll", 0.0)))
    return [
        [r[0][0] * sx, r[0][1] * sx, r[0][2] * sx, 0.0],
        [r[1][0] * sy, r[1][1] * sy, r[1][2] * sy, 0.0],
        [r[2][0] * sz, r[2][1] * sz, r[2][2] * sz, 0.0],
        [lx,           ly,           lz,           1.0],
    ]


def mat4_mul(a, b):
    out = [[0.0] * 4 for _ in range(4)]
    for i in range(4):
        for j in range(4):
            out[i][j] = (
                a[i][0] * b[0][j]
                + a[i][1] * b[1][j]
                + a[i][2] * b[2][j]
                + a[i][3] * b[3][j]
            )
    return out


def mat4_transform_point(m, p):
    x, y, z = p
    return (
        x * m[0][0] + y * m[1][0] + z * m[2][0] + m[3][0],
        x * m[0][1] + y * m[1][1] + z * m[2][1] + m[3][1],
        x * m[0][2] + y * m[1][2] + z * m[2][2] + m[3][2],
    )


def mat3_det(m):
    return (
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
        - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
        + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    )


def mat3_inv_transpose(m):
    det = mat3_det(m)
    if abs(det) < 1e-12:
        return [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
    inv_det = 1.0 / det
    # Cofactor matrix / det = inverse transpose directly
    c00 = (m[1][1] * m[2][2] - m[1][2] * m[2][1]) * inv_det
    c01 = -(m[1][0] * m[2][2] - m[1][2] * m[2][0]) * inv_det
    c02 = (m[1][0] * m[2][1] - m[1][1] * m[2][0]) * inv_det
    c10 = -(m[0][1] * m[2][2] - m[0][2] * m[2][1]) * inv_det
    c11 = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) * inv_det
    c12 = -(m[0][0] * m[2][1] - m[0][1] * m[2][0]) * inv_det
    c20 = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) * inv_det
    c21 = -(m[0][0] * m[1][2] - m[0][2] * m[1][0]) * inv_det
    c22 = (m[0][0] * m[1][1] - m[0][1] * m[1][0]) * inv_det
    return [[c00, c01, c02], [c10, c11, c12], [c20, c21, c22]]


def mat3_transform_normal(inv_t, n):
    x, y, z = n
    nx = x * inv_t[0][0] + y * inv_t[1][0] + z * inv_t[2][0]
    ny = x * inv_t[0][1] + y * inv_t[1][1] + z * inv_t[2][1]
    nz = x * inv_t[0][2] + y * inv_t[1][2] + z * inv_t[2][2]
    ln = math.sqrt(nx * nx + ny * ny + nz * nz)
    if ln > 1e-8:
        return (nx / ln, ny / ln, nz / ln)
    return (0.0, 0.0, 1.0)


def component_world_matrix(actor, comp):
    by_name = {c["Name"]: c for c in actor.get("Components", [])}
    chain = []
    seen = set()
    cur = comp
    while cur is not None and cur["Name"] not in seen:
        seen.add(cur["Name"])
        if cur.get("ParentActor"):
            return None
        chain.append(cur)
        cur = by_name.get(cur.get("Parent") or "")
    # Row-vector convention: M_world = M_child * M_parent * ... * M_root
    m = transform_to_matrix4(chain[0].get("Properties", {}).get("Transform"))
    for parent in chain[1:]:
        m = mat4_mul(m, transform_to_matrix4(parent.get("Properties", {}).get("Transform")))
    return m


# ---------------------------------------------------------------------------
# OBJ Parsing & Option A Decimation
# ---------------------------------------------------------------------------

def parse_obj(path):
    v = []
    vt = []
    vn = []
    mtllibs = []
    sections = []  # [(mtl_name, [face_tokens])]
    cur_mtl = None
    cur_faces = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for raw in f:
            parts = raw.split()
            if not parts:
                continue
            k = parts[0]
            if k == "v":
                v.append((float(parts[1]), float(parts[2]), float(parts[3])))
            elif k == "vt":
                vt.append(tuple(float(x) for x in parts[1:3]))
            elif k == "vn":
                vn.append((float(parts[1]), float(parts[2]), float(parts[3])))
            elif k == "mtllib":
                mtllibs.extend(parts[1:])
            elif k == "usemtl":
                if cur_faces:
                    sections.append((cur_mtl, cur_faces))
                cur_mtl = parts[1]
                cur_faces = []
            elif k == "f":
                cur_faces.append(parts[1:])
    if cur_faces:
        sections.append((cur_mtl, cur_faces))
    return {"v": v, "vt": vt, "vn": vn, "mtllibs": mtllibs, "sections": sections}


def parse_mtl(mtl_path):
    materials = OrderedDict()
    if not os.path.exists(mtl_path):
        return materials
    lib_dir = os.path.dirname(mtl_path)
    block = None
    with open(mtl_path, "r", encoding="utf-8", errors="replace") as f:
        for raw in f:
            parts = raw.split()
            if not parts:
                continue
            if parts[0] == "newmtl":
                block = {"lines": []}
                materials.setdefault(parts[1], block)
            elif block is not None:
                if parts[0].startswith("map_") or parts[0] in ("bump", "norm"):
                    tex_abs = os.path.normpath(os.path.join(lib_dir, parts[-1]))
                    block["lines"].append((parts[0], tex_abs))
                else:
                    block["lines"].append((parts[0], " ".join(parts[1:])))
    return materials


def extract_islands(faces):
    """Group faces into vertex-connected islands. Returns list of (face_indices, vertex_indices_set)."""
    parent = {}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    face_vidxs = []
    for f in faces:
        vidxs = [int(tok.split("/")[0]) - 1 for tok in f]
        face_vidxs.append(vidxs)
        for vi in vidxs:
            if vi not in parent:
                parent[vi] = vi
        r0 = find(vidxs[0])
        for vi in vidxs[1:]:
            rv = find(vi)
            if rv != r0:
                parent[rv] = r0

    island_faces = defaultdict(list)
    island_verts = defaultdict(set)
    for fi, vidxs in enumerate(face_vidxs):
        root = find(vidxs[0])
        island_faces[root].append(fi)
        island_verts[root].update(vidxs)

    return [(island_faces[r], island_verts[r]) for r in island_faces]


def decimate_prop_obj(filename, policy_map):
    obj_path = os.path.join(PROPS_DIR, filename)
    data = parse_obj(obj_path)
    orig_v = data["v"]
    orig_vt = data["vt"]
    orig_vn = data["vn"]
    orig_face_count = sum(len(fs) for _, fs in data["sections"])

    new_v = []
    new_vt = []
    new_vn = []
    vt_remap = {}
    vn_remap = {}
    new_sections = []

    def map_vt(old_idx):
        if old_idx not in vt_remap:
            vt_remap[old_idx] = len(new_vt) + 1
            new_vt.append(orig_vt[old_idx])
        return vt_remap[old_idx]

    def map_vn(old_idx):
        if old_idx not in vn_remap:
            vn_remap[old_idx] = len(new_vn) + 1
            new_vn.append(orig_vn[old_idx])
        return vn_remap[old_idx]

    for mtl_name, faces in data["sections"]:
        pol = policy_map.get(mtl_name, {"mode": "keep"})
        mode = pol.get("mode", "keep")
        scale = pol.get("scale", 1.0)

        if mode == "keep":
            kept_islands = extract_islands(faces)
            scale = 1.0
        else:
            islands = extract_islands(faces)
            # Compute centroid for each island
            island_info = []
            for f_idxs, v_set in islands:
                cx = sum(orig_v[vi][0] for vi in v_set) / len(v_set)
                cy = sum(orig_v[vi][1] for vi in v_set) / len(v_set)
                cz = sum(orig_v[vi][2] for vi in v_set) / len(v_set)
                island_info.append((len(f_idxs), (cx, cy, cz), f_idxs, v_set))

            target_faces = max(1, int(len(faces) * pol["keep_ratio"]))
            if mode == "trunk":
                # Sort by face count descending so main trunk & thick branches are always preserved
                island_info.sort(key=lambda item: item[0], reverse=True)
                kept_islands = []
                acc = 0
                for fcnt, _c, f_idxs, v_set in island_info:
                    kept_islands.append((f_idxs, v_set))
                    acc += fcnt
                    if acc >= target_faces:
                        break
            else:
                # Spatial-uniform thinning: sort by quantized 3D Morton-like spatial key and pick evenly spaced islands
                xs = [info[1][0] for info in island_info]
                ys = [info[1][1] for info in island_info]
                zs = [info[1][2] for info in island_info]
                min_x, span_x = min(xs), max(max(xs) - min(xs), 1e-4)
                min_y, span_y = min(ys), max(max(ys) - min(ys), 1e-4)
                min_z, span_z = min(zs), max(max(zs) - min(zs), 1e-4)

                def spatial_key(info):
                    cx, cy, cz = info[1]
                    gx = int((cx - min_x) / span_x * 16)
                    gy = int((cy - min_y) / span_y * 16)
                    gz = int((cz - min_z) / span_z * 16)
                    return (gy, gx, gz, round(cx, 3), round(cz, 3))

                island_info.sort(key=spatial_key)
                n = len(island_info)
                keep_n = max(1, int(round(n * pol["keep_ratio"])))
                step = n / keep_n
                kept_islands = []
                for i in range(keep_n):
                    idx = min(n - 1, int(i * step))
                    _, _, f_idxs, v_set = island_info[idx]
                    kept_islands.append((f_idxs, v_set))

        out_faces = []
        # Emit vertices per kept island (allows scaling each foliage island around its centroid cleanly)
        for f_idxs, v_set in kept_islands:
            if scale != 1.0:
                cx = sum(orig_v[vi][0] for vi in v_set) / len(v_set)
                cy = sum(orig_v[vi][1] for vi in v_set) / len(v_set)
                cz = sum(orig_v[vi][2] for vi in v_set) / len(v_set)
            v_local_map = {}
            for vi in sorted(v_set):
                px, py, pz = orig_v[vi]
                if scale != 1.0:
                    px = cx + (px - cx) * scale
                    py = cy + (py - cy) * scale
                    pz = cz + (pz - cz) * scale
                v_local_map[vi] = len(new_v) + 1
                new_v.append((px, py, pz))

            for fi in f_idxs:
                remapped_toks = []
                for tok in faces[fi]:
                    parts = tok.split("/")
                    vi = v_local_map[int(parts[0]) - 1]
                    if len(parts) == 1:
                        remapped_toks.append(str(vi))
                    elif len(parts) == 2:
                        ti = map_vt(int(parts[1]) - 1) if parts[1] else ""
                        remapped_toks.append(f"{vi}/{ti}")
                    else:
                        ti = map_vt(int(parts[1]) - 1) if parts[1] else ""
                        ni = map_vn(int(parts[2]) - 1) if parts[2] else ""
                        remapped_toks.append(f"{vi}/{ti}/{ni}")
                out_faces.append(remapped_toks)

        if out_faces:
            new_sections.append((mtl_name, out_faces))

    # Write decimated OBJ
    lines = []
    if data["mtllibs"]:
        lines.append("mtllib " + " ".join(data["mtllibs"]))
    lines.append(f"o {os.path.splitext(filename)[0]}")
    for px, py, pz in new_v:
        lines.append(f"v {px:.6f} {py:.6f} {pz:.6f}")
    for uv in new_vt:
        lines.append(f"vt {uv[0]:.6f} {uv[1]:.6f}")
    for nx, ny, nz in new_vn:
        lines.append(f"vn {nx:.6f} {ny:.6f} {nz:.6f}")
    for mtl_name, flist in new_sections:
        if mtl_name is not None:
            lines.append(f"usemtl {mtl_name}")
        for f in flist:
            lines.append("f " + " ".join(f))

    with open(obj_path, "w", encoding="utf-8", newline="\n") as out_f:
        out_f.write("\n".join(lines) + "\n")

    # Remove stale .obj.bin cache so the engine recooks
    bin_path = obj_path + ".bin"
    if os.path.exists(bin_path):
        os.remove(bin_path)

    new_face_count = sum(len(fs) for _, fs in new_sections)
    print(
        f"[Option A] {filename}: faces {orig_face_count:,} -> {new_face_count:,} "
        f"({new_face_count / max(orig_face_count, 1) * 100:.1f}%), "
        f"verts {len(orig_v):,} -> {len(new_v):,}"
    )


# ---------------------------------------------------------------------------
# Option B: Spatial Cell Merge of CampusDetail_Prop_* in JRPG_JungleCampus.scene
# ---------------------------------------------------------------------------

def merge_campus_props_in_scene():
    with open(SCENE_PATH, "r", encoding="utf-8") as f:
        scene = json.load(f)

    level = scene["World"]["PersistentLevel"]
    actors = level["Actors"]

    # Cache parsed (already-decimated) source OBJs & MTLs
    obj_cache = {}
    mtl_cache = {}

    def get_source(mesh_rel):
        if mesh_rel not in obj_cache:
            abs_obj = os.path.join(CONTENT_DIR, mesh_rel.replace("/", os.sep))
            parsed = parse_obj(abs_obj)
            abs_mtl = os.path.splitext(abs_obj)[0] + ".mtl"
            mats = parse_mtl(abs_mtl)
            slot_of = {name: i + 1 for i, name in enumerate(mats)}
            obj_cache[mesh_rel] = (parsed, mats, slot_of)
        return obj_cache[mesh_rel]

    groups = defaultdict(list)  # (cell, flags, coll) -> [(mesh_rel, override_mats, world_mat4)]
    remove_actor_ids = set()
    merged_instance_count = 0

    for actor in actors:
        if not actor["Name"].startswith("CampusDetail_"):
            continue
        comps = actor.get("Components", [])
        sm_comps = [
            c for c in comps
            if c.get("Class") == "UStaticMeshComponent"
            and c.get("Properties", {}).get("StaticMesh") in TARGET_MERGE_MESHES
        ]
        if not sm_comps:
            continue
        # Only merge pure prop actors (DefaultSceneRoot + StaticMeshComponent, no collision, visible)
        if len(comps) != 2 or len(sm_comps) != 1:
            continue
        comp = sm_comps[0]
        props = comp.get("Properties", {})
        if props.get("bSimulatePhysics") or not props.get("bVisible", True) or props.get("bHiddenInGame"):
            continue
        if props.get("bBlockComponent") or props.get("bGenerateOverlapEvents"):
            continue

        world_m = component_world_matrix(actor, comp)
        if world_m is None:
            continue

        wx, wy, wz = world_m[3][0], world_m[3][1], world_m[3][2]
        cell = (int(math.floor(wx / CELL_SIZE)), int(math.floor(wy / CELL_SIZE)))
        flags = tuple(props.get(k) for k in FLAG_KEYS)
        coll = actor.get("Properties", {}).get("bActorEnableCollision", True)
        mesh_rel = props["StaticMesh"]
        ovr = comp.get("OverrideMaterials") or []

        groups[(cell, flags, coll)].append((mesh_rel, ovr, world_m))
        remove_actor_ids.add(id(actor))
        merged_instance_count += 1

    os.makedirs(MERGED_ABS_DIR, exist_ok=True)
    # Clean any previous generated files in CampusPropsMerged
    for fn in os.listdir(MERGED_ABS_DIR):
        os.remove(os.path.join(MERGED_ABS_DIR, fn))

    new_actors = []
    total_sections_after = 0
    total_faces_after = 0

    for gi, ((cell, flags, coll), members) in enumerate(sorted(groups.items(), key=lambda kv: str(kv[0]))):
        name = f"MergedProps_{cell[0]}_{cell[1]}_{gi:03d}"
        obj_abs = os.path.join(MERGED_ABS_DIR, name + ".obj")
        mtl_abs = os.path.join(MERGED_ABS_DIR, name + ".mtl")
        obj_rel = f"{MERGED_REL_DIR}/{name}.obj"

        mats = OrderedDict()  # mat_key -> (slot_idx, mtl_block, override_entry)
        faces_by_mat = defaultdict(list)
        out_v = []
        out_vt = []
        out_vn = []

        for mesh_rel, ovr, world_m in members:
            parsed, src_mats, slot_of = get_source(mesh_rel)
            ov, ot, on = len(out_v), len(out_vt), len(out_vn)

            m3 = [
                [world_m[0][0], world_m[0][1], world_m[0][2]],
                [world_m[1][0], world_m[1][1], world_m[1][2]],
                [world_m[2][0], world_m[2][1], world_m[2][2]],
            ]
            flip_winding = mat3_det(m3) < 0.0
            inv_t = mat3_inv_transpose(m3)

            for ox, oy, oz in parsed["v"]:
                ex, ey, ez = to_engine(ox, oy, oz)
                wx, wy, wz = mat4_transform_point(world_m, (ex, ey, ez))
                mx, my, mz = from_engine(wx, wy, wz)
                out_v.append(f"v {mx:.6f} {my:.6f} {mz:.6f}")

            for uv in parsed["vt"]:
                out_vt.append(f"vt {uv[0]:.6f} {uv[1]:.6f}")

            for nx, ny, nz in parsed["vn"]:
                en = to_engine(nx, ny, nz)
                wn = mat3_transform_normal(inv_t, en)
                mn = from_engine(*wn)
                out_vn.append(f"vn {mn[0]:.6f} {mn[1]:.6f} {mn[2]:.6f}")

            for mname, faces in parsed["sections"]:
                slot = slot_of.get(mname, 0)
                entry = ovr[slot] if slot < len(ovr) else {}
                blk = src_mats.get(mname)
                key = json.dumps(["ovr", entry] if entry else ["mtl", blk["lines"] if blk else None], sort_keys=True)
                if key not in mats:
                    mats[key] = (len(mats) + 1, blk, entry)
                idx = mats[key][0]

                for f_toks in faces:
                    toks = list(reversed(f_toks)) if flip_winding else f_toks
                    remapped = []
                    for tok in toks:
                        p = tok.split("/")
                        p[0] = str(int(p[0]) + ov)
                        if len(p) >= 2 and p[1]:
                            p[1] = str(int(p[1]) + ot)
                        if len(p) >= 3 and p[2]:
                            p[2] = str(int(p[2]) + on)
                        remapped.append("/".join(p))
                    faces_by_mat[idx].append(" ".join(remapped))
                    total_faces_after += 1

        total_sections_after += len(mats)

        mtl_lines = []
        overrides = [{}]
        for _key, (idx, blk, entry) in mats.items():
            mtl_lines.append(f"newmtl M{idx}")
            for k, val in (blk["lines"] if blk else []):
                if k.startswith("map_") or k in ("bump", "norm"):
                    rel_tex = os.path.relpath(val, MERGED_ABS_DIR).replace("\\", "/")
                    mtl_lines.append(f"{k} {rel_tex}")
                else:
                    mtl_lines.append(f"{k} {val}")
            overrides.append(entry or {})

        obj_lines = [f"mtllib {name}.mtl", f"o {name}"] + out_v + out_vt + out_vn
        for idx in sorted(faces_by_mat):
            obj_lines.append(f"usemtl M{idx}")
            obj_lines.extend("f " + f for f in faces_by_mat[idx])

        with open(obj_abs, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(obj_lines) + "\n")
        with open(mtl_abs, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(mtl_lines) + "\n")

        identity_tf = {
            "Location": {"X": 0.0, "Y": 0.0, "Z": 0.0},
            "Rotation": {"Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0},
            "Scale": {"X": 1.0, "Y": 1.0, "Z": 1.0},
        }
        comp_props = {
            "StaticMesh": obj_rel,
            "Transform": identity_tf,
            "bAutoActivate": True,
            "bGenerateOverlapEvents": False,
            "bHiddenInGame": False,
            "bSimulatePhysics": False,
            "bUseCCD": False,
            "bVisible": True,
        }
        comp_props.update({k: val for k, val in zip(FLAG_KEYS, flags) if val is not None})

        new_actors.append({
            "Class": "AStaticMeshActor",
            "Name": f"CampusDetail_{name}",
            "Components": [
                {
                    "Class": "USceneComponent",
                    "Name": "DefaultSceneRoot",
                    "Parent": "",
                    "ParentActor": "",
                    "Properties": {
                        "Transform": identity_tf,
                        "bAutoActivate": True,
                        "bHiddenInGame": False,
                        "bVisible": True,
                    },
                },
                {
                    "Class": "UStaticMeshComponent",
                    "Name": "UStaticMeshComponent",
                    "Parent": "DefaultSceneRoot",
                    "ParentActor": "",
                    "OverrideMaterials": overrides,
                    "Properties": comp_props,
                },
            ],
            "Properties": {
                "FolderPath": "Campus/Detailed/MergedProps",
                "ScriptPath": "",
                "bActorEnableCollision": coll,
            },
        })

    kept_actors = [a for a in actors if id(a) not in remove_actor_ids]
    level["Actors"] = kept_actors + new_actors

    with open(SCENE_PATH, "w", encoding="utf-8", newline="\n") as f:
        json.dump(scene, f, indent=2, ensure_ascii=False)

    print(
        f"[Option B] Merged {merged_instance_count} prop actors -> {len(new_actors)} cell actors "
        f"({total_sections_after} material sections, {total_faces_after:,} total faces)"
    )
    print(f"[Scene] Total actors: {len(actors)} -> {len(level['Actors'])}")


def main():
    print("=== Running Option A: Decimate CampusProps OBJs ===")
    for filename, policy_map in DECIMATE_CONFIG.items():
        decimate_prop_obj(filename, policy_map)

    print("\n=== Running Option B: Merge CampusDetail_Prop_* by spatial cell ===")
    merge_campus_props_in_scene()


if __name__ == "__main__":
    main()
