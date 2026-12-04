"""제작사 비행기 특별 모양(동물·탈것) 블록 모형 만들기.

python tools/catalog_shapes/gen.py            → src/shared/Config/CatalogShapes.luau 를 새로 쓴다
python tools/catalog_shapes/gen.py --preview  → 그림도 tools/catalog_shapes/preview/ 에 (matplotlib 필요)

좌표는 칸 단위 (x 오른쪽, y 위, -z 앞=기수). 겉면 칸만 남긴다 (속은 안 보이니 칸 수를 아낌).
seat: 아바타가 앉는 칸 (비어 있어야 함). 그 바로 아래 칸이 중심(core) 칸.
모양을 고치려면 아래 함수만 바꾸고 다시 돌리면 된다.
"""
import math
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "src", "shared", "Config", "CatalogShapes.luau")


class Model:
    def __init__(self):
        self.v = {}

    def set(self, x, y, z, col):
        self.v[(x, y, z)] = col

    def sym(self, x, y, z, col):
        self.set(x, y, z, col)
        self.set(-x, y, z, col)

    def clear(self, x, y, z):
        self.v.pop((x, y, z), None)

    def box(self, x0, x1, y0, y1, z0, z1, col):
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                for z in range(z0, z1 + 1):
                    self.set(x, y, z, col)

    def ell(self, cx, cy, cz, rx, ry, rz, col, when=None):
        for x in range(math.floor(cx - rx), math.ceil(cx + rx) + 1):
            for y in range(math.floor(cy - ry), math.ceil(cy + ry) + 1):
                for z in range(math.floor(cz - rz), math.ceil(cz + rz) + 1):
                    d = ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 + ((z - cz) / rz) ** 2
                    if d <= 1.0 and (when is None or when(x, y, z)):
                        self.set(x, y, z, col)

    def paint(self, col, when):
        for k in list(self.v):
            if when(*k):
                self.v[k] = col

    def hollow(self):
        keep = {}
        for (x, y, z), c in self.v.items():
            n = [(x + 1, y, z), (x - 1, y, z), (x, y + 1, z), (x, y - 1, z), (x, y, z + 1), (x, y, z - 1)]
            if not all(k in self.v for k in n):
                keep[(x, y, z)] = c
        self.v = keep


