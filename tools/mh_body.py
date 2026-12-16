"""Wspólne dane ciała MakeHuman (CC0) dla budowy modelu i malowania tekstur postaci.

Bez Blendera: czyta siatkę bazową, targety, szkielet i wagi, liczy pozycje stawów
i wybiera ściany ciała pod każdą część stroju. Z tych samych wyborów korzystają
tools/build_character.py (siatki ubrań) i tools/paint_figures.py (gdzie malować co).
Układ współrzędnych jak w Blenderze: Z w górę, postać patrzy w -Y, metry.
"""
import gzip
import json
import os

import numpy as np

SCALE = 0.1  # jednostki MakeHuman to decymetry


def load_obj(path):
    verts, faces, groups, uvs, face_uvs = [], [], {}, [], []
    group = None
    with open(path) as f:
        for line in f:
            if line.startswith("v "):
                verts.append([float(x) for x in line.split()[1:4]])
            elif line.startswith("vt "):
                uvs.append(tuple(map(float, line.split()[1:3])))
            elif line.startswith("g "):
                group = line.split()[1]
            elif line.startswith("f "):
                parts = line.split()[1:]
                faces.append([int(p.split("/")[0]) - 1 for p in parts])
                face_uvs.append([int(p.split("/")[1]) - 1 if "/" in p and p.split("/")[1] else None for p in parts])
                groups.setdefault(group, []).append(len(faces) - 1)
    return verts, faces, groups, uvs, face_uvs


def apply_target(data, verts, name, weight):
    with gzip.open(os.path.join(data, "targets", name), "rt") as f:
        for line in f:
            p = line.split()
            if len(p) == 4:
                i = int(p[0])
                verts[i][0] += float(p[1]) * weight
                verts[i][1] += float(p[2]) * weight
                verts[i][2] += float(p[3]) * weight


class Body:
    def __init__(self, data):
        self.data = data
        verts, self.faces, self.groups, self.uvs, self.face_uvs = load_obj(os.path.join(data, "3dobjs", "base.obj"))
        # mężczyzna ok. 25 lat, krępy, wyrobiony fizycznie (praca w polu, służba zbrojna)
        apply_target(data, verts, "macrodetails/caucasian-male-young.target.gz", 1.0)
        apply_target(data, verts, "macrodetails/universal-male-young-averagemuscle-averageweight.target.gz", 0.6)
        apply_target(data, verts, "macrodetails/universal-male-young-maxmuscle-averageweight.target.gz", 0.4)
        v = np.array(verts)
        # MakeHuman: Y w górę, Z do przodu; Blender: Z w górę, -Y do przodu
        self.co = np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1) * SCALE
        self.rig = json.load(open(os.path.join(data, "rigs", "standard", "rig.game_engine.json")))
        self.weights = json.load(open(os.path.join(data, "rigs", "standard", "weights.game_engine.json")))["weights"]
        self.weight_index = {}
        for bone, pairs in self.weights.items():
            for vi, w in pairs:
                self.weight_index.setdefault(vi, {})[bone] = w

    def group_center(self, name):
        idx = sorted({i for fi in self.groups[name] for i in self.faces[fi]})
        return self.co[idx].mean(0)

    def joint_pos(self, spec):
        s = spec["strategy"]
        if s == "CUBE":
            return self.group_center(spec["cube_name"])
        if s in ("MEAN", "VERTEX"):
            ids = spec.get("vertex_indices") or [spec["vertex_index"]]
            return self.co[ids].mean(0)
        return np.array(spec["default_position"])

    def joint(self, bone, end="head"):
        return self.joint_pos(self.rig[bone][end])

    def region(self, bones, zmin=-9.0, zmax=9.0, thresh=0.35):
        """Ściany ciała, których wierzchołki należą głównie do danych kości."""
        sel = []
        for fi in self.groups["body"]:
            ok = True
            for vi in self.faces[fi]:
                ws = self.weight_index.get(vi, {})
                if sum(ws.get(b, 0.0) for b in bones) < thresh or not (zmin <= self.co[vi][2] <= zmax):
                    ok = False
                    break
            if ok:
                sel.append(fi)
        return sel

    # --- poziomy ciała i wybór ścian pod strój ---------------------------------
    def levels(self):
        lv = {}
        lv["ground"] = self.joint("Root")[2]
        lv["knee"] = self.joint("calf_l")[2]
        lv["ankle"] = self.joint("foot_l")[2]
        lv["mid_thigh"] = lv["knee"] + 0.09
        lv["pelvis"] = self.joint("pelvis")[2]
        lv["waist"] = lv["pelvis"] + 0.06
        # pas z bronią: na dolnym brzegu brygantyny, na biodrach
        lv["belt"] = lv["waist"] - 0.063
        return lv

    def garments(self):
        lv = self.levels()
        torso_bones = ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01",
                       "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "thigh_l", "thigh_r"]
        wi = self.weight_index
        g = {}
        # przeszywanica od szyi do połowy uda, z rękawami do nadgarstka
        g["gambeson"] = [fi for fi in self.region(torso_bones, zmin=lv["mid_thigh"])
                         if not any(wi.get(vi, {}).get("neck_01", 0) > 0.5 for vi in self.faces[fi])]
        # brygantyna na tułowiu bez rękawów, od bioder do podstawy szyi
        brig_bones = ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"]
        g["brigandine"] = [fi for fi in self.region(brig_bones, zmin=lv["waist"] - 0.11, thresh=0.5)
                           if not any(wi.get(vi, {}).get("neck_01", 0) > 0.25 for vi in self.faces[fi])]
        g["hose"] = self.region(["pelvis", "thigh_l", "thigh_r", "calf_l", "calf_r"], zmax=lv["pelvis"] + 0.05)
        g["shoes"] = self.region(["foot_l", "foot_r", "ball_l", "ball_r", "calf_l", "calf_r"], zmax=lv["ankle"] + 0.07, thresh=0.3)
        return g

    def hair_faces(self):
        eye_z = self.group_center("joint-l-eye")[2]
        head_y = self.joint("head")[1]
        return [fi for fi in self.groups["helper-hair"]
                if all(self.co[i][2] > eye_z + 0.035 or (self.co[i][1] > head_y + 0.02 and self.co[i][2] > eye_z - 0.06)
                       for i in self.faces[fi])]
