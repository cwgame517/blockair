"""동화 궁전 랜드마크 만들기 (원작 맵 변환 대신 새로 그린 것).

참고 모습: 동화책·놀이공원 성 (노이슈반슈타인풍) — 흰 성벽, 뾰족한 분홍·파랑 원뿔 지붕 탑,
가운데 높은 탑, 금색 꼭대기 장식, 분홍 깃발, 앞마당 분수, 앞 계단과 성문.

섬 칸(4스터드) 크기에 맞춰 처음부터 그렸다 (원작 맵을 줄이면 뭉개지는 문제를 피함).
높이 33칸(132스터드). 서바이벌 천장(땅 위 150스터드) 아래.

사용법 (저장소 맨 위 폴더에서, 파이썬 3 + numpy, 미리보기는 pillow)
  python tools/landmarks/palace.py
만들어지는 것
  src/shared/Config/Landmarks/Palace.luau
  tools/landmarks/out/Palace.png (미리보기)
"""
import pathlib
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import common  # noqa: E402

B = common.ids()
WALL = B["palace_wall"]
PINK = B["palace_roof"]
BLUE = B["palace_roof2"]
GOLD = B["palace_gold"]
GLASS = B["palace_window"]
BASE = B["marble"]
DOOR = B["paint_DarkBrown"]
FLAG = B["paint_Deeppink"]
WATER = B["paint_LightSkyblue"]

W, D, H = 40, 37, 33
v = np.zeros((W, D, H), dtype=np.uint8)  # [x, z, y]


def box(x0, x1, z0, z1, y0, y1, b):
    v[x0 : x1 + 1, z0 : z1 + 1, y0 : y1 + 1] = b


def disk(cx, cz, r, y, b, hollow=False):
    for x in range(int(cx - r - 1), int(cx + r + 2)):
        for z in range(int(cz - r - 1), int(cz + r + 2)):
            if 0 <= x < W and 0 <= z < D and 0 <= y < H:
                d = ((x - cx) ** 2 + (z - cz) ** 2) ** 0.5
                if d <= r + 0.35 and (not hollow or d > r - 1.05):
                    v[x, z, y] = b


def tower(cx, cz, r, y0, y1, roof, roof_h, flag=True, windows=(), flag_dir=1, slim=1.25):
    """둥근 탑 + 원뿔 지붕(처마 1칸) + 금 꼭대기 + 깃발."""
    for y in range(y0, y1 + 1):
        disk(cx, cz, r, y, WALL)
    disk(cx, cz, r + 0.6, y1, GOLD, hollow=True)  # 지붕 밑 금 띠
    for wy in windows:  # 네 방향 창
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            x, z = int(round(cx + dx * r)), int(round(cz + dz * r))
            if 0 <= x < W and 0 <= z < D:
                v[x, z, wy] = GLASS
                v[x, z, wy + 1] = GLASS
    rr = r + 1.0
    for i in range(roof_h):
        t = i / roof_h
        disk(cx, cz, rr * (1 - t) ** slim, y1 + 1 + i, roof)
    tip = y1 + 1 + roof_h
    if tip < H:
        v[int(cx), int(cz), tip] = GOLD
    if flag and tip + 2 < H:
        v[int(cx), int(cz), tip + 1] = GOLD
        v[int(cx), int(cz), tip + 2] = GOLD
        fx = int(cx) + flag_dir
        if 0 <= fx < W and 0 <= fx + flag_dir < W:
            v[fx, int(cz), tip + 2] = FLAG
            v[fx + flag_dir, int(cz), tip + 2] = FLAG
            v[fx, int(cz), tip + 1] = FLAG


# 1) 받침(대리석 2층) + 앞 계단 (z 작은 쪽이 앞)
box(1, 38, 4, 36, 0, 1, BASE)
for s in range(3):
    box(15, 24, 1 + s, 3, 0, s - 1 if s > 0 else 0, BASE)
box(15, 24, 1, 3, 0, 0, BASE)
box(15, 24, 2, 3, 1, 1, BASE)

# 2) 성벽 (안마당 둘레) + 성가퀴
X0, X1, Z0, Z1 = 4, 35, 7, 33
for y in range(2, 10):
    box(X0, X1, Z0, Z0, y, y, WALL)
    box(X0, X1, Z1, Z1, y, y, WALL)
    box(X0, X0, Z0, Z1, y, y, WALL)
    box(X1, X1, Z0, Z1, y, y, WALL)
for x in range(X0, X1 + 1):
    if x % 2 == 0:
        v[x, Z0, 10] = WALL
        v[x, Z1, 10] = WALL
for z in range(Z0, Z1 + 1):
    if z % 2 == 0:
        v[X0, z, 10] = WALL
        v[X1, z, 10] = WALL
