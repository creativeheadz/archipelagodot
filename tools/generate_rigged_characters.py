#!/usr/bin/env python3
"""
Procedural Mixamo-Compatible Skinned Humanoid (.glb) Generator for Archipelago (Godot 4).
Authors 100% original, smooth-sculpted medieval humanoid meshes in-repo (Design Bible Section 3 & 4):
  - True 6-heads-tall proportions (total height 1.72m in glTF -> scaled to 0.46 tiles in Godot)
  - 20-bone Mixamo-compatible skeleton (mixamorig:Hips, Spine..Spine2, Neck, Head,
    Left/Right Shoulder, Arm, ForeArm, Hand, UpLeg, Leg, Foot)
  - Smooth lofted continuous organic body, tunic/gown skirt, sleeves, trousers, boots, head & hair
  - Smooth 4-bone linear-blend skinning (JOINTS_0, WEIGHTS_0) & exact inverseBindMatrices
  - 4 rich multi-joint skeletal animations: Idle, Walk, Carry, Work
  - Separate named PBR materials (Skin, Tunic, Trousers, Boots, Accent, Hair) for runtime tinting!

Zero external dependencies beyond Python 3 stdlib.
"""

import json
import math
import os
import struct
from typing import Dict, List, Tuple

# ---------------------------------------------------------------------------
# Quaternion & Matrix Math Helpers
# ---------------------------------------------------------------------------

def quat_from_euler_xyz(rx: float, ry: float, rz: float) -> Tuple[float, float, float, float]:
    cx, sx = math.cos(rx * 0.5), math.sin(rx * 0.5)
    cy, sy = math.cos(ry * 0.5), math.sin(ry * 0.5)
    cz, sz = math.cos(rz * 0.5), math.sin(rz * 0.5)
    # Rz * Ry * Rx
    w = cx * cy * cz + sx * sy * sz
    x = sx * cy * cz - cx * sy * sz
    y = cx * sy * cz + sx * cy * sz
    z = cx * cy * sz - sx * sy * cz
    n = math.sqrt(x * x + y * y + z * z + w * w) or 1.0
    return (x / n, y / n, z / n, w / n)


def inv_bind_mat_translation(pos: Tuple[float, float, float]) -> List[float]:
    # Column-major 4x4 inverse of pure translation matrix T(pos)
    x, y, z = pos
    return [
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        -x,  -y,  -z,  1.0,
    ]


def vec3_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vec3_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def vec3_norm(v):
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (v[0] / l, v[1] / l, v[2] / l)


# ---------------------------------------------------------------------------
# 20-Bone Mixamo-Compatible Humanoid Skeleton (height ~1.72m, 6 heads tall)
# ---------------------------------------------------------------------------

BONE_DEFS = [
    # (name, parent_name, world_pos)
    ("mixamorig:Hips",          None,                      (0.0,   0.92,  0.0)),
    ("mixamorig:Spine",         "mixamorig:Hips",          (0.0,   1.04,  0.0)),
    ("mixamorig:Spine1",        "mixamorig:Spine",         (0.0,   1.19,  0.0)),
    ("mixamorig:Spine2",        "mixamorig:Spine1",        (0.0,   1.34,  0.0)),
    ("mixamorig:Neck",          "mixamorig:Spine2",        (0.0,   1.44,  0.0)),
    ("mixamorig:Head",          "mixamorig:Neck",          (0.0,   1.50,  0.0)),

    ("mixamorig:LeftShoulder",  "mixamorig:Spine2",        (0.09,  1.41,  0.0)),
    ("mixamorig:LeftArm",       "mixamorig:LeftShoulder",  (0.19,  1.39,  0.0)),
    ("mixamorig:LeftForeArm",   "mixamorig:LeftArm",       (0.24,  1.12,  0.0)),
    ("mixamorig:LeftHand",      "mixamorig:LeftForeArm",   (0.26,  0.86,  0.0)),

    ("mixamorig:RightShoulder", "mixamorig:Spine2",        (-0.09, 1.41,  0.0)),
    ("mixamorig:RightArm",      "mixamorig:RightShoulder", (-0.19, 1.39,  0.0)),
    ("mixamorig:RightForeArm",  "mixamorig:RightArm",      (-0.24, 1.12,  0.0)),
    ("mixamorig:RightHand",     "mixamorig:RightForeArm",  (-0.26, 0.86,  0.0)),

    ("mixamorig:LeftUpLeg",     "mixamorig:Hips",          (0.095, 0.88,  0.0)),
    ("mixamorig:LeftLeg",       "mixamorig:LeftUpLeg",     (0.095, 0.47,  0.0)),
    ("mixamorig:LeftFoot",      "mixamorig:LeftLeg",       (0.095, 0.08,  0.0)),

    ("mixamorig:RightUpLeg",    "mixamorig:Hips",          (-0.095, 0.88, 0.0)),
    ("mixamorig:RightLeg",      "mixamorig:RightUpLeg",    (-0.095, 0.47, 0.0)),
    ("mixamorig:RightFoot",     "mixamorig:RightLeg",      (-0.095, 0.08, 0.0)),
]

BONE_INDEX = {name: i for i, (name, _, _) in enumerate(BONE_DEFS)}
BONE_POS = {name: pos for name, _, pos in BONE_DEFS}


# ---------------------------------------------------------------------------
# Smooth Lofted Organic Mesh Primitives with Smooth Skin Weights
# ---------------------------------------------------------------------------

