"""원작 금속 무늬(32px) → 로블록스 사용자 재질(MaterialVariant)용 흰 바탕 그림 + 프로젝트 설정.

쓰는 법
  python tools/materials/make.py            그림 만들기 (assets/materials/*.png, 512px, 픽셀 그대로 크게)
  python tools/materials/make.py --sync     data/materials.json 의 이미지 ID 로
                                                                                        src/shared/Config/Materials.luau 를 다시 씀

순서: 그림 만들기 → Studio 애셋 관리자로 assets/materials/*.png 7장 가져오기 → 각 ID 를
data/materials.json 에 적기 → --sync → rojo serve.
처음엔 MaterialVariant 를 썼지만 무늬가 칸과 어긋나서(반 칸 밀림) 면마다 Texture 로 바꿈 (color1-6).
"""
import json, os, sys
from PIL import Image, ImageOps

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "tools", "materials", "src")
OUT = os.path.join(ROOT, "assets", "materials")
DATA = os.path.join(ROOT, "data", "materials.json")
# 무늬 이름 → 이 무늬를 쓰는 블록 key
FAMILIES = {
    "iron": ["Iron_1", "Iron_2", "Iron_3", "Iron_4"],
    "nikel": ["nikel_1", "nikel_2", "nikel_3", "nikel_4"],
    "titanium": ["titanium_1", "titanium_2", "titanium_3", "titanium_4"],
    "crystal": ["crystal"],
    "valyrian": ["valyrian"],
    "Gundarium": ["Gundarium"],
    "Vibranium": ["Vibranium"],
}
SCALE = 16  # 32px → 512px


def make():
    os.makedirs(OUT, exist_ok=True)
    for name in FAMILIES:
        im = Image.open(os.path.join(SRC, name + ".png")).convert("RGBA")
        bg = Image.new("RGBA", im.size, (255, 255, 255, 255))
        g = Image.alpha_composite(bg, im).convert("L")  # 칠한 색이 그대로 나오게 무채색
        # 밝은 쪽(상위 10%)이 거의 흰색이 되게 끌어올림. 어두운 선은 그대로 → 칠한 색이 덜 어두워짐
        hist = sorted(list(g.getdata()))
        hi = hist[int(len(hist) * 0.9)]
        lut = [min(255, round(v * 250 / max(1, hi))) for v in range(256)]
        g = g.point(lut)
        g = g.resize((im.width * SCALE, im.height * SCALE), Image.NEAREST)
        g.convert("RGB").save(os.path.join(OUT, f"bw_{name}.png"))
        print("made", f"bw_{name}.png")


def sync():
    ids = json.load(open(DATA, encoding="utf-8"))
    variants = {}
    lines = ["--!strict", "-- 자동 생성 파일: tools/materials/make.py --sync 로 다시 만든다. 직접 고치지 말 것.",
             "-- 원작 금속 무늬. 블록 key → 무늬 그림 (블록 면마다 Texture 로 붙임: shared/BlockTexture)",
             "return {"]
    for name, keys in FAMILIES.items():
        img = (ids.get(name) or "").strip()
        if img and not img.startswith("rbxassetid://"):
            img = "rbxassetid://" + img
        if img:
            variants[name] = img
        for k in keys:
            if img:
                lines.append(f'\t{k} = {{ image = "{img}" }},')
    lines.append("} :: { [string]: { image: string } }")
    open(os.path.join(ROOT, "src", "shared", "Config", "Materials.luau"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("synced", len(variants), "textures")


if __name__ == "__main__":
    sync() if "--sync" in sys.argv else make()
