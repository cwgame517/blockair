"""원작(블록에어 크래프트, 2017) 맵 파일 → 로블록스 섬 랜드마크 변환 도구.

원작 맵 파일(Map_N.bytes) 형식
  - 파일 전체가 zlib 압축 (보통 zlib 스트림 뒤에 쓰레기 바이트가 조금 붙어 있음 → 무시)
  - 풀면 BSON 문서 하나: Worldsize(가로·세로 칸, 예 256), WorldHeight(높이 칸, 예 64),
    ObjectDir(NPC 자리), Turret, Blockdata, Lightdata
  - Blockdata: 칸마다 원작 블록 번호 1바이트 (0 = 빈 칸). 번호 = (x*Worldsize + z)*WorldHeight + y
    원작 블록 번호는 data/original/bac_blocks.tsv 의 num 열
  - Lightdata: 같은 크기. 쓰지 않음 (빛·회전 정보로 보임)

새 블록으로 바꾸는 표: data/original/map_blocks.csv (직접 고쳐도 됨)
  새블록 = data/blocks_v2.csv 또는 MapBlocks 의 key, air(빈 칸), paint(원작 색 블록: 색 열의 색, 캐면 '캐면' 열 블록)

사용법 (저장소 맨 위 폴더에서. 파이썬 3 + numpy 필요, 미리보기 그림은 pillow 도 필요)
  pip install numpy pillow
  # 가장 큰 건축물(나무·건물)을 자동으로 찾아 절반 크기로 랜드마크 만들기
  python tools/original_map/convert.py Map_1.bytes --name BigTree --shrink 2
  # 범위를 직접 정해서 잘라내기 (x0 z0 x1 z1, 원작 칸 좌표. 끝 포함). 땅도 같이 가져오려면 --keep-ground
  python tools/original_map/convert.py Map_3.bytes --name Palace --crop 90 90 170 170 --keep-ground
  # 맵 정보만 보기 (크기, 쓰인 블록 종류, 건축물 목록)
  python tools/original_map/convert.py Map_1.bytes --info

만들어지는 것
  src/shared/Config/Landmarks/<이름>.luau   랜드마크 블록 배열 (게임이 섬 가운데에 올림)
  src/shared/Config/PaintBlocks.luau        원작 색 블록 표 (map_blocks.csv 에서 만듦)
  tools/original_map/out/<이름>.png          미리보기 그림 (원작 맵 전체 + 랜드마크)
"""
import argparse
import base64
import csv
import pathlib
import re
import struct
import sys
import zlib

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[2]
MAP_CSV = ROOT / "data" / "original" / "map_blocks.csv"
BLOCKS_CSV = ROOT / "data" / "blocks_v2.csv"
MAPBLOCKS_LUAU = ROOT / "src" / "shared" / "Config" / "MapBlocks.luau"
LANDMARK_DIR = ROOT / "src" / "shared" / "Config" / "Landmarks"
PAINT_LUAU = ROOT / "src" / "shared" / "Config" / "PaintBlocks.luau"
OUT_DIR = pathlib.Path(__file__).resolve().parent / "out"

PAINT_FIRST_ID = 100  # 섬 칸 번호 100~199 = 원작 색 블록 (몸통 1~36, 보물 211~ 과 겹치지 않음)
GROUND_KEYS = {"grass", "dirt", "sand", "stone"}  # 원작 땅 (자동 찾기에서 건축물로 치지 않음)
EXTRA_GROUND: set = set()  # --ground 로 더 정한 원작 번호 (예: 도시맵의 검은 바닥 219)


def is_ground(num, key):
    return key in GROUND_KEYS or num in EXTRA_GROUND


