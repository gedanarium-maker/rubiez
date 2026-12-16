"""Budowa postaci zbrojnego (ok. 1410) z otwartej bazy MakeHuman (CC0).

Skrypt czyta wyłącznie pliki danych MakeHuman/MPFB (siatka bazowa, targety,
szkielet "game_engine", wagi skórowania), składa w Blenderze ciało, strój
z epoki i uzbrojenie, nagrywa animacje i eksportuje plik .glb do gry.

Uruchomienie (Blender jako moduł Pythona, pakiet "bpy"):
    python tools/build_character.py <katalog_danych_mpfb> <plik_wyjściowy.glb>
"""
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


# --- wczytanie danych (wspólne z malowaniem tekstur: tools/mh_body.py) -------

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mh_body import Body  # noqa: E402

B = Body(DATA)
faces, groups, uvs, face_uvs = B.faces, B.groups, B.uvs, B.face_uvs
bverts = [Vector(c) for c in B.co]
GARMENTS = B.garments()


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

rig = B.rig
weights = B.weights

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

ground = joint_pos(rig["Root"]["head"]).z
knee = joint_pos(rig["calf_l"]["head"]).z
ankle = joint_pos(rig["foot_l"]["head"]).z

# przeszywanica (pikowany kaftan) od szyi do połowy uda, z rękawami do nadgarstka
gambeson, gu = build_mesh("Gambeson", GARMENTS["gambeson"], offset=0.034, normals=normals)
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
brig, bu = build_mesh("Brigandine", GARMENTS["brigandine"], offset=0.052, normals=normals)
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
hose, hu = build_mesh("Hose", GARMENTS["hose"], offset=0.006, normals=normals)
skin(hose, hu)
# trzewiki ze skóry
shoes, su = build_mesh("Shoes", GARMENTS["shoes"], offset=0.012, normals=normals)
skin(shoes, su)
# włosy (czapka włosów z pomocniczej siatki) i oczy
hair, hau = build_mesh("Hair", B.hair_faces(), offset=0.002, normals=normals)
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
    # brzeg po wycięciu jest schodkowy: dosuwamy wierzchołki brzegowe na krzywą cięcia
    count = {}
    for e in h.data.edges:
        count[e.key] = 0
    for p in h.data.polygons:
        for k in p.edge_keys:
            count[k] += 1
    rim = {i for k, c in count.items() if c == 1 for i in k}
    for i in rim:
        v = h.data.vertices[i]
        back = max(0.0, v.co.y) / 0.122
        v.co.z = -0.02 - 0.09 * back ** 1.5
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
# druga mapa UV hełmu: kąt wokół głowy (0 z przodu) i wysokość względem środka głowy;
# gra maluje po niej nity, grzbiet i obrzeże, które nie pływają przy ruchu głowy
select_only(helmet)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
uv2 = helmet.data.uv_layers.new(name="UV2")
for loop in helmet.data.loops:
    co = helmet.data.vertices[loop.vertex_index].co - head_c
    uv2.data[loop.index].uv = (math.atan2(co.x, -co.y) / math.tau + 0.5, co.z)
attach(helmet, "head")


# --- pas z kaletką i bronią boczną ---------------------------------------------
# Pas biodrowy na dolnym brzegu brygantyny. Przekrój bioder z siatki ciała, pierścień
# odsunięty nad brygantynę; własne UV: u wokół (przód w u = 0,5), v w poprzek.

BELT_Z = B.levels()["belt"]
SEG = 72


def belt_profile():
    # przekrój z gotowych siatek przeszywanicy i brygantyny (poły rozchodzą się poniżej pasa)
    import numpy as np
    pts = np.array([tuple(v.co) for ob in (gambeson, brig) for v in ob.data.vertices])
    pts = pts[(np.abs(pts[:, 2] - BELT_Z) < 0.03) & (np.abs(pts[:, 0]) < 0.3)]
    th = np.arctan2(pts[:, 0], -(pts[:, 1] - 0.01))
    rr = np.hypot(pts[:, 0], pts[:, 1] - 0.01)
    prof = []
    for i in range(SEG):
        a = -math.pi + (i + 0.5) / SEG * math.tau
        d = np.abs((th - a + math.pi) % math.tau - math.pi)
        prof.append(rr[d < math.tau / SEG * 1.5].max())
    prof = np.array(prof)
    for _ in range(6):
        prof = 0.25 * np.roll(prof, 1) + 0.5 * prof + 0.25 * np.roll(prof, -1)
    return prof


def belt_point(theta, rad, dz=0.0):
    # przód (theta = 0) lekko niżej: pas z bronią opada ku przodowi
    # na biodrach wyżej, żeby zakryć dolny brzeg brygantyny, która tam kończy się wcześniej
    zc = BELT_Z - 0.012 * max(math.cos(theta), 0.0) + 0.016 * math.sin(theta) ** 2 + dz
    return Vector((rad * math.sin(theta), -rad * math.cos(theta) + 0.01, zc))


prof = belt_profile()
bv, bf, buv = [], [], []
H = 0.019
for i in range(SEG + 1):
    k = i % SEG
    a = -math.pi + i / SEG * math.tau
    r_in = prof[k] + 0.004
    r_out = r_in + 0.008
    for rad, dz, v in ((r_in, H, 0.0), (r_out, H, 0.25), (r_out, -H, 0.75), (r_in, -H, 1.0)):
        bv.append(belt_point(a, rad, dz))
        buv.append((i / SEG, 1.0 - v))
