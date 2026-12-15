"""Budowa postaci zbrojnego (ok. 1410) z otwartej bazy MakeHuman (CC0).

Skrypt czyta wyłącznie pliki danych MakeHuman/MPFB (siatka bazowa, targety,
szkielet "game_engine", wagi skórowania), składa w Blenderze ciało, strój
z epoki i uzbrojenie, nagrywa animacje i eksportuje plik .glb do gry.

Uruchomienie (Blender jako moduł Pythona, pakiet "bpy"):
    python tools/build_character.py <katalog_danych_mpfb> <plik_wyjściowy.glb>
"""
import gzip
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

DATA = sys.argv[1]
OUT = sys.argv[2]
SCALE = 0.1  # jednostki MakeHuman to decymetry
MOCAP = sys.argv[3] if len(sys.argv) > 3 else ""
# wariant hełmu: "kapalin" (gracz, zaciężny Gdańska) albo "salada" (najemnik zakonu)
HELM = sys.argv[4] if len(sys.argv) > 4 else "kapalin"


# --- wczytanie danych -----------------------------------------------------

def load_obj(path):
    verts, faces, groups = [], [], {}
    group = None
    with open(path) as f:
        for line in f:
            if line.startswith("v "):
                x, y, z = map(float, line.split()[1:4])
                verts.append([x, y, z])
            elif line.startswith("g "):
                group = line.split()[1]
            elif line.startswith("f "):
                idx = [int(p.split("/")[0]) - 1 for p in line.split()[1:]]
                faces.append(idx)
                groups.setdefault(group, []).append(len(faces) - 1)
    return verts, faces, groups


def load_uvs(path):
    uvs, face_uvs = [], []
    with open(path) as f:
        for line in f:
            if line.startswith("vt "):
                uvs.append(tuple(map(float, line.split()[1:3])))
            elif line.startswith("f "):
                parts = line.split()[1:]
                face_uvs.append([int(p.split("/")[1]) - 1 if "/" in p and p.split("/")[1] else None for p in parts])
    return uvs, face_uvs


def apply_target(verts, name, weight):
    path = os.path.join(DATA, "targets", name)
    with gzip.open(path, "rt") as f:
        for line in f:
            p = line.split()
            if len(p) == 4:
                i = int(p[0])
                verts[i][0] += float(p[1]) * weight
                verts[i][1] += float(p[2]) * weight
                verts[i][2] += float(p[3]) * weight


verts, faces, groups = load_obj(os.path.join(DATA, "3dobjs", "base.obj"))
uvs, face_uvs = load_uvs(os.path.join(DATA, "3dobjs", "base.obj"))

# mężczyzna ok. 25 lat, krępy, wyrobiony fizycznie (praca w polu, służba zbrojna)
apply_target(verts, "macrodetails/caucasian-male-young.target.gz", 1.0)
apply_target(verts, "macrodetails/universal-male-young-averagemuscle-averageweight.target.gz", 0.6)
apply_target(verts, "macrodetails/universal-male-young-maxmuscle-averageweight.target.gz", 0.4)


def to_blender(v):
    # MakeHuman: Y w górę, Z do przodu; Blender: Z w górę, -Y do przodu
    return Vector((v[0] * SCALE, -v[2] * SCALE, v[1] * SCALE))


bverts = [to_blender(v) for v in verts]


def group_center(name):
    idx = {i for fi in groups[name] for i in faces[fi]}
    c = Vector()
    for i in idx:
        c += bverts[i]
    return c / len(idx)


def joint_pos(spec):
    s = spec["strategy"]
    if s == "CUBE":
        return group_center(spec["cube_name"])
    if s in ("MEAN", "VERTEX"):
        ids = spec.get("vertex_indices") or [spec["vertex_index"]]
        c = Vector()
        for i in ids:
            c += bverts[i]
        return c / len(ids)
    return Vector(spec["default_position"])


# --- ciało ---------------------------------------------------------------------