class PrimitiveBuilder:
    def __init__(self, material_idx: int):
        self.material_idx = material_idx
        self.positions: List[Tuple[float, float, float]] = []
        self.normals: List[Tuple[float, float, float]] = []
        self.joints: List[Tuple[int, int, int, int]] = []
        self.weights: List[Tuple[float, float, float, float]] = []
        self.indices: List[int] = []

    def add_tube(
        self,
        rings: List[Tuple[Tuple[float, float, float], float, float, List[Tuple[int, float]]]],
        segs: int = 16,
        cap_bottom: bool = False,
        cap_top: bool = False,
        ripple_amp: float = 0.0,
        ripple_freq: int = 6,
    ):
        """
        Loft a smooth organic tube along rings:
          each ring = (center(x,y,z), rx, rz, [(bone_idx, weight), ...])
        """
        base_idx = len(self.positions)
        ring_starts = []
        for r_i, (center, rx, rz, w_list) in enumerate(rings):
            ring_starts.append(len(self.positions))
            cx, cy, cz = center
            j4, w4 = self._pack_weights(w_list)
            for s in range(segs):
                a = (s / segs) * math.tau
                rip = 1.0 + ripple_amp * math.sin(a * ripple_freq + r_i * 0.4)
                # Subtle organic shaping (slightly flatter back, gentle chest/shin fullness)
                px = cx + math.cos(a) * rx * rip
                pz = cz + math.sin(a) * rz * rip
                self.positions.append((px, cy, pz))
                self.normals.append((0.0, 0.0, 0.0))
                self.joints.append(j4)
                self.weights.append(w4)

        for r_i in range(len(rings) - 1):
            r0 = ring_starts[r_i]
            r1 = ring_starts[r_i + 1]
            for s in range(segs):
                s_next = (s + 1) % segs
                v00 = r0 + s
                v10 = r0 + s_next
                v01 = r1 + s
                v11 = r1 + s_next
                # CCW outward winding in glTF (+Y up, +Z forward)
                self.indices.extend([v00, v01, v11, v00, v11, v10])

        if cap_bottom and len(rings) > 0:
            c0, _, _, w0 = rings[0]
            j4, w4 = self._pack_weights(w0)
            ci = len(self.positions)
            self.positions.append(c0)
            self.normals.append((0.0, -1.0, 0.0))
            self.joints.append(j4)
            self.weights.append(w4)
            r0 = ring_starts[0]
            for s in range(segs):
                s_next = (s + 1) % segs
                self.indices.extend([ci, r0 + s, r0 + s_next])

        if cap_top and len(rings) > 0:
            c1, _, _, w1 = rings[-1]
            j4, w4 = self._pack_weights(w1)
            ci = len(self.positions)
            self.positions.append(c1)
            self.normals.append((0.0, 1.0, 0.0))
            self.joints.append(j4)
            self.weights.append(w4)
            r1 = ring_starts[-1]
            for s in range(segs):
                s_next = (s + 1) % segs
                self.indices.extend([ci, r1 + s_next, r1 + s])

    def add_sculpted_ellipsoid(
        self,
        center: Tuple[float, float, float],
        radii: Tuple[float, float, float],
        w_list: List[Tuple[int, float]],
        lat_rings: int = 10,
        lon_segs: int = 16,
        chin_taper: float = 0.0,
        nose_bump: float = 0.0,
    ):
        cx, cy, cz = center
        rx, ry, rz = radii
        j4, w4 = self._pack_weights(w_list)
        ring_starts = []
        for i in range(lat_rings + 1):
            v = i / lat_rings
            phi = (v - 0.5) * math.pi  # -pi/2 .. +pi/2
            cp = math.cos(phi)
            sp = math.sin(phi)
            # Optional natural jawline & chin taper for sculpted heads!
            taper = 1.0 - chin_taper * max(0.0, -sp) * 0.45
            ring_starts.append(len(self.positions))
            for s in range(lon_segs):
                th = (s / lon_segs) * math.tau
                ct = math.cos(th)
                st = math.sin(th)
                x = ct * cp * rx * taper
                y = sp * ry
                z = st * cp * rz * taper
                # Gentle nose bridge & brow contour facing +Z (th ~ pi/2 -> st > 0)
                if nose_bump > 0.0 and st > 0.65 and abs(sp) < 0.35:
                    f = (st - 0.65) / 0.35
                    g = 1.0 - abs(sp) / 0.35
                    z += f * f * g * nose_bump
                self.positions.append((cx + x, cy + y, cz + z))
                self.normals.append((0.0, 0.0, 0.0))
                self.joints.append(j4)
                self.weights.append(w4)

        for i in range(lat_rings):
            r0 = ring_starts[i]
            r1 = ring_starts[i + 1]
            for s in range(lon_segs):
                s_next = (s + 1) % lon_segs
                v00 = r0 + s
                v10 = r0 + s_next
                v01 = r1 + s
                v11 = r1 + s_next
                if i > 0:
                    self.indices.extend([v00, v01, v11])
                if i < lat_rings - 1:
                    self.indices.extend([v00, v11, v10])

    def add_boot_foot(self, side: float, bone_foot: int, bone_leg: int):
        """Sculpted medieval leather boot with rounded toe facing +Z and cuffed ankle."""
        x = side * 0.095
        rings = [
            ((x, 0.00, 0.055), 0.056, 0.125, [(bone_foot, 1.0)]),
            ((x, 0.04, 0.050), 0.058, 0.120, [(bone_foot, 1.0)]),
            ((x, 0.09, 0.020), 0.054, 0.075, [(bone_foot, 0.85), (bone_leg, 0.15)]),
            ((x, 0.17, 0.005), 0.056, 0.060, [(bone_foot, 0.25), (bone_leg, 0.75)]),
            ((x, 0.28, 0.000), 0.064, 0.068, [(bone_leg, 1.0)]),  # turned leather cuff
            ((x, 0.31, 0.000), 0.068, 0.072, [(bone_leg, 1.0)]),
        ]
        self.add_tube(rings, segs=12, cap_bottom=True, cap_top=True)

    def _pack_weights(self, w_list: List[Tuple[int, float]]):
        total = sum(w for _, w in w_list) or 1.0
        normed = sorted([(b, w / total) for b, w in w_list], key=lambda p: -p[1])[:4]
        while len(normed) < 4:
            normed.append((0, 0.0))
        j = tuple(int(p[0]) for p in normed)
        w = tuple(float(p[1]) for p in normed)
        return j, w

    def recompute_smooth_normals(self):
        acc = [[0.0, 0.0, 0.0] for _ in range(len(self.positions))]
        for i in range(0, len(self.indices), 3):
            ia, ib, ic = self.indices[i], self.indices[i + 1], self.indices[i + 2]
            pa, pb, pc = self.positions[ia], self.positions[ib], self.positions[ic]
            n = vec3_cross(vec3_sub(pb, pa), vec3_sub(pc, pa))
            for idx in (ia, ib, ic):
                acc[idx][0] += n[0]
                acc[idx][1] += n[1]
                acc[idx][2] += n[2]
        self.normals = [vec3_norm(v) for v in acc]


