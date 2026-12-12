"""원작 금속 무늬(32px) → 로블록스 사용자 재질(MaterialVariant)용 흰 바탕 그림 + 프로젝트 설정.

쓰는 법
  python tools/materials/make.py            그림 만들기 (assets/materials/*.png, 512px, 픽셀 그대로 크게)
  python tools/materials/make.py --sync     data/materials.json 의 이미지 ID 로
                                            src/materials/*.model.json(MaterialService) 과
                                            src/shared/Config/Materials.luau 를 다시 씀

순서: 그림 만들기 → Studio 애셋 관리자로 assets/materials/*.png 7장 가져오기 → 각 ID 를
data/materials.json 에 적기 → --sync → rojo serve.
ColorMap 은 스크립트로 못 바꾸는(PluginSecurity) 속성이라 Rojo 프로젝트 파일에 적어야 한다.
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
# 크기별 재질: 비행기 칸 2스터드, 섬 블록 4스터드 → 블록 한 면에 무늬 한 장
SIZES = {"": 2, "_I": 4}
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
             "-- 원작 금속 무늬 사용자 재질 (MaterialService). 블록 key → 재질 이름(비행기 2스터드)·섬 재질 이름(4스터드)·UI 그림",
             "return {"]
    for name, keys in FAMILIES.items():
        img = (ids.get(name) or "").strip()
        if img and not img.startswith("rbxassetid://"):
            img = "rbxassetid://" + img
        if img:
            for suf, studs in SIZES.items():
                variants[f"BW_{name}{suf}"] = {
                    "$className": "MaterialVariant",
                    "$properties": {"BaseMaterial": "Metal", "ColorMap": img, "StudsPerTile": studs},
                }
        for k in keys:
            if img:
                lines.append(f'\t{k} = {{ plane = "BW_{name}", island = "BW_{name}_I", image = "{img}" }},')
    lines.append("} :: { [string]: { plane: string, island: string, image: string } }")
    open(os.path.join(ROOT, "src", "shared", "Config", "Materials.luau"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    # MaterialService 는 프로젝트 파일에서 src/materials 폴더를 가리킨다 → 재질 하나당 .model.json 하나
    mdir = os.path.join(ROOT, "src", "materials")
    os.makedirs(mdir, exist_ok=True)
    for f in os.listdir(mdir):
        if f.endswith(".model.json"):
            os.remove(os.path.join(mdir, f))
    for vname, v in variants.items():
        model = {"className": v["$className"], "properties": v["$properties"]}
        json.dump(model, open(os.path.join(mdir, vname + ".model.json"), "w", encoding="utf-8"), indent=2)
    keep = os.path.join(mdir, "README.md")
    open(keep, "w", encoding="utf-8").write("자동 생성: tools/materials/make.py --sync (원작 금속 무늬 MaterialVariant)\n")
    print("synced", len(variants), "variants")


if __name__ == "__main__":
    sync() if "--sync" in sys.argv else make()
