"""STAGE-08: Build the single-world Jungle Campus scene from the survey branch.

Reads `Projects/JungleCampusSurvey/` straight from a git ref (default: the pinned survey
handoff commit `SURVEY_REF`) and writes into `HitoriProject/Content/`:

  * Scenes/JRPG_JungleCampus.scene
      - Primitive campus (Test_C_Campus_Primitive)  -> actors prefixed `CampusPrim_`
      - Detailed campus  (Test_C_Campus_Stage09, lit materials + shadows + wind particle)
                                                     -> actors prefixed `CampusDetail_`
      - Every actor that differs between Stage09 and Final (the raised exterior approach:
        landscape heightmap and its static ground mesh) becomes a pair
        `CampusDetail_<name>_Flat` (Stage09) / `CampusDetail_<name>_Terrain` (Final).
        Exception: a landscape stays one actor `CampusDetail_<name>` with the Stage09 data.
        The engine renders and collides only one ALandscape per level, so the raised
        heightmap/SplatMap are swapped in at Evo stage 9 by `jrpg_evo_campus.lua`
        (`Campus.LandscapeSwaps`, printed below). Only HeightmapPath and Material.SplatMap may differ.
      - Shared actors (sun, sky, player start), an `EvoDirector` and a far `BattleArenaAnchor`.
      - Game loop rig from `Test_B_BattleArena.scene`: `JRPG_GameDirector`, game `Player`,
        title/cutscene/battle cameras, battle slot actors, `FieldVFX`; plus `BGM_*` actors and
        `Prop_VendingMachine`.
    `jrpg_evo_campus.lua` toggles the two sets on the StaticMesh feature (Evo stage 4).
  * Every asset the scene references, traced transitively (scene -> .mat/.obj -> .mtl -> textures),
    copied byte-for-byte at the same relative path. Unreferenced survey files, backups,
    preview scripts and the baked `Unlit_*` stage materials are skipped.

Usage (repo root):
    python Tools/Stage/build_jungle_campus.py [--ref <git-ref>] [--dry-run]

Requires the survey commit locally: `git fetch origin codex/jungle-campus-survey`.

STAGE-13: the game scene now carries the STAGE-11 lookdev (lights, PBR materials, `CampusDetail_Prop_*`
props, `Models/CampusLookdevMerged/` meshes) that this script does not produce. The script refuses to
overwrite a scene with that lookdev unless `--overwrite-lookdev` is given. Edit the scene in the editor instead.
"""

import argparse
import copy
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import merge_campus_render  # noqa: E402

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SURVEY_REF = "ea7d6f83"                             # "Update Jungle Campus scenes and integration handoff"
SRC_ROOT = "Projects/JungleCampusSurvey"          # contains Content/
DST_ROOT = os.path.join(REPO, "HitoriProject")      # contains Content/
SCENE_OUT = "Content/Scenes/JRPG_JungleCampus.scene"

PRIM_PREFIX = "CampusPrim_"
DETAIL_PREFIX = "CampusDetail_"

# Actors dropped from the survey scenes (editor reference cameras, preview drivers, spare starts).
# Terrain_StaticMesh_Alternate is a static-mesh copy of the whole landscape surface. It is saved hidden
# in the survey, but it rendered in PIE anyway and z-fought with the landscape across the exterior.
# The landscape heightmap swap (jrpg_evo_campus.lua) already covers the stage-9 terrain.
DROP_DETAIL = re.compile(r"^(View_.*|CampusStage_.*|Study_Start|Terrain_StaticMesh_Alternate)$")
DROP_PRIM_CLASSES = {"ACameraActor"}
SHARED_RENAME = {"Daylight": "Campus_Daylight", "Sky": "Campus_Sky"}
DROP_DETAIL_CLASSES = {"ACameraActor", "APlayerStart", "ACharacter", "AMyCharacter"}
# Pushable (physics) props removed from the game world: dorm-room study chairs (~490, never reached in play,
# ~1k draw sections because physics props cannot be merged). B1 cafeteria and outdoor chairs stay.
DROP_PHYSICS_FOLDERS = ("Nest Camp/",)
# Paving, walk and crossing meshes sit only 0-30 mm above the survey landscape (some are coplanar),
# and landscape LOD1+ chunks (beyond 64 quads x 0.225 m x LODDistanceScale) move the surface by a
# few cm, so the ground z-fights through the tiles from Evo stage 4. Lower the landscape slightly
# and keep LOD0 out to ~36 m (the field camera rarely sees farther in detail).
LANDSCAPE_Z_OFFSET = -0.04                          # meters, applied to the landscape root
LANDSCAPE_LOD_DISTANCE_SCALE = 2.5                  # survey value 1.2