def build_mesh(name, face_ids, offset=0.0, normals=None):
    used = sorted({i for fi in face_ids for i in faces[fi]})
    remap = {old: new for new, old in enumerate(used)}
    co = [bverts[i] + (normals[i] * offset if normals else Vector()) for i in used]
    fs = [[remap[i] for i in faces[fi]] for fi in face_ids]
    me = bpy.data.meshes.new(name)
    me.from_pydata(co, [], fs)
    me.update()
    uv_layer = me.uv_layers.new(name="UVMap")
    for poly, fi in zip(me.polygons, face_ids):
        for li, uvi in zip(poly.loop_indices, face_uvs[fi]):
            if uvi is not None:
                uv_layer.data[li].uv = uvs[uvi]
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob, used


bpy.ops.wm.read_factory_settings(use_empty=True)

# normalne wierzchołków ciała, do "nadmuchania" ubrań nad skórą
tmp, _ = build_mesh("tmp", groups["body"])
vnorm = {}
for v_new, v_old in zip(tmp.data.vertices, sorted({i for fi in groups["body"] for i in faces[fi]})):
    vnorm[v_old] = v_new.normal.copy()
bpy.data.objects.remove(tmp)
normals = [vnorm.get(i, Vector((0, 0, 1))) for i in range(len(bverts))]

body, body_ids = build_mesh("Body", groups["body"])


# --- szkielet ------------------------------------------------------------------

rig = json.load(open(os.path.join(DATA, "rigs", "standard", "rig.game_engine.json")))
weights = json.load(open(os.path.join(DATA, "rigs", "standard", "weights.game_engine.json")))["weights"]

arm_data = bpy.data.armatures.new("Skeleton")
arm = bpy.data.objects.new("Skeleton", arm_data)
bpy.context.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="EDIT")
for name, spec in rig.items():
    b = arm_data.edit_bones.new(name)
    b.head = joint_pos(spec["head"])
    b.tail = joint_pos(spec["tail"])
    if (b.tail - b.head).length < 1e-4:
        b.tail = b.head + Vector((0, 0, 0.05))
    b.roll = spec.get("roll", 0.0)
for name, spec in rig.items():
    if spec["parent"]:
        arm_data.edit_bones[name].parent = arm_data.edit_bones[spec["parent"]]
        arm_data.edit_bones[name].use_connect = spec.get("use_connect", False)
bpy.ops.object.mode_set(mode="OBJECT")