# ── 동물 ────────────────────────────────────────────────────────────────
def pig():
    m = Model()
    PINK, DEEP, DARK, WHITE, BLACK = "#F5A7BA", "#E07A96", "#B2506C", "#FFFFFF", "#24242A"
    m.ell(0, 0, 0, 3.6, 3.1, 5.4, PINK)  # 몸통
    m.box(-1, 1, -1, 0, -7, -6, DEEP)  # 코
    m.sym(1, 0, -7, DARK)  # 콧구멍
    m.sym(1, -1, -7, DEEP)
    m.set(0, 0, -7, DEEP)
    m.sym(2, 1, -5, BLACK)  # 눈
    m.sym(2, 2, -5, WHITE)
    for y, x in ((3, 2), (4, 2), (4, 3)):  # 귀
        m.sym(x, y, -3, DEEP)
    m.sym(3, 3, -3, DEEP)
    for x in (2,):
        for z in (-3, 3):  # 다리
            m.box(x, x, -4, -3, z, z, DEEP)
            m.box(-x, -x, -4, -3, z, z, DEEP)
            m.sym(x, -5, z, DARK)
    for y, z in ((1, 6), (2, 6), (2, 7), (1, 7)):  # 꼬불 꼬리
        m.set(0, y, z, DEEP)
    m.set(0, 3, 7, DEEP)
    for x in range(4, 8):  # 하얀 날개 (나는 돼지)
        for z in range(-1, 2 - (x - 4) // 2):
            m.sym(x, 1 + (x - 4) // 2, z, WHITE)
    m.hollow()
    return m, (0, 4, 0)


def whale():
    m = Model()
    BLUE, BELLY, DEEP, BLACK, SPRAY = "#3D7FD9", "#E6F0FF", "#2A5DAA", "#1E1E26", "#9EDCFF"
    m.ell(0, 0, 0, 3.3, 3.2, 8.2, BLUE)
    m.paint(BELLY, lambda x, y, z: y <= -2 and z < 6)
    for z in range(8, 11):  # 꼬리 자루
        m.box(-1, 1, -1, 0, z, z, BLUE)
    for x in range(0, 6):  # 꼬리지느러미 (가로)
        for z in range(10 + x // 2, 13 + x // 3):
            m.sym(x, 0, z, DEEP)
    for x in range(3, 7):  # 가슴지느러미
        for z in range(-2, 1 - (x - 3) // 2):
            m.sym(x, -2, z, DEEP)
    m.sym(3, 0, -5, BLACK)  # 눈
    m.sym(3, 1, -5, "#FFFFFF")
    for x in range(-2, 3):  # 입 선
        m.set(x, -1, -8, DEEP)
    for y in range(4, 7):  # 물 뿜기
        m.set(0, y, -3, SPRAY)
    m.sym(1, 7, -3, SPRAY)
    m.sym(2, 6, -3, SPRAY)
    m.set(0, 7, -2, SPRAY)
    m.set(0, 7, -4, SPRAY)
    m.hollow()
    return m, (0, 4, 1)


def duck():
    m = Model()
    YEL, ORA, BLACK, WHITE, DEEP = "#FFD43B", "#FF8A1E", "#222228", "#FFFFFF", "#F2B705"
    m.ell(0, 0, 0.5, 3.4, 2.6, 4.6, YEL)  # 몸통
    m.ell(0, 4, -3, 2.3, 2.3, 2.3, YEL)  # 머리
    m.box(0, 0, 1, 2, -3, -2, YEL)  # 목
    m.box(-1, 1, 3, 3, -6, -5, ORA)  # 부리
    m.box(-1, 1, 4, 4, -5, -5, ORA)
    m.sym(2, 5, -4, BLACK)  # 눈
    m.sym(2, 6, -4, WHITE)
    for x in range(3, 6):  # 날개
        for z in range(-1, 3 - (x - 3)):
            m.sym(x, 1, z, DEEP)
    m.box(0, 0, 1, 3, 5, 5, YEL)  # 꼬리 깃
    m.set(0, 3, 6, YEL)
    m.sym(1, -3, 0, ORA)  # 발
    m.sym(1, -3, -1, ORA)
    m.hollow()
    return m, (0, 3, 2)


# ── 탈것 ────────────────────────────────────────────────────────────────
def robot():
    m = Model()
    METAL, DARK, BLUE, RED, EYE, JET = "#B7C0CC", "#5A6170", "#3D7FD9", "#E04848", "#FFE14D", "#FF8A1E"
    # 엎드려 나는 자세 (슈퍼히어로처럼): 머리가 앞, 다리가 뒤
    m.box(-3, 3, -2, 1, -3, 4, METAL)  # 몸통
    m.box(-2, 2, 2, 2, -2, 3, BLUE)  # 등판 (가슴)
    m.box(-2, 2, -1, 2, -7, -4, METAL)  # 머리 (몸보다 조금 위로)
    m.box(-2, 2, 0, 1, -8, -8, DARK)  # 얼굴판
    m.sym(1, 1, -8, EYE)  # 눈
    m.set(0, 3, -6, RED)  # 안테나
    m.set(0, 4, -6, RED)
    m.box(-1, 1, -1, -1, -8, -8, DARK)  # 입
    for x in (4, 5):  # 팔 (앞으로 쭉)
        m.box(x, x, 0, 0, -9, 2, METAL)
        m.box(-x, -x, 0, 0, -9, 2, METAL)
    m.sym(4, 0, -10, RED)
    m.sym(5, 0, -10, RED)
    m.sym(4, 1, 0, RED)  # 어깨
    m.sym(5, 1, 0, RED)
    for x in (1, 2):  # 다리 (뒤로)
        m.box(x, x, -1, 0, 5, 11, METAL)
        m.box(-x, -x, -1, 0, 5, 11, METAL)
    m.box(1, 2, -1, 0, 12, 12, DARK)  # 발 (분사구)
    m.box(-2, -1, -1, 0, 12, 12, DARK)
    m.sym(1, -1, 13, JET)
    m.sym(2, -1, 13, JET)
    m.box(-1, 1, -1, -1, -3, 4, DARK)  # 배 줄
    m.clear(0, 2, 0)  # 조종석 자리
    m.hollow()
    return m, (0, 2, 0)


def car():
    m = Model()
    RED, DARK, GLASS, TIRE, RIM, LIGHT, TAIL = "#E33B3B", "#9E2222", "#9ED8FF", "#26262C", "#C8CCD4", "#FFF2A8", "#FF3B3B"
    m.box(-3, 3, -1, 0, -7, 7, RED)  # 차체
    m.box(-3, 3, 1, 1, -7, -3, RED)  # 보닛
    m.box(-3, 3, 1, 1, 3, 7, RED)  # 트렁크
    m.box(-3, 3, 2, 2, 5, 7, DARK)  # 스포일러 받침
    m.box(-4, 4, 3, 3, 6, 7, DARK)  # 뒤 날개(스포일러)
    m.box(-3, 3, 2, 2, -2, -2, GLASS)  # 앞 유리
    m.box(-3, 3, 3, 3, -1, -1, GLASS)
    m.box(-3, -3, 1, 2, -2, 2, RED)  # 옆 문
    m.box(3, 3, 1, 2, -2, 2, RED)
    for z in (-5, 5):  # 바퀴 (날 때는 옆으로 접힌 느낌)
        m.box(4, 4, -2, 0, z - 1, z + 1, TIRE)
        m.box(-4, -4, -2, 0, z - 1, z + 1, TIRE)
        m.sym(4, -1, z, RIM)
    m.sym(2, 0, -8, LIGHT)  # 전조등
    m.sym(3, 0, -8, LIGHT)
    m.box(-1, 1, -1, -1, -8, -8, DARK)  # 그릴
    m.sym(2, 0, 8, TAIL)  # 미등
    m.sym(3, 0, 8, TAIL)
    m.box(-3, 3, -2, -2, -6, 6, DARK)  # 바닥
    m.hollow()
    # 지붕 없는 오픈카: 조종석 자리를 비운다
    for x in range(-2, 3):
        for z in range(-1, 3):
            for y in (1, 2):
                m.clear(x, y, z)
    for x in range(-2, 3):
        for z in range(-1, 3):
            m.set(x, 0, z, DARK)  # 실내 바닥
    return m, (0, 1, 1)


def balloon():
    m = Model()
    BASKET, ROPE, BURN = "#8B5A2B", "#5C3A1A", "#FF8A1E"
    STRIPES = ["#E04848", "#FF8A1E", "#FFD43B", "#3DBE5B", "#3D7FD9", "#8E5BD9"]
    cy = 9
    m.ell(0, cy, 0, 5.2, 5.6, 5.2, "#FFFFFF")
    # 세로 줄무늬 (경도로 6색)

    def stripe(x, y, z):
        a = math.atan2(z, x)
        return STRIPES[int(((a + math.pi) / (2 * math.pi)) * 12) % len(STRIPES)]

    for k in list(m.v):
        m.v[k] = stripe(k[0], k[1], k[2])
    m.box(-1, 1, 3, 3, -1, 1, "#E04848")  # 풍선 아래 입구
    m.set(0, 4, 0, BURN)  # 버너 불
    for x, z in ((2, 2), (2, -2), (-2, 2), (-2, -2)):  # 밧줄
        for y in (1, 2, 3):
            m.set(x, y, z, ROPE)
    m.box(-2, 2, -1, 0, -2, 2, BASKET)  # 바구니
    m.hollow()
    for x in range(-1, 2):  # 바구니 속을 비움 (사람이 탐)
        for z in range(-1, 2):
            m.clear(x, 0, z)
    m.box(-1, 1, -1, -1, -1, 1, BASKET)
    return m, (0, 0, 0)


# ── 원작 비행기 (data/original/planes/*.bytes) ─────────────────────────────
# 원작 비행기 저장 파일 = zlib → BSON { SELLWIDTH 32, Colorversion 1, block(32×32×32 칸 × 4바이트), ... }
# 칸 번호 c = (y*32 + a)*32 + b : y 위쪽, a 좌우(날개), b 앞뒤(작을수록 꼬리). 4바이트 = (블록, 모양?, 0, 색 번호)
# 모양 바이트는 아직 풀지 못해 모두 사각형으로 옮긴다. 색 번호 → 색은 원작 그림을 보고 맞춘 임시값 (원작 색표를 받으면 교체)
ORIGINAL_DIR = os.path.join(ROOT, "data", "original", "planes")
ORIGINAL_COLORS = {
    0: "#EEF1F4",  # 칠하지 않음 (흰색)
    2: "#26262A",  # 검정
    8: "#F07A1A",  # 주황
    9: "#F2B33A",  # 귤색
    12: "#4E5258",  # 짙은 회색
    13: "#C8CCD2",  # 밝은 회색
    14: "#8E9296",  # 회색
    32: "#3C3E44",  # 짙은 회색
    37: "#E6ECF2",  # 흰색
    39: "#6E7074",  # 회색
}
ORIGINAL_DEFAULT_COLOR = "#B0B4BA"


def _bson(d, i=4):
    import struct

    out = {}
    while i < len(d) - 1 and d[i] != 0:
        t = d[i]
        i += 1
        j = d.index(0, i)
        k = d[i:j].decode("latin1")
        i = j + 1
        if t == 0x10:
            v = struct.unpack_from("<i", d, i)[0]
            i += 4
        elif t in (0x12, 0x01):
            v = struct.unpack_from("<q" if t == 0x12 else "<d", d, i)[0]
            i += 8
        elif t == 0x02:
            n = struct.unpack_from("<i", d, i)[0]
            v = d[i + 4 : i + 3 + n].decode("utf8", "replace")
            i += 4 + n
        elif t == 0x05:
            n = struct.unpack_from("<i", d, i)[0]
            v = d[i + 5 : i + 5 + n]
            i += 5 + n
        elif t == 0x08:
            v = d[i]
            i += 1
        elif t in (3, 4):
            n = struct.unpack_from("<i", d, i)[0]
            v = _bson(d[i : i + n])
            i += n
        else:
            raise ValueError(f"BSON 형식 {t}")
        out[k] = v
    return out


def original(fname):
    import zlib

    def build():
        raw = open(os.path.join(ORIGINAL_DIR, fname + ".bytes"), "rb").read()
        doc = _bson(zlib.decompress(raw))
        w = doc.get("SELLWIDTH", 32)
        b = doc["block"]
        cells = {}
        for c in range(w * w * w):
            q = b[c * 4 : c * 4 + 4]
            if q[0]:
                y, a, z = c // (w * w), (c // w) % w, c % w
                cells[(a, y, z)] = ORIGINAL_COLORS.get(q[3], ORIGINAL_DEFAULT_COLOR)
        xs = [k[0] for k in cells]
        ys = [k[1] for k in cells]
        zs = [k[2] for k in cells]
        ac = round((min(xs) + max(xs)) / 2)
        zc = round((min(zs) + max(zs)) / 2)
        y0 = min(ys)
        m = Model()
        for (a, y, z), col in cells.items():
            # 원작 b 가 클수록 앞 → 우리 -z 가 앞
            m.set(a - ac, y - y0, zc - z, col)
        # 조종석: 가운데 줄(x 0)에서 가장 높은 칸 위. 같은 높이면 가운데에 가까운 칸
        mid = [k for k in m.v if k[0] == 0]
        top = max(k[1] for k in mid)
        best = min((k for k in mid if k[1] == top), key=lambda k: abs(k[2]))
        m.hollow()
        if (best[0], best[1], best[2]) not in m.v:
            m.set(*best, ORIGINAL_DEFAULT_COLOR)
        return m, (0, best[1] + 1, best[2])

    return build


SHAPES = [
    ("pig", "돼지", pig),
    ("whale", "고래", whale),
    ("duck", "오리", duck),
    ("robot", "로봇", robot),
    ("car", "자동차", car),
    ("balloon", "열기구", balloon),
    ("orig_store16", "원작 Store16", original("Store16")),
    ("orig_store20", "원작 Store20", original("Store20")),
    ("orig_store26", "원작 Store26_3", original("Store26_3")),
    ("orig_shop3", "원작 Shop_3", original("Shop_3")),
]


def check(name, m, seat):
    sx, sy, sz = seat
    assert (sx, sy, sz) not in m.v, f"{name}: 조종석 칸이 막혀 있음"
    if (sx, sy - 1, sz) not in m.v:
        raise SystemExit(f"{name}: 조종석 아래 중심 칸이 없음")
    n = len(m.v)
    assert n <= 500, f"{name}: 칸이 너무 많음 {n}"
    return n


def emit(models):
    lines = [
        "--!strict",
        "-- 제작사 비행기 특별 모양 (동물·탈것). tools/catalog_shapes/gen.py 가 만든 파일 — 손으로 고치지 말고 생성기를 고칠 것.",
        "-- 칸: { x, y, z, 색 번호 } (x 오른쪽, y 위, -z 앞). 겉면 칸만. seat = 아바타 자리 (그 아래 칸이 중심)",
        "return {",
    ]
    for sid, name, m, seat in models:
        pal = []
        idx = {}
        for c in m.v.values():
            if c not in idx:
                idx[c] = len(pal) + 1
                pal.append(c)
        cells = sorted(m.v.items(), key=lambda kv: (kv[0][2], kv[0][1], kv[0][0]))
        lines.append(f"\t{sid} = {{ -- {name} {len(cells)}칸")
        lines.append(f'\t\tname = "{name}",')
        lines.append(f"\t\tseat = {{ {seat[0]}, {seat[1]}, {seat[2]} }},")
        lines.append("\t\tpalette = { " + ", ".join(f'"{c}"' for c in pal) + " },")
        lines.append("\t\tcells = {")
        row = []
        for (x, y, z), c in cells:
            row.append(f"{{{x},{y},{z},{idx[c]}}}")
            if len(row) == 12:
                lines.append("\t\t\t" + ", ".join(row) + ",")
                row = []
        if row:
            lines.append("\t\t\t" + ", ".join(row) + ",")
        lines.append("\t\t},")
        lines.append("\t},")
    lines.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def preview(models):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import numpy as np

    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "preview")
    os.makedirs(out, exist_ok=True)
    fig = plt.figure(figsize=(18, 4 + 3.6 * ((len(models) + 2) // 3)))
    for i, (sid, name, m, seat) in enumerate(models):
        xs = [k[0] for k in m.v]
        ys = [k[1] for k in m.v]
        zs = [k[2] for k in m.v]
        x0, y0, z0 = min(xs), min(ys), min(zs)
        X, Y, Z = max(xs) - x0 + 1, max(ys) - y0 + 1, max(zs) - z0 + 1
        # matplotlib 축: (가로=x, 깊이=-z, 높이=y)
        filled = np.zeros((X, Z, Y), dtype=bool)
        colors = np.empty((X, Z, Y), dtype=object)
        for (x, y, z), c in m.v.items():
            a, b, h = x - x0, (Z - 1) - (z - z0), y - y0
            filled[a, b, h] = True
            colors[a, b, h] = c
        ax = fig.add_subplot((len(models) + 2) // 3, 3, i + 1, projection="3d")
        ax.voxels(filled, facecolors=colors, edgecolor=(0, 0, 0, 0.15))
        ax.set_box_aspect((X, Z, Y))
        ax.view_init(elev=22, azim=40)
        ax.set_axis_off()
        ax.set_title(f"{sid} ({len(m.v)})", fontsize=16)
    plt.tight_layout()
    path = os.path.join(out, "shapes.png")
    plt.savefig(path, dpi=80)
    print("그림:", path)


def main():
    models = []
    for sid, name, fn in SHAPES:
        m, seat = fn()
        n = check(name, m, seat)
        print(f"{sid:8s} {name}: {n}칸")
        models.append((sid, name, m, seat))
    emit(models)
    print("썼음:", OUT)
    if "--preview" in sys.argv:
        preview(models)


if __name__ == "__main__":
    main()
