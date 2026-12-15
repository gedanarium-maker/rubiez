"""Przenoszenie nagrań motion capture CMU (BVH) na szkielet postaci "game_engine".

Dla każdej kości: kierunek kości w pozie spoczynkowej postaci dopasowujemy do
kierunku odpowiadającej kości w BVH, a potem przenosimy obrót, jaki ta kość
wykonuje w nagraniu względem swojej pozy spoczynkowej (w przestrzeni świata).
"""
import math

import bpy
from mathutils import Matrix, Vector

# kość postaci <- kość w nagraniu CMU
MAP = {
    "pelvis": "Hips", "spine_01": "LowerBack", "spine_02": "Spine", "spine_03": "Spine1",
    "neck_01": "Neck", "head": "Neck1",
    "clavicle_l": "LeftShoulder", "upperarm_l": "LeftArm", "lowerarm_l": "LeftForeArm", "hand_l": "LeftHand",
    "clavicle_r": "RightShoulder", "upperarm_r": "RightArm", "lowerarm_r": "RightForeArm", "hand_r": "RightHand",
    "thigh_l": "LeftUpLeg", "calf_l": "LeftLeg", "foot_l": "LeftFoot", "ball_l": "LeftToeBase",
    "thigh_r": "RightUpLeg", "calf_r": "RightLeg", "foot_r": "RightFoot", "ball_r": "RightToeBase",
}
CMU_SCALE = 0.056444  # jednostka CMU w metrach


def import_bvh(path):
    before = set(bpy.data.objects)
    bpy.ops.import_anim.bvh(filepath=path, global_scale=CMU_SCALE, rotate_mode="NATIVE",
                            axis_forward="-Z", axis_up="Y", update_scene_fps=False, update_scene_duration=False)
    src = (set(bpy.data.objects) - before).pop()
    return src


def _world_rot(ob, bone_matrix):
    return (ob.matrix_world @ bone_matrix).to_3x3().normalized()


def _heading(src):
    """Obrót wokół osi pionowej, który ustawia aktora przodem do -Y (jak postać)."""
    l = src.matrix_world @ src.pose.bones["LeftUpLeg"].head
    r = src.matrix_world @ src.pose.bones["RightUpLeg"].head
    lateral = Vector((l.x - r.x, l.y - r.y, 0)).normalized()
    forward = lateral.cross(Vector((0, 0, 1)))
    angle = Vector((forward.x, forward.y)).angle_signed(Vector((0, -1)))
    return Matrix.Rotation(angle, 3, "Z")


def retarget(arm, path, name, start, end, step, in_place=True, height_ratio=1.0, override=None, extra_turn=0.0):
    """Nagrywa akcję `name` z klatek [start, end) pliku BVH co `step` klatek.
    Zwraca prędkość poziomą nagrania (m/s) i długość akcji w klatkach 30 fps."""
    src = import_bvh(path)
    scene = bpy.context.scene

    # pozy spoczynkowe w przestrzeni świata
    src_rest = {b.name: _world_rot(src, b.matrix_local) for b in src.data.bones}
    dst_rest = {b.name: _world_rot(arm, b.matrix_local) for b in arm.data.bones}
    align = {}
    for dst, s in MAP.items():
        if dst == "pelvis":
            align[dst] = Matrix.Identity(3)
            continue
        d_dir = dst_rest[dst].col[1]
        s_dir = src_rest[s].col[1]
        align[dst] = d_dir.rotation_difference(s_dir).to_matrix()

    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    order = [b for b in arm.pose.bones]  # pose.bones są w kolejności od rodziców

    scene.frame_set(start)
    hip0 = (src.matrix_world @ src.pose.bones["Hips"].head).copy()
    turn = Matrix.Rotation(math.radians(extra_turn), 3, "Z") @ _heading(src)
    out_frame = 1
    for f in range(start, end, step):
        scene.frame_set(f)
        for pb in order:
            pb.rotation_mode = "QUATERNION"
            if pb.name not in MAP:
                pb.matrix_basis = Matrix.Identity(4)
                continue
        bpy.context.view_layer.update()
        for pb in order:
            if pb.name not in MAP:
                continue
            sb = src.pose.bones[MAP[pb.name]]
            w_src = _world_rot(src, sb.matrix)
            delta = turn @ w_src @ src_rest[MAP[pb.name]].inverted()
            w_dst = delta @ align[pb.name] @ dst_rest[pb.name]
            m_arm = (arm.matrix_world.to_3x3().inverted() @ w_dst).to_4x4()
            m_arm.translation = pb.matrix.translation
            if pb.name == "pelvis":
                hip = src.matrix_world @ sb.head
                off = turn @ (hip - hip0) * height_ratio
                if in_place:
                    off.x = 0.0
                    off.y = 0.0
                rest_head = arm.data.bones["pelvis"].head_local
                m_arm.translation = Vector(rest_head) + off
            local = arm.convert_space(pose_bone=pb, matrix=m_arm, from_space="POSE", to_space="LOCAL")
            if pb.name != "pelvis":
                local.translation = Vector()
            pb.matrix_basis = local
            bpy.context.view_layer.update()
        # kości trzymające broń i dłonie: poza z gry zamiast z nagrania
        for bone, q in (override or {}).items():
            arm.pose.bones[bone].rotation_quaternion = q
        for pb in order:
            pb.keyframe_insert("rotation_quaternion", frame=out_frame)
            pb.keyframe_insert("location", frame=out_frame)
        out_frame += 1

    scene.frame_set(end)
    hip1 = src.matrix_world @ src.pose.bones["Hips"].head
    seconds = (end - start) / 120.0
    speed = Vector((hip1.x - hip0.x, hip1.y - hip0.y)).length / seconds
    bpy.data.objects.remove(src)
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, act)
    strip.name = name
    arm.animation_data.action = None
    return speed, out_frame - 1


def find_cycle(path, start, min_s, max_s, bones=("LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg")):
    """Szuka długości cyklu (w klatkach 120 fps), po której poza nóg najbardziej się powtarza."""
    src = import_bvh(path)
    scene = bpy.context.scene

    def sample(f):
        scene.frame_set(f)
        return [src.pose.bones[b].matrix.to_quaternion() for b in bones]

    ref = sample(start)
    best = None
    for k in range(int(min_s * 120), int(max_s * 120)):
        cur = sample(start + k)
        err = sum(1.0 - abs(a.dot(b)) for a, b in zip(ref, cur))
        if best is None or err < best[0]:
            best = (err, k)
    bpy.data.objects.remove(src)
    return best[1]