def skin(ob, used):
    remap = {old: new for new, old in enumerate(used)}
    for bone, pairs in weights.items():
        vg = ob.vertex_groups.new(name=bone)
        for vi, w in pairs:
            if vi in remap:
                vg.add([remap[vi]], w, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    ob.parent = arm


skin(body, body_ids)


def select_only(ob):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


# --- strój z epoki -------------------------------------------------------------

weight_index = {}
for bone, pairs in weights.items():
    for vi, w in pairs:
        weight_index.setdefault(vi, {})[bone] = w


def region(bones, zmin=-9.0, zmax=9.0, thresh=0.35):
    """Ściany ciała, których wierzchołki należą głównie do danych kości."""
    sel = []
    for fi in groups["body"]:
        ok = True
        for vi in faces[fi]:
            ws = weight_index.get(vi, {})
            if sum(ws.get(b, 0.0) for b in bones) < thresh or not (zmin <= bverts[vi].z <= zmax):
                ok = False
                break
        if ok:
            sel.append(fi)
    return sel


ground = joint_pos(rig["Root"]["head"]).z
knee = joint_pos(rig["calf_l"]["head"]).z
ankle = joint_pos(rig["foot_l"]["head"]).z
torso_bones = ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01",
               "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "thigh_l", "thigh_r"]
wrist = joint_pos(rig["hand_l"]["head"])
mid_thigh = knee + 0.09

# przeszywanica (pikowany kaftan) od szyi do połowy uda, z rękawami do nadgarstka
gamb_faces = [fi for fi in region(torso_bones, zmin=mid_thigh)
              if not any(weight_index.get(vi, {}).get("neck_01", 0) > 0.5 for vi in faces[fi])]
gambeson, gu = build_mesh("Gambeson", gamb_faces, offset=0.034, normals=normals)
# wygładzenie: kaftan nie oblepia mięśni, poniżej pasa poły lekko się rozchodzą
waist = joint_pos(rig["pelvis"]["head"]).z + 0.06
for v in gambeson.data.vertices:
    if v.co.z < waist:
        d = waist - v.co.z
        out = Vector((v.co.x, v.co.y + 0.02, 0))
        if out.length > 1e-4:
            v.co += out.normalized() * d * 0.22
bpy.context.view_layer.objects.active = gambeson
sm = gambeson.modifiers.new("Smooth", "SMOOTH")
sm.factor = 0.9
sm.iterations = 12
for o in bpy.context.view_layer.objects:
    o.select_set(o == gambeson)
bpy.ops.object.modifier_apply(modifier="Smooth")
skin(gambeson, gu)
# brygantyna: kaftan z żelaznych płytek nitowanych pod suknem, na tułowiu bez rękawów,
# od bioder do podstawy szyi (typowa dla piechoty zaciężnej ok. 1460)
brig_bones = ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"]
brig_faces = [fi for fi in region(brig_bones, zmin=waist - 0.11, thresh=0.5)
              if not any(weight_index.get(vi, {}).get("neck_01", 0) > 0.25 for vi in faces[fi])]
brig, bu = build_mesh("Brigandine", brig_faces, offset=0.052, normals=normals)
for v in brig.data.vertices:
    # sztywna, beczkowata sylwetka: spłaszczamy wcięcie w talii
    if v.co.z < waist + 0.15:
        out = Vector((v.co.x, v.co.y + 0.02, 0))
        if out.length > 1e-4:
            v.co += out.normalized() * 0.012
select_only(brig)
sm = brig.modifiers.new("Smooth", "SMOOTH")
sm.factor = 0.9
sm.iterations = 16
bpy.ops.object.modifier_apply(modifier="Smooth")
skin(brig, bu)
# nogawice (wełniane, obcisłe) od pasa do kostek
hose, hu = build_mesh("Hose", region(["pelvis", "thigh_l", "thigh_r", "calf_l", "calf_r"], zmax=joint_pos(rig["pelvis"]["head"]).z + 0.05), offset=0.006, normals=normals)
skin(hose, hu)
# trzewiki ze skóry
shoes, su = build_mesh("Shoes", region(["foot_l", "foot_r", "ball_l", "ball_r", "calf_l", "calf_r"], zmax=ankle + 0.07, thresh=0.3), offset=0.012, normals=normals)
skin(shoes, su)
# włosy (czapka włosów z pomocniczej siatki) i oczy
eye_z = group_center("joint-l-eye").z
head_y = joint_pos(rig["head"]["head"]).y
hair_faces = [fi for fi in groups["helper-hair"]
              if all(bverts[i].z > eye_z + 0.035 or (bverts[i].y > head_y + 0.02 and bverts[i].z > eye_z - 0.06) for i in faces[fi])]
hair, hau = build_mesh("Hair", hair_faces, offset=0.002, normals=normals)
skin(hair, hau)
eyes_faces = groups["helper-l-eye"] + groups["helper-r-eye"]
eyes, eu = build_mesh("Eyes", eyes_faces)
skin(eyes, eu)


# --- uzbrojenie: kapalin i sulica ---------------------------------------------

head_top = max(v.z for v in (bverts[i] for i in hau))
head_c = group_center("joint-head-2") if "joint-head-2" in groups else joint_pos(rig["head"]["tail"])


def attach(ob, bone):
    """Sztywne przypięcie do kości przez wagi skórowania (pewniejsze w glTF niż rodzic-kość)."""
    select_only(ob)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    vg = ob.vertex_groups.new(name=bone)
    vg.add([v.index for v in ob.data.vertices], 1.0, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    ob.parent = arm


def _kapalin():
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=0.118, location=(head_c.x, head_c.y, head_top - 0.075))
    dome = bpy.context.active_object
    dome.scale.z = 1.08
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for v in dome.data.vertices:
        v.select = v.co.z < -0.005
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.delete(type="VERT")
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.mesh.primitive_cone_add(vertices=32, radius1=0.25, radius2=0.12, depth=0.06, location=(head_c.x, head_c.y, head_top - 0.105))
    brim = bpy.context.active_object
    for o in (dome, brim):
        o.select_set(True)
    bpy.context.view_layer.objects.active = dome
    bpy.ops.object.join()
    helmet = bpy.context.active_object
    helmet.name = "Kapalin"
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = helmet.modifiers.new("Solid", "SOLIDIFY")
    mod.thickness = 0.006
    bpy.ops.object.modifier_apply(modifier="Solid")
    bpy.ops.object.shade_smooth()
    return helmet


def build_salada():
    # salada (Schaller) piechoty, ok. 1460: głęboka kopuła z długim ogonem chroniącym kark,
    # z przodu otwarta do linii brwi
    bpy.ops.mesh.primitive_uv_sphere_add(segments=28, ring_count=16, radius=0.122, location=(head_c.x, head_c.y, head_top - 0.08))
    h = bpy.context.active_object
    h.scale.z = 1.05
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for v in h.data.vertices:
        back = max(0.0, v.co.y) / 0.122  # tył głowy to +Y
        # dolna krawędź: z przodu na wysokości brwi, z tyłu nisko nad karkiem
        v.select = v.co.z < -0.02 - 0.09 * back ** 1.5
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.delete(type="VERT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for v in h.data.vertices:
        back = max(0.0, v.co.y) / 0.122
        if v.co.z < 0.0:
            # ogon odchyla się od karku w tył i na boki
            t = -v.co.z / 0.11
            v.co.y += 0.07 * t * t * back
            v.co.x *= 1.0 + 0.25 * t * back
    h.name = "Salada"
    mod = h.modifiers.new("Solid", "SOLIDIFY")
    mod.thickness = 0.006
    select_only(h)
    bpy.ops.object.modifier_apply(modifier="Solid")
    bpy.ops.object.shade_smooth()
    return h


helmet = build_salada() if HELM == "salada" else _kapalin()
attach(helmet, "head")

# --- materiały (właściwe ustawienia nadaje gra, tu tylko nazwy i kolory bazowe) ---

def mat(name, color, rough=0.8, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


for ob, m in [(body, mat("Skin", (0.62, 0.45, 0.36), 0.55)), (gambeson, mat("Gambeson", (0.42, 0.38, 0.3), 0.95)),
              (brig, mat("Brigandine", (0.35, 0.1, 0.08), 0.8)),
              (hose, mat("Hose", (0.24, 0.2, 0.16), 0.95)), (shoes, mat("Leather", (0.2, 0.13, 0.08), 0.7)),
              (hair, mat("Hair", (0.12, 0.08, 0.05), 0.85)), (eyes, mat("Eyes", (0.9, 0.88, 0.85), 0.3)),
              (helmet, mat("Iron", (0.5, 0.5, 0.52), 0.45, 0.9))]:
    ob.data.materials.append(m)


# --- animacje --------------------------------------------------------------------
# Obroty zadajemy w przestrzeni szkieletu (Z w górę, postać patrzy w -Y),
# a funkcja rot() przelicza je na lokalne osie kości, niezależnie od ich ułożenia.

bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="POSE")
pose = arm.pose.bones
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def rot(bone, axis, deg):
    rest = arm.data.bones[bone].matrix_local.to_3x3()
    local_axis = rest.inverted() @ axis
    return Quaternion(local_axis, math.radians(deg))


def key(frame, rots, pelvis_z=0.0, pelvis_y=0.0):
    for pb in pose:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
    for bone, parts in rots.items():
        q = Quaternion()
        for axis, deg in parts:
            q = rot(bone, axis, deg) @ q
        pose[bone].rotation_quaternion = q
    # ruch miednicy w górę i w dół (w osiach lokalnych kości)
    rest = arm.data.bones["pelvis"].matrix_local.to_3x3()
    pose["pelvis"].location = rest.inverted() @ Vector((0, pelvis_y, pelvis_z))
    for pb in pose:
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)


# Oś X w przestrzeni szkieletu: dodatni kąt podnosi przód kończyny (noga w przód = ujemny kąt).
ARMS_DOWN = {"upperarm_l": [(Y, 0), (X, 0)], "upperarm_r": [(Y, 0)]}


def stance(extra):
    # ramiona opuszczone z pozy T, sulica trzymana pionowo w prawej ręce
    base = {
        "upperarm_l": [(Y, 38)], "upperarm_r": [(Y, -38)],
        "lowerarm_l": [(X, -12)], "lowerarm_r": [(X, -55)],
    }
    # prawa dłoń zaciśnięta na drzewcu, lewa luźno zgięta
    for side, sign, amount in (("r", -1, 1.0), ("l", 1, 0.45)):
        for finger in ("index", "middle", "ring", "pinky"):
            for seg, deg in (("01", 45), ("02", 75), ("03", 55)):
                base[f"{finger}_{seg}_{side}"] = [(Y, sign * deg * amount)]
        base[f"thumb_02_{side}"] = [(Y, sign * 25 * amount)]
    for k, v in extra.items():
        base[k] = base.get(k, []) + v
    return base


def action(name, frames, builder):
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    builder()
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, act)
    strip.name = name
    arm.animation_data.action = None