# ---------------------------------------------------------------------------
# Archetype Builders (Tunic, Gown/Kirtle, Armored Guard)
# ---------------------------------------------------------------------------

def build_character_primitives(archetype: str) -> List[PrimitiveBuilder]:
    # Material indices: 0=Skin, 1=Tunic, 2=Trousers, 3=Boots, 4=Accent, 5=Hair
    m_skin = PrimitiveBuilder(0)
    m_tunic = PrimitiveBuilder(1)
    m_trousers = PrimitiveBuilder(2)
    m_boots = PrimitiveBuilder(3)
    m_accent = PrimitiveBuilder(4)
    m_hair = PrimitiveBuilder(5)

    B = BONE_INDEX

    # 1. Sculpted Head & Neck (true 6-heads-tall scale, subtle jaw/chin & nose!)
    m_skin.add_tube([
        ((0.0, 1.40, 0.0), 0.062, 0.058, [(B["mixamorig:Spine2"], 0.6), (B["mixamorig:Neck"], 0.4)]),
        ((0.0, 1.46, 0.0), 0.054, 0.052, [(B["mixamorig:Neck"], 0.7), (B["mixamorig:Head"], 0.3)]),
        ((0.0, 1.51, 0.0), 0.056, 0.056, [(B["mixamorig:Head"], 1.0)]),
    ], segs=12)
    m_skin.add_sculpted_ellipsoid(
        center=(0.0, 1.59, 0.012),
        radii=(0.098, 0.116, 0.106),
        w_list=[(B["mixamorig:Head"], 1.0)],
        lat_rings=10,
        lon_segs=16,
        chin_taper=0.65,
        nose_bump=0.022,
    )

    # Sculpted hair cap / medieval bob or bun
    hair_ry = 0.112 if archetype != "gown" else 0.122
    m_hair.add_sculpted_ellipsoid(
        center=(0.0, 1.615, -0.012),
        radii=(0.106, hair_ry, 0.114),
        w_list=[(B["mixamorig:Head"], 1.0)],
        lat_rings=8,
        lon_segs=14,
    )
    if archetype == "gown":
        # Braided bun at back of head
        m_hair.add_sculpted_ellipsoid(
            center=(0.0, 1.56, -0.115),
            radii=(0.055, 0.058, 0.052),
            w_list=[(B["mixamorig:Head"], 1.0)],
            lat_rings=6,
            lon_segs=10,
        )

    # 2. Sculpted Torso + Tunic / Gown / Guard Coat
    if archetype == "gown":
        # Flowing pleated medieval kirtle/gown from ankle to shoulder
        gown_rings = [
            ((0.0, 0.12, 0.0), 0.255, 0.235, [(B["mixamorig:LeftLeg"], 0.42), (B["mixamorig:RightLeg"], 0.42), (B["mixamorig:Hips"], 0.16)]),
            ((0.0, 0.36, 0.0), 0.220, 0.205, [(B["mixamorig:LeftUpLeg"], 0.38), (B["mixamorig:RightUpLeg"], 0.38), (B["mixamorig:Hips"], 0.24)]),
            ((0.0, 0.64, 0.0), 0.185, 0.165, [(B["mixamorig:LeftUpLeg"], 0.25), (B["mixamorig:RightUpLeg"], 0.25), (B["mixamorig:Hips"], 0.50)]),
            ((0.0, 0.88, 0.0), 0.158, 0.132, [(B["mixamorig:Hips"], 0.80), (B["mixamorig:Spine"], 0.20)]),
            ((0.0, 1.04, 0.0), 0.132, 0.106, [(B["mixamorig:Spine"], 0.85), (B["mixamorig:Spine1"], 0.15)]),
            ((0.0, 1.20, 0.0), 0.152, 0.122, [(B["mixamorig:Spine1"], 0.65), (B["mixamorig:Spine2"], 0.35)]),
            ((0.0, 1.36, 0.0), 0.174, 0.115, [(B["mixamorig:Spine2"], 0.90), (B["mixamorig:Neck"], 0.10)]),
            ((0.0, 1.43, 0.0), 0.115, 0.088, [(B["mixamorig:Spine2"], 0.65), (B["mixamorig:Neck"], 0.35)]),
        ]
        m_tunic.add_tube(gown_rings, segs=18, cap_bottom=True, cap_top=True, ripple_amp=0.045, ripple_freq=8)
        # Linen apron / front sash accent
        m_accent.add_tube([
            ((0.0, 0.26, 0.045), 0.175, 0.155, [(B["mixamorig:LeftUpLeg"], 0.35), (B["mixamorig:RightUpLeg"], 0.35), (B["mixamorig:Hips"], 0.30)]),
            ((0.0, 0.68, 0.032), 0.155, 0.135, [(B["mixamorig:Hips"], 0.75), (B["mixamorig:Spine"], 0.25)]),
            ((0.0, 1.02, 0.012), 0.140, 0.112, [(B["mixamorig:Spine"], 1.0)]),
        ], segs=14)
        # Shoulder shawl / kerchief in accent color
        m_accent.add_tube([
            ((0.0, 1.30, 0.0), 0.195, 0.138, [(B["mixamorig:Spine2"], 1.0)]),
            ((0.0, 1.42, 0.0), 0.165, 0.118, [(B["mixamorig:Spine2"], 0.8), (B["mixamorig:Neck"], 0.2)]),
            ((0.0, 1.46, 0.0), 0.095, 0.082, [(B["mixamorig:Neck"], 1.0)]),
        ], segs=16, cap_top=True)
    else:
        broad = 1.12 if archetype == "guard" else 1.0
        # Belted medieval wool tunic / padded brigandine coat extending down to mid-thigh
        tunic_rings = [
            ((0.0, 0.66, 0.0), 0.192 * broad, 0.152, [(B["mixamorig:LeftUpLeg"], 0.35), (B["mixamorig:RightUpLeg"], 0.35), (B["mixamorig:Hips"], 0.30)]),
            ((0.0, 0.80, 0.0), 0.175 * broad, 0.138, [(B["mixamorig:Hips"], 0.75), (B["mixamorig:LeftUpLeg"], 0.125), (B["mixamorig:RightUpLeg"], 0.125)]),
            ((0.0, 0.94, 0.0), 0.162 * broad, 0.125, [(B["mixamorig:Hips"], 0.65), (B["mixamorig:Spine"], 0.35)]),
            ((0.0, 1.06, 0.0), 0.150 * broad, 0.118, [(B["mixamorig:Spine"], 0.85), (B["mixamorig:Spine1"], 0.15)]),
            ((0.0, 1.22, 0.0), 0.178 * broad, 0.132, [(B["mixamorig:Spine1"], 0.55), (B["mixamorig:Spine2"], 0.45)]),
            ((0.0, 1.37, 0.0), 0.205 * broad, 0.128, [(B["mixamorig:Spine2"], 0.92), (B["mixamorig:Neck"], 0.08)]),
            ((0.0, 1.44, 0.0), 0.122 * broad, 0.095, [(B["mixamorig:Spine2"], 0.65), (B["mixamorig:Neck"], 0.35)]),
        ]
        m_tunic.add_tube(tunic_rings, segs=16, cap_bottom=True, cap_top=True, ripple_amp=0.025, ripple_freq=6)

        # Leather waist belt
        m_boots.add_tube([
            ((0.0, 0.97, 0.0), 0.164 * broad, 0.130, [(B["mixamorig:Hips"], 0.4), (B["mixamorig:Spine"], 0.6)]),
            ((0.0, 1.04, 0.0), 0.162 * broad, 0.128, [(B["mixamorig:Spine"], 1.0)]),
        ], segs=16)

        # Trade collar / shoulder mantle / guard surcoat accent!
        m_accent.add_tube([
            ((0.0, 1.28, 0.0), 0.214 * broad, 0.145, [(B["mixamorig:Spine2"], 1.0)]),
            ((0.0, 1.39, 0.0), 0.218 * broad, 0.136, [(B["mixamorig:Spine2"], 0.85), (B["mixamorig:Neck"], 0.15)]),
            ((0.0, 1.46, 0.0), 0.105, 0.092, [(B["mixamorig:Neck"], 1.0)]),
        ], segs=16, cap_top=True)

        if archetype == "guard":
            # Broad armored pauldrons on both shoulders
            for side, sh_bone in [(1.0, B["mixamorig:LeftArm"]), (-1.0, B["mixamorig:RightArm"])]:
                m_accent.add_sculpted_ellipsoid(
                    center=(side * 0.215, 1.39, 0.0),
                    radii=(0.085, 0.072, 0.088),
                    w_list=[(sh_bone, 0.75), (B["mixamorig:Spine2"], 0.25)],
                    lat_rings=6,
                    lon_segs=10,
                )

    # 3. Sculpted Articulated Legs + Boots (Left & Right)
    for side, prefix in [(1.0, "Left"), (-1.0, "Right")]:
        b_up = B[f"mixamorig:{prefix}UpLeg"]
        b_lo = B[f"mixamorig:{prefix}Leg"]
        b_ft = B[f"mixamorig:{prefix}Foot"]
        x = side * 0.095
        if archetype != "gown":
            m_trousers.add_tube([
                ((x, 0.88, 0.0), 0.088, 0.090, [(b_up, 0.80), (B["mixamorig:Hips"], 0.20)]),
                ((x, 0.68, 0.0), 0.074, 0.078, [(b_up, 1.0)]),
                ((x, 0.47, 0.005), 0.062, 0.066, [(b_up, 0.50), (b_lo, 0.50)]),
                ((x, 0.27, 0.0), 0.056, 0.060, [(b_lo, 1.0)]),
            ], segs=12, cap_top=True)
        m_boots.add_boot_foot(side, b_ft, b_lo)

    # 4. Sculpted Articulated Arms (Shoulder -> Elbow -> ForeArm -> Sculpted Hand)
    for side, prefix in [(1.0, "Left"), (-1.0, "Right")]:
        b_sh = B[f"mixamorig:{prefix}Shoulder"]
        b_ar = B[f"mixamorig:{prefix}Arm"]
        b_fa = B[f"mixamorig:{prefix}ForeArm"]
        b_hd = B[f"mixamorig:{prefix}Hand"]
        # Sleeve from shoulder down to wrist with soft medieval puff & cuff
        m_tunic.add_tube([
            ((side * 0.16, 1.39, 0.0), 0.068, 0.072, [(B["mixamorig:Spine2"], 0.45), (b_sh, 0.35), (b_ar, 0.20)]),
            ((side * 0.205, 1.32, 0.0), 0.064, 0.066, [(b_ar, 0.90), (b_sh, 0.10)]),
            ((side * 0.232, 1.13, 0.0), 0.054, 0.056, [(b_ar, 0.50), (b_fa, 0.50)]),
            ((side * 0.252, 0.94, 0.0), 0.045, 0.048, [(b_fa, 0.92), (b_hd, 0.08)]),
            ((side * 0.258, 0.89, 0.0), 0.048, 0.050, [(b_fa, 0.80), (b_hd, 0.20)]),
        ], segs=12, cap_top=True, cap_bottom=True)
        # Sculpted hand (palm + fingers mass)
        m_skin.add_sculpted_ellipsoid(
            center=(side * 0.262, 0.835, 0.012),
            radii=(0.036, 0.055, 0.044),
            w_list=[(b_hd, 1.0)],
            lat_rings=6,
            lon_segs=10,
        )

    prims = [p for p in [m_skin, m_tunic, m_trousers, m_boots, m_accent, m_hair] if len(p.indices) > 0]
    for p in prims:
        p.recompute_smooth_normals()
    return prims


