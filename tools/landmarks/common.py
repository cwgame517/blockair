"""랜드마크 도구 공용: 섬 칸 번호표 읽기, Landmarks/<이름>.luau 쓰기, 미리보기 그림."""
import pathlib
import re
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "original_map"))
import convert  # noqa: E402  (encode·decode·iso 를 같이 씀)

CONFIG = ROOT / "src" / "shared" / "Config"
OUT = pathlib.Path(__file__).resolve().parent / "out"


def _blocks():
    """key → (id, (r,g,b)) : 몸통 블록·보물·원작 색 블록·테마 블록."""
    out = {}
    looks = (CONFIG / "BlockLooks.luau").read_text(encoding="utf-8")
    look = {m.group(1): tuple(int(m.group(k)) for k in (2, 3, 4))
            for m in re.finditer(r"(\w+)\s*=\s*\{\s*color\s*=\s*rgb\((\d+),\s*(\d+),\s*(\d+)\)", looks)}
    for f in ("Blocks.luau", "MapBlocks.luau"):
        for m in re.finditer(r'id = (\d+), key = "(\w+)"', (CONFIG / f).read_text(encoding="utf-8")):
            out[m.group(2)] = (int(m.group(1)), look.get(m.group(2), (170, 170, 175)))
    for f in ("PaintBlocks.luau", "Themes.luau"):
        for m in re.finditer(r'id = (\d+), key = "(\w+)".*?fromRGB\((\d+), (\d+), (\d+)\)', (CONFIG / f).read_text(encoding="utf-8")):
            out[m.group(2)] = (int(m.group(1)), tuple(int(m.group(k)) for k in (3, 4, 5)))
    return out


def ids():
    return {k: i for k, (i, _) in _blocks().items()}


def colors():
    return {i: c for _, (i, c) in _blocks().items()}


def load(name):
    """Landmarks/<이름>.luau → [x, z, y] 배열."""
    s = (CONFIG / "Landmarks" / f"{name}.luau").read_text(encoding="utf-8")
    W, H, D = (int(re.search(rf"\b{k} = (\d+)", s).group(1)) for k in ("W", "H", "D"))
    bury = int(re.search(r"bury = (\d+)", s).group(1))
    data = "".join(re.findall(r'\t\t"([A-Za-z0-9+/=]+)",', s))
    return convert.decode(data, W, H, D), bury


def write(name, vox, bury, note):
    W, D, H = vox.shape
    text = convert.encode(vox)
    assert (convert.decode(text, W, H, D) == vox).all()
    body = "\n".join(f'\t\t"{text[i:i + 100]}",' for i in range(0, len(text), 100))
    lua = f"""--!strict
-- 자동 생성 파일: {note} (직접 고치지 말 것)
-- 블록 배열: 섬 칸 번호, 순서 x + W*(z + D*y), (번호 1바이트, 개수 varint) 반복을 base64 로
return {{
	name = "{name}",
	W = {W},
	H = {H},
	D = {D},
	bury = {bury}, -- 맨 아래 이만큼은 땅속에 묻힘
	data = table.concat({{
{body}
	}}),
}}
"""
    (CONFIG / "Landmarks" / f"{name}.luau").write_text(lua, encoding="utf-8")
    print(f"{name}: {W}×{D} 칸, 높이 {H}, 블록 {int((vox != 0).sum())}개, {len(text) // 1024}KB")


def preview(name, vox, cell=12):
    OUT.mkdir(exist_ok=True)
    img = convert.iso(vox, colors(), cell, bg=(196, 214, 236))
    # 반대쪽(뒤)에서 본 그림도 옆에
    back = convert.iso(vox[::-1, ::-1, :], colors(), cell, bg=(196, 214, 236))
    from PIL import Image
    out = Image.new("RGB", (img.width + back.width, max(img.height, back.height)), (196, 214, 236))
    out.paste(img, (0, 0))
    out.paste(back, (img.width, 0))
    out.save(OUT / f"{name}.png")
    return out