# ---------------------------------------------------------------- 원작 파일 읽기
def parse_bson(b: bytes, i: int = 0):
    n = struct.unpack_from("<i", b, i)[0]
    end = i + n
    i += 4
    d = {}
    while i < end - 1:
        t = b[i]
        i += 1
        j = b.index(0, i)
        k = b[i:j].decode("utf8", "replace")
        i = j + 1
        if t == 1:
            v = struct.unpack_from("<d", b, i)[0]
            i += 8
        elif t == 2:
            ln = struct.unpack_from("<i", b, i)[0]
            v = b[i + 4 : i + 4 + ln - 1].decode("utf8", "replace")
            i += 4 + ln
        elif t in (3, 4):
            v, i = parse_bson(b, i)
        elif t == 5:
            ln = struct.unpack_from("<i", b, i)[0]
            v = b[i + 5 : i + 5 + ln]
            i += 5 + ln
        elif t == 8:
            v = b[i] != 0
            i += 1
        elif t == 10:
            v = None
        elif t == 16:
            v = struct.unpack_from("<i", b, i)[0]
            i += 4
        elif t == 18:
            v = struct.unpack_from("<q", b, i)[0]
            i += 8
        else:
            raise ValueError(f"모르는 BSON 형식 {t} (위치 {i})")
        d[k] = v
    return d, end


def load_map(path: pathlib.Path):
    raw = path.read_bytes()
    try:
        data = zlib.decompressobj().decompress(raw)
    except zlib.error:
        data = raw  # 압축 안 된 파일
    doc, _ = parse_bson(data)
    size = int(doc["Worldsize"])
    height = int(doc["WorldHeight"])
    blocks = np.frombuffer(doc["Blockdata"], dtype=np.uint8).reshape(size, size, height)  # [x, z, y]
    return doc, blocks


# ---------------------------------------------------------------- 블록 표
def load_tables():
    ids = {}
    with BLOCKS_CSV.open(encoding="utf-8-sig") as f:
        for n, row in enumerate(csv.DictReader(f), start=1):  # export_config.py 와 같은 규칙: 행 순서 = id
            ids[row["원작name"]] = n
    for m in re.finditer(r'id\s*=\s*(\d+),\s*key\s*=\s*"(\w+)"', MAPBLOCKS_LUAU.read_text(encoding="utf-8")):
        ids[m.group(2)] = int(m.group(1))
    ids["air"] = 0

    rows = list(csv.DictReader(MAP_CSV.open(encoding="utf-8-sig")))
    paints = []
    lut = np.zeros(256, dtype=np.uint8)
    keys = {}
    for r in rows:
        num = int(r["원작번호"])
        key = r["새블록"].strip()
        if key == "paint":
            pid = PAINT_FIRST_ID + len(paints)
            paints.append({"id": pid, "key": "paint_" + r["원작이름"].strip(), "name": r["원작이름"].strip(),
                           "color": r["색"].strip(), "drop": r["캐면"].strip() or "concrete", "orig": num})
            lut[num] = pid
            keys[num] = "paint"
        else:
            if key not in ids:
                sys.exit(f"map_blocks.csv: 원작 {num} 의 새블록 '{key}' 를 blocks_v2.csv·MapBlocks 에서 찾을 수 없음")
            lut[num] = ids[key]
            keys[num] = key
    return lut, keys, paints, ids


def write_paint_luau(paints, ids):
    lines = [
        "--!strict",
        "-- 자동 생성 파일: tools/original_map/convert.py 가 data/original/map_blocks.csv 로 다시 만든다. 직접 고치지 말 것.",
        "-- 원작 색 블록 (Red·Green·WHITE …). 섬 칸 번호 100~199. 겉모습만 원작 색이고,",
        "-- 캐면 drop 블록이 화물칸에 들어간다 (BlockInfo.personal).",
        "return {",
    ]
    for p in paints:
        c = p["color"]
        r, g, b = int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16)
        if p["drop"] not in ids:
            sys.exit(f"map_blocks.csv: 색 블록 {p['name']} 의 캐면 '{p['drop']}' 를 찾을 수 없음")
        lines.append(
            f'\t{{ id = {p["id"]}, key = "{p["key"]}", name = "{p["name"]}", color = Color3.fromRGB({r}, {g}, {b}), drop = "{p["drop"]}" }}, -- 원작 {p["orig"]}'
        )
    lines.append("}")
    PAINT_LUAU.write_text("\n".join(lines) + "\n", encoding="utf-8")