# 성벽 창 (작은 아치 창)
for x in range(7, 33, 4):
    if not 15 <= x <= 24:
        v[x, Z0, 6] = GLASS
        v[x, Z0, 7] = GLASS
for z in range(11, 31, 4):
    v[X0, z, 6] = GLASS
    v[X0, z, 7] = GLASS
    v[X1, z, 6] = GLASS
    v[X1, z, 7] = GLASS

# 3) 성문: 아치 모양 나무 문 + 금 테두리, 문 위 분홍 차양
box(18, 21, Z0, Z0, 2, 6, DOOR)
v[18, Z0, 6] = WALL
v[21, Z0, 6] = WALL
box(19, 20, Z0, Z0, 7, 7, DOOR)
for x, y in ((17, 2), (17, 3), (17, 4), (17, 5), (22, 2), (22, 3), (22, 4), (22, 5), (18, 6), (21, 6), (19, 8), (20, 8)):
    v[x, Z0, y] = GOLD
box(17, 22, Z0 - 1, Z0 - 1, 9, 9, PINK)

# 4) 안마당 분수 (성문과 본관 사이)
disk(19.5, 11.5, 2.2, 2, BASE)
disk(19.5, 11.5, 1.3, 2, WATER)
v[19:21, 11:13, 3] = BASE
v[19:21, 11:13, 4] = WATER

# 5) 본관: 흰 벽 + 창 두 줄 + 분홍 박공지붕 (x 방향 용마루)
KX0, KX1, KZ0, KZ1 = 10, 29, 15, 30
box(KX0, KX1, KZ0, KZ1, 2, 10, WALL)
box(KX0, KX1, KZ0, KZ0, 10, 10, GOLD)
box(KX0, KX1, KZ1, KZ1, 10, 10, GOLD)
for y in (4, 5, 7, 8):
    for x in range(KX0 + 2, KX1 - 1, 3):
        v[x, KZ0, y] = GLASS
        v[x, KZ1, y] = GLASS
    for z in range(KZ0 + 2, KZ1 - 1, 3):
        v[KX0, z, y] = GLASS
        v[KX1, z, y] = GLASS
# 본관 정문 (안마당 쪽)
box(18, 21, KZ0, KZ0, 2, 5, DOOR)
box(19, 20, KZ0, KZ0, 6, 6, DOOR)
half = (KZ1 - KZ0 + 2) / 2
for i in range(5):  # 다섯 층만 (가운데 탑이 지붕 위로 잘 보이게)
    za, zb = int(KZ0 - 1 + i), int(KZ1 + 1 - i)
    if za > zb:
        break
    box(KX0 - 1, KX1 + 1, za, zb, 11 + i, 11 + i, PINK)
# 앞쪽 지붕창 3개 (작은 박공)
for cx in (13, 26):
    box(cx - 1, cx + 1, KZ0 - 1, KZ0 + 1, 11, 12, WALL)
    v[cx, KZ0 - 1, 11] = GLASS
    v[cx, KZ0 - 1, 12] = GLASS
    box(cx - 2, cx + 2, KZ0 - 2, KZ0 + 2, 13, 13, PINK)
    box(cx - 1, cx + 1, KZ0 - 2, KZ0 + 2, 14, 14, PINK)
    v[cx, KZ0 - 2:KZ0 + 3, 15] = PINK

# 6) 가운데 큰 탑 (본관 뒤쪽 가운데) — 발코니 금 테 + 높은 분홍 원뿔
CX, CZ = 19.5, 24.5
tower(CX, CZ, 3.6, 2, 21, PINK, 9, flag=False, windows=(16, 19), slim=1.0)
disk(CX, CZ, 4.7, 18, GOLD, hollow=True)  # 발코니
v[int(CX), int(CZ), 32] = GOLD  # 첨탑 끝

# 7) 본관 앞 모서리 작은 탑 둘 (파랑)
tower(KX0, KZ0, 2.0, 2, 15, BLUE, 6, flag=False, windows=(8, 12))
tower(KX1, KZ0, 2.0, 2, 15, BLUE, 6, flag=False, windows=(8, 12))

# 8) 성벽 네 모서리 탑 (파랑, 깃발) + 성문 양옆 작은 탑 (분홍)
for (cx, cz, fd) in ((X0, Z0, -1), (X1, Z0, 1), (X0, Z1, -1), (X1, Z1, 1)):
    tower(cx, cz, 3.0, 2, 12, BLUE, 7, flag=True, windows=(6, 10), flag_dir=fd)
for cx in (15, 24):
    tower(cx, Z0, 1.8, 2, 11, PINK, 4, flag=False, windows=(7,))

common.write("Palace", v, bury=1, note="tools/landmarks/palace.py 로 새로 그린 동화 궁전 (노이슈반슈타인풍 동화 성)")
common.preview("Palace", v)