def is_dropped_physics_prop(actor):
    folder = actor.get("Properties", {}).get("FolderPath", "")
    return (folder.startswith(DROP_PHYSICS_FOLDERS)
            and any(c.get("Properties", {}).get("bSimulatePhysics") for c in actor.get("Components", [])))


# ── git blob access ──────────────────────────────────────────────────────────

class GitTree:
    def __init__(self, ref):
        out = subprocess.run(["git", "-C", REPO, "ls-tree", "-r", ref, "--", SRC_ROOT],
                             capture_output=True, check=True).stdout.decode("utf-8")
        self.blobs = {}
        for line in out.splitlines():
            meta, path = line.split("\t", 1)
            self.blobs[path[len(SRC_ROOT) + 1:]] = meta.split()[2]   # "Content/..." -> sha
        self.lower = {p.lower(): p for p in self.blobs}
        self.proc = subprocess.Popen(["git", "-C", REPO, "cat-file", "--batch"],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def resolve(self, path):
        path = posixpath.normpath(path.replace("\\", "/"))
        if path in self.blobs:
            return path
        return self.lower.get(path.lower())

    def read(self, path):
        self.proc.stdin.write((self.blobs[path] + "\n").encode())
        self.proc.stdin.flush()
        header = self.proc.stdout.readline().split()
        size = int(header[2])
        data = self.proc.stdout.read(size)
        self.proc.stdout.read(1)
        return data


# ── reference tracing ────────────────────────────────────────────────────────

def json_strings(node):
    if isinstance(node, dict):
        for v in node.values():
            yield from json_strings(v)
    elif isinstance(node, list):
        for v in node:
            yield from json_strings(v)
    elif isinstance(node, str):
        yield node


def candidates(s):
    if "/" not in s and "." not in s:
        return []
    s = s.replace("\\", "/")
    return [s] if s.startswith("Content/") else ["Content/" + s, s]


def trace(tree, roots):
    """Return the set of `Content/...` paths reachable from the given JSON documents."""
    found, queue = set(), []
    sidecars = {}
    for other in tree.blobs:
        name_start = other.rfind("/") + 1
        for i in range(name_start, len(other)):
            if other[i] == "." and other[:i] in tree.blobs:
                sidecars.setdefault(other[:i], []).append(other)

    def add(path):
        real = tree.resolve(path)
        if real and real not in found:
            found.add(real)
            queue.append(real)

    for doc in roots:
        for s in json_strings(doc):
            for c in candidates(s):
                add(c)

    while queue:
        path = queue.pop()
        base = posixpath.dirname(path)
        # sidecars written next to an asset (e.g. `Foo.obj.bodysetup`)
        for other in sidecars.get(path, ()):
            found.add(other)
        ext = posixpath.splitext(path)[1].lower()
        if ext == ".mat":
            try:
                doc = json.loads(tree.read(path).decode("utf-8"))
            except ValueError:
                continue
            for s in json_strings(doc):
                for c in candidates(s) + [posixpath.join(base, s)]:
                    add(c)
        elif ext in (".obj", ".mtl"):
            for line in tree.read(path).decode("utf-8", "replace").splitlines():
                parts = line.strip().split()
                if not parts:
                    continue
                if parts[0] == "mtllib" or parts[0].startswith("map_") or parts[0] in ("bump", "norm", "disp"):
                    add(posixpath.join(base, parts[-1]))
    return found


# ── scene assembly ───────────────────────────────────────────────────────────

def load_scene(tree, name):
    return json.loads(tree.read(f"Content/Scenes/{name}.scene").decode("utf-8"))


def actors(scene):
    return scene["World"]["PersistentLevel"]["Actors"]


def set_folder(actor, folder):
    actor.setdefault("Properties", {})["FolderPath"] = folder


def rename(actor, new, renames):
    renames[actor["Name"]] = new
    actor["Name"] = new


def fix_parent_refs(all_actors, renames_by_origin):
    for actor, origin in all_actors:
        table = renames_by_origin[origin]
        for comp in actor.get("Components", []):
            ref = comp.get("ParentActor")
            if ref:
                comp["ParentActor"] = table.get(ref, ref)


# Battle arenas (jrpg_evo_arena.lua) are built around `BattleArenaAnchor`, stepping -Y by 0 / 90 / 180 m.
# Without an anchor they land at (-0.5, -35.8), inside the campus. Campus landscape spans
# X -133..97 m, Y -68..105 m, so the anchor sits far south, out of sight from the field.
ARENA_ANCHOR = (-0.5, -1500.0, 0.0)


def arena_anchor():
    x, y, z = ARENA_ANCHOR
    return {
        "Class": "AActor",
        "Name": "BattleArenaAnchor",
        "Components": [{
            "Class": "USceneComponent", "Name": "DefaultSceneRoot", "Parent": "", "ParentActor": "",
            "Properties": {
                "Transform": {"Location": {"X": x, "Y": y, "Z": z},
                              "Rotation": {"Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0},
                              "Scale": {"X": 1.0, "Y": 1.0, "Z": 1.0}},
                "bAutoActivate": True, "bHiddenInGame": False, "bVisible": True,
            },
        }],
        "Properties": {"FolderPath": "System", "ScriptPath": "", "bActorEnableCollision": True},
    }


# Game loop rig copied from the project's own playable arena scene (not the survey):
# jrpg_main.lua looks these actors up by name (title/cutscene/battle cameras, battle slots, VFX)
# and `Player` is the game hero (jrpg_player_anim.lua). Field content (NPC_*, Enemy_*, Prop_* of
# the prototype village) is level design and is not copied.
RIG_SCENE = os.path.join(DST_ROOT, "Content", "Scenes", "Test_B_BattleArena.scene")
RIG_ACTORS = ("JRPG_GameDirector", "Player", "TitleCamera", "CutsceneCamera", "BattleCamera", "FieldVFX")
# Battle slot actors sit at the arena; jrpg_battle.lua re-centres them on BattleArenaAnchor at battle start,
# they are moved there up front so the editor layout matches.
RIG_BATTLE_ACTORS = ("BattleHero_1", "BattleHero_2", "BattleHero_3", "BattleEnemy", "BattleEnemy_2",
                     "BattleEnemy_3", "BattleSummon", "BattleTurnMarker", "BattleTurnLight",
                     "Light_BattleHero", "Light_BattleEnemy")
RIG_ARENA_ORIGIN = (-0.5, -35.8, 0.0)              # jrpg_evo_arena.lua Arena.DEFAULT_ORIGIN

# BGM actors read by jrpg_fx.lua (FX.BGM). One AudioComponent each, not auto-played, looping.
BGM_ACTORS = {"BGM_Field": "BGM_Field.wav", "BGM_Battle": "BGM_Battle.wav",
              "BGM_Boss": "BGM_Boss.wav", "BGM_Ending": "BGM_Ending.wav"}
BGM_VOLUME = 0.22                                    # JRPG_Prototype director BGM volume

# Jungle signature drink vending machine: [E] heals the whole party (jrpg_field.lua VENDING).
# Placeholder spot next to the campus player start; move it here and rebuild.
VENDING_LOCATION = (-58.5, 11.5, 0.49)               # ground Z under Campus_PlayerStart


def root_components(actor):
    return [c for c in actor.get("Components", [])
            if not c.get("Parent") and not c.get("ParentActor")
            and "Location" in c.get("Properties", {}).get("Transform", {})]


def move_actor(actor, to=None, delta=None):
    for c in root_components(actor):
        loc = c["Properties"]["Transform"]["Location"]
        if to is not None:
            loc["X"], loc["Y"], loc["Z"] = to
        else:
            loc["X"] += delta[0]; loc["Y"] += delta[1]; loc["Z"] += delta[2]


def scene_root():
    return {
        "Class": "USceneComponent", "Name": "DefaultSceneRoot", "Parent": "", "ParentActor": "",
        "Properties": {
            "Transform": {"Location": {"X": 0.0, "Y": 0.0, "Z": 0.0},
                          "Rotation": {"Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0},
                          "Scale": {"X": 1.0, "Y": 1.0, "Z": 1.0}},
            "bAutoActivate": True, "bHiddenInGame": False, "bVisible": True,
        },
    }


def game_rig(player_start):
    with open(RIG_SCENE, encoding="utf-8") as f:
        src = {a["Name"]: a for a in json.load(f)["World"]["PersistentLevel"]["Actors"]}
    out = []
    delta = tuple(a - b for a, b in zip(ARENA_ANCHOR, RIG_ARENA_ORIGIN))
    for name in RIG_ACTORS + RIG_BATTLE_ACTORS:
        if name not in src:
            sys.exit(f"rig actor {name} missing from {RIG_SCENE}")
        a = copy.deepcopy(src[name])
        if name == "Player":
            move_actor(a, to=player_start)
        elif name == "FieldVFX":
            x, y, z = VENDING_LOCATION
            move_actor(a, to=(x, y, z + 1.6))
        elif name in RIG_BATTLE_ACTORS:
            move_actor(a, delta=delta)
        out.append(a)

    audio_template = next(c for c in src["JRPG_GameDirector"]["Components"] if c["Class"] == "UAudioComponent")
    for name, wav in BGM_ACTORS.items():
        audio = copy.deepcopy(audio_template)
        audio["Name"] = "AudioComponent"
        audio["Properties"].update({"SoundPath": "Content/Sounds/BGM/" + wav, "VolumeMultiplier": BGM_VOLUME,
                                    "bAutoActivate": False, "bLooping": True})
        out.append({"Class": "AActor", "Name": name, "Components": [scene_root(), audio],
                    "Properties": {"FolderPath": "Audio", "ScriptPath": "", "bActorEnableCollision": True}})

    vending = copy.deepcopy(src["Prop_HealFountain"])
    vending["Name"] = "Prop_VendingMachine"
    vending["Properties"]["FolderPath"] = "World/Interactive"
    x, y, z = VENDING_LOCATION
    for c in vending["Components"]:
        t = c["Properties"].get("Transform", {})
        if c["Class"] == "USceneComponent":
            t["Location"] = {"X": x, "Y": y, "Z": z + 0.95}
            t["Scale"] = {"X": 0.8, "Y": 1.1, "Z": 1.9}
        elif c["Class"] == "UStaticMeshComponent":
            c["Properties"]["StaticMesh"] = "Cube"
            for v in c["OverrideMaterials"][0]["Overrides"]["VectorParameterValues"]:
                if v["Name"] == "BaseColor":
                    v["Value"] = {"W": 1.0, "X": 0.86, "Y": 0.16, "Z": 0.18}   # red drink machine
    out.append(vending)
    return out


# Actors placed by hand in the editor survive a rebuild: stage encounters `Enc_<encounter id>`
# (jrpg_field.lua, STAGE-09), gates and hidden paths `StageNN_*` (jrpg_field_gates.lua, STAGE-10)
# and anything under the outliner folder `Stages`.
def lower_landscape(actor):
    """Apply LANDSCAPE_Z_OFFSET to the landscape root and widen its LOD0 range (see the constants)."""
    root = next(c for c in actor["Components"] if not c.get("Parent"))
    loc = root["Properties"]["Transform"]["Location"]
    loc["Z"] = round(loc.get("Z", 0.0) + LANDSCAPE_Z_OFFSET, 4)
    actor["Properties"]["LODDistanceScale"] = LANDSCAPE_LOD_DISTANCE_SCALE


HAND_PLACED_NAME = re.compile(r"^(Enc_|Stage\d\d_)")


def is_hand_placed(actor):
    folder = actor.get("Properties", {}).get("FolderPath", "")
    return bool(HAND_PLACED_NAME.match(actor["Name"])) or folder == "Stages" or folder.startswith("Stages/")


def carry_hand_placed(scene):
    path = os.path.join(DST_ROOT, *SCENE_OUT.split("/"))
    if not os.path.exists(path):
        return 0
    with open(path, encoding="utf-8") as f:
        old = json.load(f)
    level = scene["World"]["PersistentLevel"]
    taken = {a["Name"] for a in level["Actors"]}
    kept = 0
    for a in old["World"]["PersistentLevel"]["Actors"]:
        if is_hand_placed(a):
            if a["Name"] in taken:
                sys.exit(f"hand-placed actor {a['Name']} collides with a generated actor")
            level["Actors"].append(a)
            taken.add(a["Name"])
            kept += 1
    return kept


def evo_director():
    return {
        "Class": "AActor",
        "Name": "EvoDirector",
        "Components": [{
            "Class": "USceneComponent", "Name": "DefaultSceneRoot", "Parent": "", "ParentActor": "",
            "Properties": {
                "Transform": {"Location": {"X": 0.0, "Y": 0.0, "Z": 0.0},
                              "Rotation": {"Pitch": 0.0, "Roll": 0.0, "Yaw": 0.0},
                              "Scale": {"X": 1.0, "Y": 1.0, "Z": 1.0}},
                "bAutoActivate": True, "bHiddenInGame": False, "bVisible": True,
            },
        }],
        "Properties": {"FolderPath": "System", "ScriptPath": "Content/Scripts/jrpg_evolution_director.lua",
                       "bActorEnableCollision": True},
    }


def build_scene(tree):
    prim = load_scene(tree, "Test_C_Campus_Primitive")
    detail = load_scene(tree, "Test_C_Campus_Stage09")
    final = load_scene(tree, "Test_C_Campus_Final")

    out_actors = []          # (actor, origin)
    renames = {"prim": {}, "detail": {}, "rig": {}}

    # Primitive campus
    for a in actors(prim):
        if a["Class"] in DROP_PRIM_CLASSES:
            continue
        a = copy.deepcopy(a)
        folder = a.get("Properties", {}).get("FolderPath", "")
        if a["Class"] == "APlayerStart":
            rename(a, "Campus_PlayerStart", renames["prim"])
            set_folder(a, "System")
        else:
            rename(a, PRIM_PREFIX + a["Name"], renames["prim"])
            set_folder(a, "Campus/Primitive" + ("/" + folder if folder else ""))
        out_actors.append((a, "prim"))

    # Detailed campus (Stage09 = lit materials, shadows on, wind, unraised approach).
    # Actors that Final changes (raised approach) become _Flat (Stage09) / _Terrain (Final) pairs.
    final_by_name = {a["Name"]: a for a in actors(final)}
    canon = lambda a: json.dumps(a, sort_keys=True)
    pairs = []
    swaps = []               # landscapes: one actor, raised data swapped in at runtime
    for a in actors(detail):
        name = a["Name"]
        if DROP_DETAIL.match(name) or a["Class"] in DROP_DETAIL_CLASSES or is_dropped_physics_prop(a):
            continue
        a = copy.deepcopy(a)
        folder = a.get("Properties", {}).get("FolderPath", "")
        other = final_by_name.get(name)
        if name in SHARED_RENAME:
            rename(a, SHARED_RENAME[name], renames["detail"])
            set_folder(a, "Lighting")
        elif other is not None and canon(other) != canon(a) and a["Class"] == "ALandscape":
            check = copy.deepcopy(other)
            check["Properties"]["HeightmapPath"] = a["Properties"]["HeightmapPath"]
            check["Properties"]["Material"]["SplatMap"] = a["Properties"]["Material"]["SplatMap"]
            if canon(check) != canon(a):
                sys.exit(f"landscape {name}: Final differs beyond HeightmapPath/SplatMap")
            rename(a, DETAIL_PREFIX + name, renames["detail"])
            set_folder(a, "Campus/Detailed/Approach")
            lower_landscape(a)
            swaps.append({
                "Actor": a["Name"],
                "Flat": {"Heightmap": a["Properties"]["HeightmapPath"],
                         "SplatMap": a["Properties"]["Material"]["SplatMap"]},
                "Terrain": {"Heightmap": other["Properties"]["HeightmapPath"],
                            "SplatMap": other["Properties"]["Material"]["SplatMap"]},
            })
        elif other is not None and canon(other) != canon(a):
            pairs.append(name)
            rename(a, f"{DETAIL_PREFIX}{name}_Flat", renames["detail"])
            set_folder(a, "Campus/Detailed/Approach")
            raised = copy.deepcopy(other)
            raised["Name"] = f"{DETAIL_PREFIX}{name}_Terrain"
            set_folder(raised, "Campus/Detailed/Approach")
            out_actors.append((raised, "detail"))
        else:
            rename(a, DETAIL_PREFIX + name, renames["detail"])
            set_folder(a, "Campus/Detailed" + ("/" + folder if folder else ""))
        out_actors.append((a, "detail"))

    print(f"flat/terrain pairs (Stage09 vs Final): {pairs}")
    for sw in swaps:
        print(f"landscape swap (copy into Campus.LandscapeSwaps): {json.dumps(sw)}")
    out_actors.append((evo_director(), "detail"))
    out_actors.append((arena_anchor(), "detail"))
    start = next(a for a, _ in out_actors if a["Name"] == "Campus_PlayerStart")
    start_loc = next(c["Properties"]["Transform"]["Location"] for c in start["Components"]
                     if c["Class"] == "UCapsuleComponent")
    for a in game_rig((start_loc["X"], start_loc["Y"], start_loc["Z"])):
        out_actors.append((a, "rig"))
    fix_parent_refs(out_actors, renames)

    names = [a["Name"] for a, _ in out_actors]
    dupes = {n for n in names if names.count(n) > 1}
    if dupes:
        sys.exit(f"duplicate actor names: {sorted(dupes)[:10]}")

    scene = {"Version": detail["Version"], "World": copy.deepcopy(detail["World"])}
    scene["World"]["PersistentLevel"]["Actors"] = [a for a, _ in out_actors]
    scene["World"]["PersistentLevel"].setdefault("Properties", {})["EditorFolders"] = ""
    return scene, swaps


# ── main ─────────────────────────────────────────────────────────────────────

GENERATED_DIRS = ("Content/Models/CampusSurvey", merge_campus_render.MERGED_DIR)


def reset_generated_dirs():
    """Empty the folders this script owns, so a rebuild never leaves stale meshes behind."""
    for rel in GENERATED_DIRS:
        # Committed output is fine to regenerate (git shows only real differences afterwards);
        # uncommitted edits by hand would be lost, so stop on those. Ignored *.obj.bin caches are rebuilt by the engine.
        dirty = subprocess.run(["git", "-C", REPO, "status", "--porcelain", "--", f"HitoriProject/{rel}"],
                               capture_output=True, check=True).stdout.strip()
        if dirty:
            sys.exit(f"HitoriProject/{rel} has uncommitted changes; commit or revert them before rebuilding")
        path = os.path.join(DST_ROOT, *rel.split("/"))
        if os.path.isdir(path):
            shutil.rmtree(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", default=SURVEY_REF)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--no-merge", action="store_true", help="keep every survey component as-is")
    ap.add_argument("--overwrite-lookdev", action="store_true",
                    help="rebuild even though the current scene has the STAGE-11 lookdev (it is lost)")
    args = ap.parse_args()

    current = os.path.join(DST_ROOT, *SCENE_OUT.split("/"))
    if not args.dry_run and not args.overwrite_lookdev and os.path.exists(current):
        with open(current, encoding="utf-8") as f:
            if "CampusDetail_Prop_" in f.read():
                sys.exit(f"{SCENE_OUT} has the STAGE-11 lookdev, which this script would discard. "
                         "Edit the scene in the editor, or pass --overwrite-lookdev.")

    tree = GitTree(args.ref)
    scene, swaps = build_scene(tree)

    generated = {}
    extra_refs = []
    if not args.no_merge:
        stats, extra_refs = merge_campus_render.merge(
            tree, scene, DETAIL_PREFIX, lambda p, data: generated.__setitem__(p, data))
        print(f"merge: {stats}")
    assets = sorted(trace(tree, [scene, extra_refs, swaps]))   # swaps: raised heightmap/SplatMap
    print(f"hand-placed actors kept: {carry_hand_placed(scene)}")

    if not args.dry_run:
        reset_generated_dirs()
        for path, data in generated.items():
            dst = os.path.join(DST_ROOT, *path.split("/"))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as f:
                f.write(data)
        print(f"generated: {len(generated)} files ({sum(map(len, generated.values())) / 2**20:.1f} MB)")

    copied = same = 0
    total_new = 0
    for path in assets:
        dst = os.path.join(DST_ROOT, *path.split("/"))
        data = tree.read(path)
        if os.path.exists(dst):
            # never overwrite existing project assets; checkouts may differ only in line endings
            with open(dst, "rb") as f:
                if f.read().replace(b"\r\n", b"\n") != data.replace(b"\r\n", b"\n"):
                    print(f"  kept existing (differs from survey): {path}")
            same += 1
            continue
        copied += 1
        total_new += len(data)
        if not args.dry_run:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as f:
                f.write(data)

    acts = actors(scene)
    prim = sum(a["Name"].startswith(PRIM_PREFIX) for a in acts)
    det = sum(a["Name"].startswith(DETAIL_PREFIX) for a in acts)
    print(f"actors: {len(acts)} (prim {prim}, detail {det}, shared {len(acts) - prim - det})")
    print(f"assets referenced: {len(assets)}  copied: {copied} ({total_new / 2**20:.1f} MB)  unchanged: {same}")

    if not args.dry_run:
        out = os.path.join(DST_ROOT, *SCENE_OUT.split("/"))
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            json.dump(scene, f, ensure_ascii=False, indent=2)
        print(f"scene: {SCENE_OUT} ({os.path.getsize(out) / 2**20:.1f} MB)")


if __name__ == "__main__":
    main()