for i in range(SEG):
    for j in range(3):
        a0 = i * 4 + j
        bf.append([a0, a0 + 1, a0 + 5, a0 + 4])
me = bpy.data.meshes.new("Belt")
me.from_pydata(bv, [], bf)
uvl = me.uv_layers.new(name="UVMap")
for poly in me.polygons:
    for li in poly.loop_indices:
        uvl.data[li].uv = buv[me.loops[li].vertex_index]
me.update()
belt = bpy.data.objects.new("Belt", me)
bpy.context.collection.objects.link(belt)
attach(belt, "pelvis")


def on_belt(theta, drop, out=0.0):
    """Punkt pod pasem: kąt wokół bioder, opadanie w dół, odsunięcie na zewnątrz."""
    k = int(((theta + math.pi) / math.tau) * SEG) % SEG
    return belt_point(theta, prof[k] + 0.014 + out, -drop)


def box_part(name, size, at, yaw, tilt=0.0, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, 0))
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        bpy.ops.object.modifier_apply(modifier="Bevel")
    ob.rotation_euler = (tilt, 0.0, yaw)
    ob.location = at
    return ob


def cyl_part(name, radius, depth, at, rot, verts=12, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=(0, 0, 0))
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = scale
    bpy.ops.object.transform_apply(scale=True)
    ob.rotation_euler = rot
    ob.location = at
    return ob


gear = []  # (obiekt, nazwa materiału)
# kaletka: skórzany mieszek z klapą, z prawej strony z przodu
th_p = -0.75
pouch = box_part("Pouch", (0.11, 0.035, 0.12), on_belt(th_p, 0.065, 0.012), th_p, bevel=0.012)
flap = box_part("PouchFlap", (0.115, 0.012, 0.055), on_belt(th_p, 0.035, 0.03), th_p, tilt=0.12, bevel=0.005)
gear += [(pouch, "PouchLeather"), (flap, "PouchLeather")]
if HELM == "kapalin":
    # puginał (baselard) z tyłu po prawej: pochwa w dół, rękojeść z poprzeczkami w kształcie H
    th_d = -2.1
    top = on_belt(th_d, 0.0, 0.02)
    tilt = 0.35
    sheath = cyl_part("Sheath", 0.018, 0.26, top + Vector((0, 0, -0.14)), (0, tilt, th_d), verts=8, scale=(1.0, 0.45, 1))
    grip = cyl_part("DaggerGrip", 0.012, 0.08, top + Vector((0, 0, 0.04)), (0, tilt, th_d), verts=8)
    g1 = box_part("DaggerGuard", (0.07, 0.016, 0.014), top + Vector((0, 0, 0.0)), th_d + math.pi / 2)
    g2 = box_part("DaggerPommel", (0.06, 0.016, 0.014), top + Vector((0, 0, 0.085)), th_d + math.pi / 2)
    gear += [(sheath, "SheathLeather"), (grip, "Ash"), (g1, "Iron"), (g2, "Iron")]
else:
    # tasak (długi nóż bojowy) na lewym biodrze, pochwa odchylona w tył
    th_t = 1.75
    top = on_belt(th_t, 0.0, 0.02)
    from mathutils import Euler
    rot = Euler((0.55, 0.0, th_t), "XYZ")
    down = rot.to_matrix() @ Vector((0, 0, -1))
    scab = cyl_part("Scabbard", 0.026, 0.62, top + down * 0.33, rot, verts=8, scale=(1.0, 0.32, 1))
    grip = cyl_part("MesserGrip", 0.013, 0.11, top - down * 0.07, rot, verts=8)
    guard = box_part("MesserGuard", (0.11, 0.014, 0.012), top - down * 0.005, th_t + math.pi / 2)
    guard.rotation_euler = (0.55, 0.0, th_t)
    pom = box_part("MesserPommel", (0.035, 0.018, 0.022), top - down * 0.13, th_t)
    pom.rotation_euler = (0.55, 0.0, th_t)
    gear += [(scab, "SheathLeather"), (grip, "Ash"), (guard, "Iron"), (pom, "Iron")]
for ob, _ in gear:
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.shade_flat()
    attach(ob, "pelvis")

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
              (helmet, mat("Helmet", (0.5, 0.5, 0.52), 0.45, 0.9)), (belt, mat("Belt", (0.3, 0.18, 0.1), 0.7))]:
    ob.data.materials.append(m)
gear_mats = {"PouchLeather": mat("PouchLeather", (0.28, 0.17, 0.09), 0.7), "SheathLeather": mat("SheathLeather", (0.12, 0.08, 0.05), 0.6),
             "Ash": None, "Iron": None}
for ob, name in gear:
    m = gear_mats.get(name) or bpy.data.materials.get(name)
    if m is None:
        m = mat(name, (0.45, 0.33, 0.2), 0.7) if name == "Ash" else mat(name, (0.5, 0.5, 0.52), 0.45, 0.9)
        gear_mats[name] = m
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
shaft.data.materials.append(bpy.data.materials.get("Ash") or mat("Ash", (0.45, 0.33, 0.2), 0.7))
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