def idle():
    for f, b in [(1, 0.0), (31, 1.0), (61, 0.0)]:
        key(f, stance({"spine_02": [(X, 1.5 * b)], "spine_03": [(X, 1.0 * b)], "head": [(X, -1.0 * b)],
                       "upperarm_l": [(Y, 1.5 * b)], "upperarm_r": [(Y, -1.5 * b)]}), pelvis_z=-0.004 * b)


def gait(speed):
    # cykl kroku w 4 pozach: kontakt, przenoszenie, kontakt drugiej nogi, przenoszenie
    swing = 28 if speed > 1 else 22
    lean = 8 if speed > 1 else 3

    def pose_at(phase):
        s = math.sin(phase)
        c = math.cos(phase)
        lift_l = max(0.0, -c) * (55 if speed > 1 else 35)
        lift_r = max(0.0, c) * (55 if speed > 1 else 35)
        return stance({
            "thigh_l": [(X, -swing * s - lift_l * 0.3)], "thigh_r": [(X, swing * s - lift_r * 0.3)],
            "calf_l": [(X, lift_l)], "calf_r": [(X, lift_r)],
            "foot_l": [(X, 8 * s)], "foot_r": [(X, -8 * s)],
            "spine_01": [(X, lean), (Z, 5 * s)], "spine_03": [(Z, -7 * s)],
            "upperarm_l": [(X, 18 * s * (1.4 if speed > 1 else 1.0))],
            "lowerarm_l": [(X, -10 - 8 * max(0.0, -s))],
        })

    frames = 24 if speed == 1 else 16
    for i in range(5):
        phase = i / 4.0 * math.tau
        bob = abs(math.sin(phase)) * (0.03 if speed > 1 else 0.018)
        key(1 + i * frames // 4, pose_at(phase), pelvis_z=-bob)


def thrust():
    # pchnięcie sulicą oburącz: zamach w tył, wypad, powrót
    guard = stance({"upperarm_r": [(X, -25)], "lowerarm_r": [(X, -20)], "hand_r": [(X, 120), (Z, -140)],
                    "upperarm_l": [(X, -40), (Y, -25)], "lowerarm_l": [(X, -55)],
                    "thigh_l": [(X, -15)], "thigh_r": [(X, 12)], "calf_r": [(X, 10)], "spine_01": [(Z, 15)]})
    wind = stance({"upperarm_r": [(X, 5)], "lowerarm_r": [(X, -50)], "hand_r": [(X, 120), (Z, -140)],
                   "upperarm_l": [(X, -30), (Y, -25)], "lowerarm_l": [(X, -60)],
                   "thigh_l": [(X, -15)], "thigh_r": [(X, 15)], "calf_r": [(X, 12)], "spine_01": [(Z, 25), (X, -4)]})
    lunge = stance({"upperarm_r": [(X, -70)], "lowerarm_r": [(X, 40)], "hand_r": [(X, 120), (Z, -140)],
                    "upperarm_l": [(X, -75), (Y, -15)], "lowerarm_l": [(X, -15)],
                    "thigh_l": [(X, -35)], "calf_l": [(X, 15)], "thigh_r": [(X, 25)], "calf_r": [(X, 5)],
                    "spine_01": [(Z, 5), (X, 14)]})
    key(1, guard)
    key(8, wind, pelvis_z=-0.01)
    key(14, lunge, pelvis_z=-0.06, pelvis_y=-0.15)
    key(22, lunge, pelvis_z=-0.06, pelvis_y=-0.15)
    key(34, guard)


# --- sulica: drzewce jesionowe ok. 2,2 m z grotem ----------------------------
# Budujemy ją pionowo w dłoni w pozie spoczynku bojowego, a potem cofamy o obrót dłoni,
# żeby w tej pozie stała prosto.
key(0, stance({}))
bpy.context.view_layer.update()
hand_pose = arm.pose.bones["hand_r"].matrix
hand_rest = arm.data.bones["hand_r"].matrix_local
delta = hand_pose @ hand_rest.inverted()
grip = arm.pose.bones["hand_r"].head * 0.45 + arm.pose.bones["middle_01_r"].head * 0.55
bpy.ops.object.mode_set(mode="OBJECT")
bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=0.016, depth=2.2, location=(grip.x, grip.y, grip.z + 0.5))
shaft = bpy.context.active_object
shaft.name = "SpearShaft"
bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=0.03, radius2=0.0, depth=0.32, location=(grip.x, grip.y, grip.z + 1.76))
tip = bpy.context.active_object
tip.name = "SpearTip"
tip.scale.y = 0.35
for o in (shaft, tip):
    select_only(o)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    o.data.transform(delta.inverted())
    attach(o, "hand_r")