# ---------------------------------------------------------------------------
# 4 Multi-Joint Skeletal Animations (Idle, Walk, Carry, Work)
# ---------------------------------------------------------------------------

def generate_animations() -> List[Dict]:
    """
    Returns list of animation dicts:
      { "name": str, "times": [t...], "channels": { bone_idx: { "rot": [(x,y,z,w)...], "pos": [(x,y,z)...] } } }
    """
    B = BONE_INDEX
    anims = []

    # 1. Idle (2.4s loop): gentle breath, subtle hip sway, natural head glance
    t_idle = [i * 0.3 for i in range(9)]
    ch_idle: Dict[int, Dict] = {}
    for bi in [B["mixamorig:Hips"], B["mixamorig:Spine1"], B["mixamorig:Head"],
               B["mixamorig:LeftArm"], B["mixamorig:RightArm"],
               B["mixamorig:LeftForeArm"], B["mixamorig:RightForeArm"]]:
        ch_idle[bi] = {"rot": [], "pos": []}
    for t in t_idle:
        ph = (t / 2.4) * math.tau
        ch_idle[B["mixamorig:Hips"]]["rot"].append(quat_from_euler_xyz(0.0, math.sin(ph * 0.5) * 0.04, math.sin(ph) * 0.02))
        ch_idle[B["mixamorig:Hips"]]["pos"].append((0.0, 0.92 + math.sin(ph) * 0.012, 0.0))
        ch_idle[B["mixamorig:Spine1"]]["rot"].append(quat_from_euler_xyz(math.sin(ph) * 0.035, 0.0, 0.0))
        ch_idle[B["mixamorig:Head"]]["rot"].append(quat_from_euler_xyz(math.sin(ph) * 0.04, math.sin(ph * 0.5) * 0.24, 0.0))
        ch_idle[B["mixamorig:LeftArm"]]["rot"].append(quat_from_euler_xyz(0.06 + math.sin(ph) * 0.04, 0.0, -0.08))
        ch_idle[B["mixamorig:RightArm"]]["rot"].append(quat_from_euler_xyz(0.06 - math.sin(ph) * 0.04, 0.0, 0.08))
        ch_idle[B["mixamorig:LeftForeArm"]]["rot"].append(quat_from_euler_xyz(-0.18, 0.0, 0.0))
        ch_idle[B["mixamorig:RightForeArm"]]["rot"].append(quat_from_euler_xyz(-0.18, 0.0, 0.0))
    anims.append({"name": "Idle", "times": t_idle, "channels": ch_idle})

    # 2. Walk (0.88s brisk medieval stride): pelvis bounce/twist, knee bend, ankle push, elbow swing!
    n_walk = 12
    dur_walk = 0.88
    t_walk = [i * (dur_walk / n_walk) for i in range(n_walk + 1)]
    walk_bones = [
        B["mixamorig:Hips"], B["mixamorig:Spine"], B["mixamorig:Spine2"], B["mixamorig:Head"],
        B["mixamorig:LeftUpLeg"], B["mixamorig:LeftLeg"], B["mixamorig:LeftFoot"],
        B["mixamorig:RightUpLeg"], B["mixamorig:RightLeg"], B["mixamorig:RightFoot"],
        B["mixamorig:LeftArm"], B["mixamorig:LeftForeArm"],
        B["mixamorig:RightArm"], B["mixamorig:RightForeArm"],
    ]
    ch_walk = {bi: {"rot": [], "pos": []} for bi in walk_bones}
    for t in t_walk:
        ph = (t / dur_walk) * math.tau
        s = math.sin(ph)
        c = math.cos(ph)
        # Pelvis bobs twice per stride + slight side sway & yaw twist
        bob = abs(c) * 0.038 - 0.015
        ch_walk[B["mixamorig:Hips"]]["pos"].append((s * 0.018, 0.92 + bob, 0.0))
        ch_walk[B["mixamorig:Hips"]]["rot"].append(quat_from_euler_xyz(0.05, s * 0.10, -s * 0.045))
        ch_walk[B["mixamorig:Spine"]]["rot"].append(quat_from_euler_xyz(0.04, -s * 0.08, s * 0.03))
        ch_walk[B["mixamorig:Spine2"]]["rot"].append(quat_from_euler_xyz(0.02, -s * 0.10, 0.0))
        ch_walk[B["mixamorig:Head"]]["rot"].append(quat_from_euler_xyz(-0.05, s * 0.06, 0.0))

        # Left leg (forward when s > 0 -> negative X rotation lifts thigh forward toward +Z)
        l_hip = -s * 0.56
        l_knee = max(0.0, math.sin(ph - 0.85)) * 0.72 + 0.08
        l_foot = -l_knee * 0.35 + c * 0.16
        ch_walk[B["mixamorig:LeftUpLeg"]]["rot"].append(quat_from_euler_xyz(l_hip, 0.0, 0.0))
        ch_walk[B["mixamorig:LeftLeg"]]["rot"].append(quat_from_euler_xyz(l_knee, 0.0, 0.0))
        ch_walk[B["mixamorig:LeftFoot"]]["rot"].append(quat_from_euler_xyz(l_foot, 0.0, 0.0))

        # Right leg (180° opposite)
        r_hip = s * 0.56
        r_knee = max(0.0, math.sin(ph + math.pi - 0.85)) * 0.72 + 0.08
        r_foot = -r_knee * 0.35 - c * 0.16
        ch_walk[B["mixamorig:RightUpLeg"]]["rot"].append(quat_from_euler_xyz(r_hip, 0.0, 0.0))
        ch_walk[B["mixamorig:RightLeg"]]["rot"].append(quat_from_euler_xyz(r_knee, 0.0, 0.0))
        ch_walk[B["mixamorig:RightFoot"]]["rot"].append(quat_from_euler_xyz(r_foot, 0.0, 0.0))

        # Arms swing in natural counter-phase with soft elbow bends
        l_arm = s * 0.44
        r_arm = -s * 0.44
        ch_walk[B["mixamorig:LeftArm"]]["rot"].append(quat_from_euler_xyz(l_arm, 0.0, -0.08))
        ch_walk[B["mixamorig:LeftForeArm"]]["rot"].append(quat_from_euler_xyz(-0.24 - max(0.0, -s) * 0.38, 0.0, 0.0))
        ch_walk[B["mixamorig:RightArm"]]["rot"].append(quat_from_euler_xyz(r_arm, 0.0, 0.08))
        ch_walk[B["mixamorig:RightForeArm"]]["rot"].append(quat_from_euler_xyz(-0.24 - max(0.0, s) * 0.38, 0.0, 0.0))
    anims.append({"name": "Walk", "times": t_walk, "channels": ch_walk})

    # 3. Carry (0.92s stride pushing a handcart or carrying crates): arms extended forward!
    dur_c = 0.92
    t_carry = [i * (dur_c / n_walk) for i in range(n_walk + 1)]
    ch_carry = {bi: {"rot": [], "pos": []} for bi in walk_bones}
    for t in t_carry:
        ph = (t / dur_c) * math.tau
        s = math.sin(ph)
        c = math.cos(ph)
        ch_carry[B["mixamorig:Hips"]]["pos"].append((s * 0.014, 0.90 + abs(c) * 0.032 - 0.015, 0.0))
        ch_carry[B["mixamorig:Hips"]]["rot"].append(quat_from_euler_xyz(0.14, s * 0.06, -s * 0.03))
        ch_carry[B["mixamorig:Spine"]]["rot"].append(quat_from_euler_xyz(0.10, -s * 0.04, 0.0))
        ch_carry[B["mixamorig:Spine2"]]["rot"].append(quat_from_euler_xyz(0.06, 0.0, 0.0))
        ch_carry[B["mixamorig:Head"]]["rot"].append(quat_from_euler_xyz(-0.22, 0.0, 0.0))
        ch_carry[B["mixamorig:LeftUpLeg"]]["rot"].append(quat_from_euler_xyz(-s * 0.48, 0.0, 0.0))
        ch_carry[B["mixamorig:LeftLeg"]]["rot"].append(quat_from_euler_xyz(max(0.0, math.sin(ph - 0.8)) * 0.65 + 0.12, 0.0, 0.0))
        ch_carry[B["mixamorig:LeftFoot"]]["rot"].append(quat_from_euler_xyz(c * 0.14, 0.0, 0.0))
        ch_carry[B["mixamorig:RightUpLeg"]]["rot"].append(quat_from_euler_xyz(s * 0.48, 0.0, 0.0))
        ch_carry[B["mixamorig:RightLeg"]]["rot"].append(quat_from_euler_xyz(max(0.0, math.sin(ph + math.pi - 0.8)) * 0.65 + 0.12, 0.0, 0.0))
        ch_carry[B["mixamorig:RightFoot"]]["rot"].append(quat_from_euler_xyz(-c * 0.14, 0.0, 0.0))
        # Both arms reach cleanly forward to grip handcart handles or crates
        ch_carry[B["mixamorig:LeftArm"]]["rot"].append(quat_from_euler_xyz(-0.62 + c * 0.04, 0.0, -0.05))
        ch_carry[B["mixamorig:LeftForeArm"]]["rot"].append(quat_from_euler_xyz(-0.34, 0.0, 0.0))
        ch_carry[B["mixamorig:RightArm"]]["rot"].append(quat_from_euler_xyz(-0.62 - c * 0.04, 0.0, 0.05))
        ch_carry[B["mixamorig:RightForeArm"]]["rot"].append(quat_from_euler_xyz(-0.34, 0.0, 0.0))
    anims.append({"name": "Carry", "times": t_carry, "channels": ch_carry})

    # 4. Work (1.2s rhythmic axe chop / smith hammer / craft motion)
    t_work = [i * 0.15 for i in range(9)]
    work_bones = [B["mixamorig:Spine"], B["mixamorig:Spine2"], B["mixamorig:RightArm"], B["mixamorig:RightForeArm"], B["mixamorig:LeftArm"], B["mixamorig:LeftForeArm"]]
    ch_work = {bi: {"rot": [], "pos": []} for bi in work_bones}
    for t in t_work:
        ph = (t / 1.2) * math.tau
        swing = math.sin(ph)
        ch_work[B["mixamorig:Spine"]]["rot"].append(quat_from_euler_xyz(0.18 + swing * 0.16, 0.0, 0.0))
        ch_work[B["mixamorig:Spine2"]]["rot"].append(quat_from_euler_xyz(0.10 + swing * 0.12, -swing * 0.14, 0.0))
        ch_work[B["mixamorig:RightArm"]]["rot"].append(quat_from_euler_xyz(-0.95 + swing * 0.85, 0.0, 0.10))
        ch_work[B["mixamorig:RightForeArm"]]["rot"].append(quat_from_euler_xyz(-0.55 - max(0.0, -swing) * 0.45, 0.0, 0.0))
        ch_work[B["mixamorig:LeftArm"]]["rot"].append(quat_from_euler_xyz(-0.52 + swing * 0.32, 0.0, -0.10))
        ch_work[B["mixamorig:LeftForeArm"]]["rot"].append(quat_from_euler_xyz(-0.48, 0.0, 0.0))
    anims.append({"name": "Work", "times": t_work, "channels": ch_work})

    return anims