# ---------------------------------------------------------------- 잘라내기·줄이기
def structures(blocks, keys, min_cells=200):
    """땅이 아닌 블록끼리 이어진 덩어리 목록 (큰 것부터)."""
    from collections import deque

    build = np.zeros(256, dtype=bool)
    for num, key in keys.items():
        if not is_ground(num, key) and key != "air":
            build[num] = True
    mask = build[blocks]
    seen = np.zeros_like(mask)
    X, Z, Y = mask.shape
    out = []
    for start in map(tuple, np.argwhere(mask)):
        if seen[start]:
            continue
        q = deque([start])
        seen[start] = True
        cells = []
        while q:
            x, z, y = q.popleft()
            cells.append((x, z, y))
            for dx in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        a, b, c = x + dx, z + dz, y + dy
                        if 0 <= a < X and 0 <= b < Z and 0 <= c < Y and mask[a, b, c] and not seen[a, b, c]:
                            seen[a, b, c] = True
                            q.append((a, b, c))
        if len(cells) >= min_cells:
            out.append(np.array(cells))
    out.sort(key=len, reverse=True)
    return out


def shrink(vox, n, fill=0.3):
    """n×n×n 칸을 1칸으로. 채워진 비율이 fill 이상이면 블록으로 남긴다.
    블록 종류는 바깥에서 보이는 칸 중 가장 많은 것 → 겉모습이 원작과 비슷하게."""
    if n == 1:
        return vox
    X, Z, Y = (-(-s // n) * n for s in vox.shape)
    v = np.zeros((X, Z, Y), dtype=np.uint8)
    v[: vox.shape[0], : vox.shape[1], : vox.shape[2]] = vox
    nz = v != 0
    # 바깥에서 보이는 칸: 여섯 방향에서 곧게 들어갈 때 처음 만나는 칸
    outer = np.zeros_like(nz)
    for ax in range(3):
        for flip in (False, True):
            m = np.flip(nz, ax) if flip else nz
            first = m & (np.cumsum(m, axis=ax) == 1)
            outer |= np.flip(first, ax) if flip else first
    seen = np.where(outer, v, 0).astype(np.uint8)

    def groups(a):
        return a.reshape(X // n, n, Z // n, n, Y // n, n).transpose(0, 2, 4, 1, 3, 5).reshape(X // n, Z // n, Y // n, n ** 3)

    g, gs = groups(v), groups(seen)
    out = np.zeros(g.shape[:3], dtype=np.uint8)
    filled = (g != 0).sum(-1)
    need = max(1, int(np.ceil(fill * n ** 3)))
    for idx in np.argwhere(filled >= need):
        t = tuple(idx)
        cell = gs[t] if (gs[t] != 0).any() else g[t]
        vals, counts = np.unique(cell[cell != 0], return_counts=True)
        out[t] = vals[np.argmax(counts)]
    return out


def cap_treasure(vox, treasure_ids, keep):
    """보물 칸(금광석·보석)이 너무 많으면 keep 개만 고르게 남기고 나머지는 옆 칸 블록으로 (코인 폭주 방지)."""
    pts = np.argwhere(np.isin(vox, list(treasure_ids)))
    if len(pts) <= keep:
        return 0
    keep_set = set(np.linspace(0, len(pts) - 1, keep).astype(int).tolist()) if keep > 0 else set()
    X, Z, Y = vox.shape
    for n, (x, z, y) in enumerate(pts):
        if n in keep_set:
            continue
        near = []
        for dx, dz, dy in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
            a, b, c = x + dx, z + dz, y + dy
            if 0 <= a < X and 0 <= b < Z and 0 <= c < Y and vox[a, b, c] != 0 and vox[a, b, c] not in treasure_ids:
                near.append(int(vox[a, b, c]))
        vox[x, z, y] = max(set(near), key=near.count) if near else 0
    return len(pts) - keep


def trim(vox):
    nz = np.argwhere(vox != 0)
    lo, hi = nz.min(0), nz.max(0) + 1
    return vox[lo[0] : hi[0], lo[1] : hi[1], lo[2] : hi[2]]


# ---------------------------------------------------------------- 저장 (RLE + base64)
def encode(vox):
    """idx = x + W*(z + D*y) 순서 (IslandGrid 와 같음). (블록 1바이트, 개수 varint) 반복 → base64."""
    flat = vox.transpose(2, 1, 0).reshape(-1)  # [y][z][x]
    out = bytearray()
    i = 0
    n = len(flat)
    while i < n:
        v = flat[i]
        j = i
        while j < n and flat[j] == v:
            j += 1
        out.append(int(v))
        c = j - i
        while True:
            byte = c & 0x7F
            c >>= 7
            if c:
                out.append(byte | 0x80)
            else:
                out.append(byte)
                break
        i = j
    return base64.b64encode(bytes(out)).decode()


def decode(text, W, H, D):
    """확인용: Luau Landmark.decode 와 같은 방식."""
    raw = base64.b64decode(text)
    flat = np.zeros(W * H * D, dtype=np.uint8)
    i = p = 0
    while p < len(raw):
        v = raw[p]
        p += 1
        c = shift = 0
        while True:
            byte = raw[p]
            p += 1
            c |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                break
        flat[i : i + c] = v
        i += c
    return flat.reshape(H, D, W).transpose(2, 1, 0)


def write_landmark(name, vox, source, shrink_n, note, bury):
    LANDMARK_DIR.mkdir(parents=True, exist_ok=True)
    W, D, H = vox.shape
    text = encode(vox)
    assert (decode(text, W, H, D) == vox).all()
    chunks = [text[i : i + 100] for i in range(0, len(text), 100)]
    body = "\n".join(f'\t\t"{c}",' for c in chunks)
    lua = f"""--!strict
-- 자동 생성 파일: tools/original_map/convert.py 로 만든 원작 건축물 (직접 고치지 말 것)
-- 원본: {source} ({note}, 1/{shrink_n} 크기)
-- 블록 배열: 섬 칸 번호, 순서 x + W*(z + D*y), (번호 1바이트, 개수 varint) 반복을 base64 로
return {{
	name = "{name}",
	W = {W},
	H = {H},
	D = {D},
	bury = {bury}, -- 맨 아래 이만큼은 땅속에 묻힘 (원작에서 땅에 박혀 있던 줄기)
	data = table.concat({{
{body}
	}}),
}}
"""
    (LANDMARK_DIR / f"{name}.luau").write_text(lua, encoding="utf-8")
    return len(text)


# ---------------------------------------------------------------- 미리보기 그림
def look_colors(ids, paints):
    """BlockLooks.luau 의 색을 읽어 미리보기 색으로."""
    text = (ROOT / "src" / "shared" / "Config" / "BlockLooks.luau").read_text(encoding="utf-8")
    by_key = {m.group(1): tuple(int(m.group(k)) for k in (2, 3, 4))
              for m in re.finditer(r"(\w+)\s*=\s*\{\s*color\s*=\s*rgb\((\d+),\s*(\d+),\s*(\d+)\)", text)}
    cols = {}
    for key, i in ids.items():
        if i:
            cols[i] = by_key.get(key, (170, 170, 175))
    for p in paints:
        c = p["color"]
        cols[p["id"]] = (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16))
    return cols


def iso(vox, colors, cell, bg=(48, 76, 122)):
    from PIL import Image, ImageDraw

    X, Z, Y = vox.shape
    nz = vox != 0
    pad = np.pad(nz, 1)
    top = nz & ~pad[1:-1, 1:-1, 2:]
    fx = nz & ~pad[2:, 1:-1, 1:-1]
    fz = nz & ~pad[1:-1, 2:, 1:-1]
    pts = np.argwhere(top | fx | fz)
    pts = pts[np.lexsort((pts[:, 2], pts[:, 0] + pts[:, 1]))]
    w, h, vh = cell, cell / 2, cell * 0.9
    img = Image.new("RGB", (int((X + Z) * w + 40), int((X + Z) * h + Y * vh + 40)), bg)
    d = ImageDraw.Draw(img)
    ox, oy = Z * w + 20, Y * vh + 20

    def P(x, z, y):
        return (ox + (x - z) * w, oy + (x + z) * h - y * vh)

    for x, z, y in pts:
        c = np.array(colors.get(int(vox[x, z, y]), (255, 0, 255)))
        if top[x, z, y]:
            d.polygon([P(x, z, y + 1), P(x + 1, z, y + 1), P(x + 1, z + 1, y + 1), P(x, z + 1, y + 1)], fill=tuple(c))
        if fx[x, z, y]:
            d.polygon([P(x + 1, z, y + 1), P(x + 1, z + 1, y + 1), P(x + 1, z + 1, y), P(x + 1, z, y)], fill=tuple((c * 0.78).astype(int)))
        if fz[x, z, y]:
            d.polygon([P(x, z + 1, y + 1), P(x + 1, z + 1, y + 1), P(x + 1, z + 1, y), P(x, z + 1, y)], fill=tuple((c * 0.62).astype(int)))
    return img


# ---------------------------------------------------------------- 실행
def main():
    ap = argparse.ArgumentParser(description="원작 맵 파일 → 섬 랜드마크")
    ap.add_argument("map", type=pathlib.Path)
    ap.add_argument("--name", default="Landmark", help="랜드마크 이름 (영문, Config/Landmarks/<이름>.luau)")
    ap.add_argument("--shrink", type=int, default=2, help="1=원래 크기, 2=절반, 3=1/3 … (기본 2)")
    ap.add_argument("--fill", type=float, default=0.3, help="줄일 때 칸이 이만큼 차 있으면 블록으로 남김 (기본 0.3)")
    ap.add_argument("--crop", type=int, nargs=4, metavar=("X0", "Z0", "X1", "Z1"), help="직접 자를 범위 (원작 칸, 끝 포함)")
    ap.add_argument("--pick", type=int, default=1, help="자동 찾기에서 몇 번째로 큰 건축물 (기본 1)")
    ap.add_argument("--keep-ground", action="store_true", help="--crop 범위의 땅(잔디·흙·모래·돌)도 같이 가져옴")
    ap.add_argument("--max-treasure", type=int, default=12, help="보물 칸(금광석·보석)을 최대 몇 개 남길지 (기본 12)")
    ap.add_argument("--ground", type=int, nargs="*", default=[], help="땅으로 칠 원작 번호 더 (예: 도시 검은 바닥 219)")
    ap.add_argument("--y0", type=int, default=0, help="이 높이(원작 칸)보다 아래는 버림 (땅속까지 이어진 산을 자를 때)")
    ap.add_argument("--info", action="store_true", help="맵 정보만 보여 주고 끝")
    ap.add_argument("--no-preview", action="store_true")
    a = ap.parse_args()

    EXTRA_GROUND.update(a.ground)
    doc, blocks = load_map(a.map)
    lut, keys, paints, ids = load_tables()
    size, height = blocks.shape[0], blocks.shape[2]
    used, counts = np.unique(blocks[blocks != 0], return_counts=True)
    print(f"맵 {a.map.name}: {size}×{size} 칸, 높이 {height} 칸, 블록 {int(counts.sum())}개")
    unknown = [int(u) for u in used if int(u) not in keys]
    if unknown:
        print(f"  표에 없는 원작 번호 (빈 칸으로 바꿈): {unknown}")
    if a.info:
        tsv = {}
        p = ROOT / "data" / "original" / "bac_blocks.tsv"
        if p.exists():
            for r in csv.DictReader(p.open(encoding="utf-8-sig"), delimiter="\t"):
                tsv[int(r["num"])] = r["Name"]
        for u, c in sorted(zip(used, counts), key=lambda t: -t[1]):
            print(f"  원작 {int(u):3d} {tsv.get(int(u), '?'):14s} {int(c):7d}개 → {keys.get(int(u), '?')}")
        for n, s in enumerate(structures(blocks, keys)[:8], start=1):
            lo, hi = s.min(0), s.max(0)
            print(f"  건축물 {n}: {len(s)}칸, x {lo[0]}~{hi[0]}, z {lo[1]}~{hi[1]}, 높이 {lo[2]}~{hi[2]}")
        return

    if a.crop:
        x0, z0, x1, z1 = a.crop
        part = blocks[x0 : x1 + 1, z0 : z1 + 1].copy()
        if not a.keep_ground:
            ground = np.zeros(256, dtype=bool)
            for num, key in keys.items():
                ground[num] = is_ground(num, key)
            part[ground[part]] = 0
        note = f"x {x0}~{x1}, z {z0}~{z1}"
        if a.y0 > 0:
            part[:, :, : a.y0] = 0
            note += f", 높이 {a.y0}~"
    else:
        found = structures(blocks, keys)
        if len(found) < a.pick:
            sys.exit("건축물을 찾지 못함. --crop 으로 범위를 정해 주세요")
        cells = found[a.pick - 1]
        part = np.zeros_like(blocks)
        part[cells[:, 0], cells[:, 1], cells[:, 2]] = blocks[cells[:, 0], cells[:, 1], cells[:, 2]]
        lo, hi = cells.min(0), cells.max(0)
        note = f"자동 찾기 {a.pick}번째 건축물, x {lo[0]}~{hi[0]}, z {lo[1]}~{hi[1]}"
    # 원작에서 땅에 묻혀 있던 높이: 건축물 맨 아래 칸들이 선 자리의 원작 땅 높이
    nzc = np.argwhere(part != 0)
    lo_y = int(nzc[:, 2].min())
    ground = np.zeros(256, dtype=bool)
    for num, key in keys.items():
        ground[num] = is_ground(num, key)
    gmask = ground[blocks]
    tops = []
    for x, z, y in nzc[nzc[:, 2] == lo_y]:
        col = np.nonzero(gmask[x, z, : lo_y + 8])[0]  # 건축물 바닥 근처의 땅만 (위쪽 땅 블록 장식은 무시)
        if len(col):
            tops.append(int(col.max()))
    bury = max(0, (int(np.median(tops)) + 1 - lo_y) // a.shrink) if tops and not a.keep_ground else 0
    part = lut[part]  # 원작 번호 → 섬 칸 번호
    vox = trim(shrink(trim(part), a.shrink, a.fill))
    treasure_ids = {i for k, i in ids.items() if k in ("goldOre", "gem", "bigGem")}
    cut = cap_treasure(vox, treasure_ids, a.max_treasure)
    if cut:
        print(f"보물 칸 {cut}개를 옆 블록으로 바꿈 (--max-treasure {a.max_treasure})")
    write_paint_luau(paints, ids)
    nbytes = write_landmark(a.name, vox, a.map.name, a.shrink, note, bury)
    W, D, H = vox.shape
    print(f"랜드마크 {a.name}: {W}×{D} 칸, 높이 {H} 칸, 땅속 {bury} 칸 ({int((vox != 0).sum())}개 블록, {nbytes // 1024}KB) → {LANDMARK_DIR / (a.name + '.luau')}")

    if not a.no_preview:
        try:
            colors = look_colors(ids, paints)
            OUT_DIR.mkdir(exist_ok=True)
            img = iso(vox, colors, cell=max(3, 600 // max(W + D, 1)))
            img.save(OUT_DIR / f"{a.name}.png")
            print(f"미리보기 → {OUT_DIR / (a.name + '.png')}")
        except ImportError:
            print("(pillow 가 없어 미리보기 그림은 건너뜀: pip install pillow)")


if __name__ == "__main__":
    main()