shaft.data.materials.append(mat("Ash", (0.45, 0.33, 0.2), 0.7))
tip.data.materials.append(mat("Steel", (0.6, 0.6, 0.62), 0.35, 1.0))
arm.animation_data_clear()
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode="POSE")
for pb in pose:
    pb.rotation_quaternion = Quaternion()
    pb.location = Vector()


bpy.context.scene.render.fps = 30
if MOCAP:
    # ruch z nagrań motion capture CMU (mocap.cs.cmu.edu, wolne do każdego użytku)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import retarget
    bpy.ops.object.mode_set(mode="OBJECT")
    speeds = {}
    # prawa ręka trzyma sulicę jak w pozie z gry, dłonie zaciśnięte
    hold = {}
    for bone, parts in stance({}).items():
        if bone.endswith("_r") and bone.split("_")[0] in ("upperarm", "lowerarm", "hand") or bone.split("_")[0] in ("index", "middle", "ring", "pinky", "thumb"):
            q = Quaternion()
            for axis, deg in parts:
                q = rot(bone, axis, deg) @ q
            hold[bone] = q
    hold["clavicle_r"] = Quaternion()
    hold.setdefault("hand_r", Quaternion())
    for name, clip, start, lo, hi, bones, turn in [
        ("walk", "35_01.bvh", 120, 0.8, 1.5, None, 0),
        ("run", "16_35.bvh", 40, 0.45, 0.9, None, 0),
        ("idle", "77_02.bvh", 200, 3.0, 6.0, ("Spine1", "LeftArm", "RightArm", "LeftUpLeg", "RightUpLeg"), 180),
    ]:
        path = os.path.join(MOCAP, clip)
        k = retarget.find_cycle(path, start, lo, hi, bones) if bones else retarget.find_cycle(path, start, lo, hi)
        speed, n = retarget.retarget(arm, path, name, start, start + k + 1, 4, in_place=True, override=hold, extra_turn=turn)
        speeds[name] = round(speed, 2)
        print("MOCAP", name, "klatek", n, "cykl_s", round(k / 120.0, 2), "predkosc", speeds[name])
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
else:
    action("idle", 61, idle)
    action("walk", 25, lambda: gait(1))
    action("run", 17, lambda: gait(2))
action("attack", 34, thrust)
bpy.ops.object.mode_set(mode="OBJECT")

# --- eksport -------------------------------------------------------------------
for ob in bpy.data.objects:
    ob.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_animations=True,
                          export_animation_mode="NLA_TRACKS", export_apply=False, export_skins=True,
                          export_yup=True)
h = max(v.z for v in bverts) - ground
print("WZROST_M", round(h, 3), "KOSTKI", len(rig))