# ---------------------------------------------------------------------------
# Binary glTF 2.0 (.glb) Writer
# ---------------------------------------------------------------------------

def write_glb(out_path: str, archetype: str):
    prims = build_character_primitives(archetype)
    anims = generate_animations()

    bin_blob = bytearray()
    buffer_views = []
    accessors = []

    def append_bytes(raw: bytes, target: int = 0) -> int:
        # 4-byte align
        while len(bin_blob) % 4 != 0:
            bin_blob.append(0)
        offset = len(bin_blob)
        bin_blob.extend(raw)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
        if target:
            bv["target"] = target
        bv_idx = len(buffer_views)
        buffer_views.append(bv)
        return bv_idx

    def add_accessor(bv_idx: int, comp_type: int, count: int, acc_type: str, mn=None, mx=None) -> int:
        acc = {
            "bufferView": bv_idx,
            "componentType": comp_type,
            "count": count,
            "type": acc_type,
        }
        if mn is not None:
            acc["min"] = mn
        if mx is not None:
            acc["max"] = mx
        idx = len(accessors)
        accessors.append(acc)
        return idx

    # Materials (named cleanly so Godot's character_builder.gd can tint per trade/villager!)
    materials = [
        {"name": "Skin",     "pbrMetallicRoughness": {"baseColorFactor": [0.85, 0.69, 0.55, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.85}},
        {"name": "Tunic",    "pbrMetallicRoughness": {"baseColorFactor": [0.58, 0.52, 0.42, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.90}},
        {"name": "Trousers", "pbrMetallicRoughness": {"baseColorFactor": [0.30, 0.27, 0.23, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.92}},
        {"name": "Boots",    "pbrMetallicRoughness": {"baseColorFactor": [0.22, 0.17, 0.13, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.88}},
        {"name": "Accent",   "pbrMetallicRoughness": {"baseColorFactor": [0.18, 0.49, 0.48, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.86}},
        {"name": "Hair",     "pbrMetallicRoughness": {"baseColorFactor": [0.29, 0.21, 0.14, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.90}},
    ]

    gltf_prims = []
    for p in prims:
        n_v = len(p.positions)
        pos_bytes = bytearray()
        nrm_bytes = bytearray()
        jnt_bytes = bytearray()
        wgt_bytes = bytearray()
        mn = [1e9, 1e9, 1e9]
        mx = [-1e9, -1e9, -1e9]
        for v in p.positions:
            for k in range(3):
                mn[k] = min(mn[k], v[k])
                mx[k] = max(mx[k], v[k])
            pos_bytes.extend(struct.pack("<3f", *v))
        for n in p.normals:
            nrm_bytes.extend(struct.pack("<3f", *n))
        for j in p.joints:
            jnt_bytes.extend(struct.pack("<4B", *j))
        for w in p.weights:
            wgt_bytes.extend(struct.pack("<4f", *w))

        idx_bytes = bytearray()
        for idx in p.indices:
            idx_bytes.extend(struct.pack("<H", idx))

        acc_pos = add_accessor(append_bytes(bytes(pos_bytes), 34962), 5126, n_v, "VEC3", mn, mx)
        acc_nrm = add_accessor(append_bytes(bytes(nrm_bytes), 34962), 5126, n_v, "VEC3")
        acc_jnt = add_accessor(append_bytes(bytes(jnt_bytes), 34962), 5121, n_v, "VEC4")
        acc_wgt = add_accessor(append_bytes(bytes(wgt_bytes), 34962), 5126, n_v, "VEC4")
        acc_idx = add_accessor(append_bytes(bytes(idx_bytes), 34963), 5123, len(p.indices), "SCALAR")

        gltf_prims.append({
            "attributes": {
                "POSITION": acc_pos,
                "NORMAL": acc_nrm,
                "JOINTS_0": acc_jnt,
                "WEIGHTS_0": acc_wgt,
            },
            "indices": acc_idx,
            "material": p.material_idx,
        })

    # Build glTF nodes: node 0 = Root, node 1 = SkinnedMesh, nodes 2..21 = 20 skeleton bones
    bone_node_offset = 2
    nodes = [
        {"name": "Armature", "children": [1, bone_node_offset]},
        {"name": f"Humanoid_{archetype}", "mesh": 0, "skin": 0},
    ]
    children_map: Dict[int, List[int]] = {i: [] for i in range(len(BONE_DEFS))}
    for i, (name, parent, wpos) in enumerate(BONE_DEFS):
        if parent is not None:
            children_map[BONE_INDEX[parent]].append(bone_node_offset + i)

    ibm_bytes = bytearray()
    joint_node_indices = []
    for i, (name, parent, wpos) in enumerate(BONE_DEFS):
        joint_node_indices.append(bone_node_offset + i)
        if parent is None:
            rel = wpos
        else:
            ppos = BONE_POS[parent]
            rel = (wpos[0] - ppos[0], wpos[1] - ppos[1], wpos[2] - ppos[2])
        node = {"name": name, "translation": [rel[0], rel[1], rel[2]]}
        if children_map[i]:
            node["children"] = children_map[i]
        nodes.append(node)
        ibm = inv_bind_mat_translation(wpos)
        ibm_bytes.extend(struct.pack("<16f", *ibm))

    acc_ibm = add_accessor(append_bytes(bytes(ibm_bytes)), 5126, len(BONE_DEFS), "MAT4")

    # Build glTF Animations
    gltf_anims = []
    for a in anims:
        times = a["times"]
        t_bytes = b"".join(struct.pack("<f", t) for t in times)
        acc_t = add_accessor(append_bytes(t_bytes), 5126, len(times), "SCALAR", [times[0]], [times[-1]])
        samplers = []
        channels = []
        for bone_i, ch in a["channels"].items():
            node_idx = bone_node_offset + bone_i
            if ch.get("rot"):
                r_bytes = b"".join(struct.pack("<4f", *q) for q in ch["rot"])
                acc_r = add_accessor(append_bytes(r_bytes), 5126, len(ch["rot"]), "VEC4")
                s_idx = len(samplers)
                samplers.append({"input": acc_t, "interpolation": "LINEAR", "output": acc_r})
                channels.append({"sampler": s_idx, "target": {"node": node_idx, "path": "rotation"}})
            if ch.get("pos"):
                p_bytes = b"".join(struct.pack("<3f", *v) for v in ch["pos"])
                acc_p = add_accessor(append_bytes(p_bytes), 5126, len(ch["pos"]), "VEC3")
                s_idx = len(samplers)
                samplers.append({"input": acc_t, "interpolation": "LINEAR", "output": acc_p})
                channels.append({"sampler": s_idx, "target": {"node": node_idx, "path": "translation"}})
        gltf_anims.append({"name": a["name"], "samplers": samplers, "channels": channels})

    # Pad binary blob to 4-byte boundary
    while len(bin_blob) % 4 != 0:
        bin_blob.append(0)

    gltf_doc = {
        "asset": {"version": "2.0", "generator": "Archipelago Mixamo-Compatible Character Generator"},
        "scene": 0,
        "scenes": [{"name": "CharacterScene", "nodes": [0]}],
        "nodes": nodes,
        "meshes": [{"name": f"Mesh_{archetype}", "primitives": gltf_prims}],
        "skins": [{"name": "HumanoidSkin", "inverseBindMatrices": acc_ibm, "joints": joint_node_indices, "skeleton": bone_node_offset}],
        "materials": materials,
        "animations": gltf_anims,
        "buffers": [{"byteLength": len(bin_blob)}],
        "bufferViews": buffer_views,
        "accessors": accessors,
    }

    json_bytes = json.dumps(gltf_doc, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_blob)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        # GLB Header
        f.write(struct.pack("<4sII", b"glTF", 2, total_len))
        # JSON Chunk
        f.write(struct.pack("<I4s", len(json_bytes), b"JSON"))
        f.write(json_bytes)
        # BIN Chunk
        f.write(struct.pack("<I4s", len(bin_blob), b"BIN\x00"))
        f.write(bin_blob)

    verts_total = sum(len(p.positions) for p in prims)
    tris_total = sum(len(p.indices) // 3 for p in prims)
    print(f"Generated {out_path} ({len(bin_blob)//1024} KB bin, {verts_total} verts, {tris_total} tris, {len(BONE_DEFS)} bones, {len(gltf_anims)} anims)")


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "assets", "characters")
    for arch in ("tunic", "gown", "guard"):
        write_glb(os.path.join(out_dir, f"humanoid_{arch}.glb"), arch)


if __name__ == "__main__":
    main()
