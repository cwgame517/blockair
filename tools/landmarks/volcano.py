"""화산 랜드마크에 분화구와 마그마 줄기를 판다 (landmark1).

원작 맵에서 가져온 화산 모양(Volcano.luau, tools/original_map/convert.py)은 그대로 두고,
꼭대기를 그릇 모양으로 파서 바닥을 빛나는 마그마(Themes.BLOCKS magma, Neon)로 채우고,
분화구 가장자리에서 비탈을 따라 흘러내리는 마그마 줄기 몇 개를 그린다.
게임은 마그마 칸 중 가장 높은 곳을 찾아 연기·불꽃 이펙트를 단다 (client/controllers/ThemeFxController).

원작 화산이 다시 필요하면 먼저 convert.py 로 Volcano 를 만들고 이 도구를 한 번 돌린다
(이미 판 화산에 또 돌리면 마그마가 있어서 그냥 끝난다).
  python tools/original_map/convert.py Map_97.bytes --name Volcano --crop 137 72 216 166 --y0 10
  python tools/landmarks/volcano.py
"""
import math
import pathlib
import random
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import common  # noqa: E402

B = common.ids()
MAGMA = B["magma"]
ROCK = B["paint_DarkRed"]
DARK = B["basalt"]

v, bury = common.load("Volcano")
if (v == MAGMA).any():
    print("이미 분화구가 있습니다. 끝")
    common.preview("Volcano", v)
    sys.exit(0)
W, D, H = v.shape
nz = v != 0
top = np.where(nz.any(2), H - 1 - np.argmax(nz[:, :, ::-1], axis=2), -1)

# 꼭대기 근처(가장 높은 곳에서 2칸 안)의 가운데를 분화구 중심으로
peak = int(top.max())
pts = np.argwhere(top >= peak - 2)
cx, cz = pts[:, 0].mean(), pts[:, 1].mean()
R = 5.0
floor = peak - 5
rng = random.Random(7)

# 1) 가장자리 둔덕 (한 칸 높이, 어두운 돌)
for x in range(W):
    for z in range(D):
        d = math.hypot(x - cx, z - cz)
        if R - 0.5 < d <= R + 1.2 and top[x, z] >= peak - 3:
            y = min(H - 1, top[x, z] + 1)
            v[x, z, y] = DARK
# 2) 그릇 모양으로 파기 + 바닥 마그마 2층
for x in range(W):
    for z in range(D):
        d = math.hypot(x - cx, z - cz)
        if d <= R:
            fy = int(floor + (d / R) ** 2 * 4)
            v[x, z, fy + 1 :] = 0
            if v[x, z, fy] == 0:
                continue
            v[x, z, fy] = MAGMA
            if fy > 0:
                v[x, z, fy - 1] = MAGMA

# 3) 흘러내리는 마그마 줄기: 가장자리에서 바깥으로, 낮은 쪽을 따라
nz = v != 0
top = np.where(nz.any(2), H - 1 - np.argmax(nz[:, :, ::-1], axis=2), -1)
base = int(np.percentile(top[top >= 0], 30))
for ang in (200, 320, 80):
    a = math.radians(ang + rng.uniform(-15, 15))
    x, z = cx + math.cos(a) * (R + 1), cz + math.sin(a) * (R + 1)
    for _ in range(40):
        ix, iz = int(round(x)), int(round(z))
        if not (0 <= ix < W and 0 <= iz < D) or top[ix, iz] < 0 or top[ix, iz] <= base + 1:
            break
        v[ix, iz, top[ix, iz]] = MAGMA
        if rng.random() < 0.35:  # 가끔 옆으로 한 칸 넓게
            jx, jz = ix + rng.choice((-1, 1)), iz
            if 0 <= jx < W and top[jx, jz] >= 0:
                v[jx, jz, top[jx, jz]] = MAGMA
        # 다음 칸: 바깥 방향 + 가장 낮은 이웃 쪽으로 조금
        best = None
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                if dx == 0 and dz == 0:
                    continue
                nx, nz2 = ix + dx, iz + dz
                if 0 <= nx < W and 0 <= nz2 < D and top[nx, nz2] >= 0:
                    out = dx * math.cos(a) + dz * math.sin(a)
                    if out <= 0:
                        continue
                    score = top[nx, nz2] - out * 1.5
                    if best is None or score < best[0]:
                        best = (score, dx, dz)
        if best is None:
            break
        x, z = ix + best[1], iz + best[2]

common.write("Volcano", v, bury=bury,
             note="원작 volcano2.bytes (x 137~216, z 72~166, 높이 10~, 1/2 크기) + tools/landmarks/volcano.py 분화구·마그마")
common.preview("Volcano", v)
