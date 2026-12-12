"""광고·게임 페이지 썸네일 마감 (1920x1080).

스크린샷 한 장에 색 보정 · 가장자리 어둡게 · 제목 · 한 줄 문구 · 테두리를 얹는다.

  python thumb.py 입력.png 출력.png --tag "DOGFIGHT IN THE SKY!"
  python thumb.py 입력.png 출력.png --tag "BUILD YOUR OWN JET" --side right --badge PVP

--side   글자를 놓을 쪽 (left/right). 비행기가 없는 쪽으로.
--tagside 문구 띠만 다른 쪽에 (기본: 글자와 같은 쪽)
--badge  오른쪽 위(또는 왼쪽 위) 작은 딱지. 비우면 없음.
--noframe 테두리 끄기.
"""
import argparse
import os

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

W, H = 1920, 1080
FONT_DIRS = ["/usr/share/fonts/opentype/inter", os.path.join(os.path.dirname(__file__), "fonts"), "C:/Windows/Fonts"]
YELLOW = (255, 208, 74)
RED = (226, 52, 44)
INK = (16, 19, 27)


def font(names, size):
    for d in FONT_DIRS:
        for n in names:
            p = os.path.join(d, n)
            if os.path.exists(p):
                return ImageFont.truetype(p, size)
    return ImageFont.load_default(size)


def title_font(size):
    return font(["InterDisplay-BlackItalic.otf", "Inter-BlackItalic.otf", "ariblk.ttf", "arialbi.ttf"], size)


def tag_font(size):
    return font(["InterDisplay-ExtraBoldItalic.otf", "Inter-ExtraBoldItalic.otf", "arialbi.ttf"], size)


def cover(im):
    """16:9 로 가운데 잘라 1920x1080."""
    im = im.convert("RGB")
    r = max(W / im.width, H / im.height)
    im = im.resize((round(im.width * r), round(im.height * r)), Image.LANCZOS)
    x = (im.width - W) // 2
    y = (im.height - H) // 2
    return im.crop((x, y, x + W, y + H))


def grade(im):
    im = ImageEnhance.Color(im).enhance(1.18)
    im = ImageEnhance.Contrast(im).enhance(1.10)
    # 가장자리 어둡게 (비네트)
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).ellipse((-W * 0.15, -H * 0.2, W * 1.15, H * 1.2), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(160))
    dark = Image.new("RGB", (W, H), INK)
    return Image.composite(im, Image.blend(im, dark, 0.55), mask)


def text_shade(im, side):
    """글자 쪽 아래를 살짝 어둡게 해서 글자가 잘 읽히게."""
    g = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(g)
    for i in range(W // 2 + 200):
        a = int(150 * max(0, 1 - i / (W / 2 + 200)) ** 1.6)
        x = i if side == "left" else W - 1 - i
        d.line([(x, 0), (x, H)], fill=a)
    return Image.composite(Image.new("RGB", (W, H), INK), im, g)


def outlined(d, xy, text, f, fill, stroke, sw, shadow=None, anchor="la"):
    if shadow:
        d.text((xy[0] + 10, xy[1] + 12), text, font=f, fill=shadow, stroke_width=sw, stroke_fill=shadow, anchor=anchor)
    d.text(xy, text, font=f, fill=fill, stroke_width=sw, stroke_fill=stroke, anchor=anchor)


def make(src, out, title, tag, side, badge, frame, tagside=None):
    tagside = tagside or side
    im = grade(cover(Image.open(src)))
    im = text_shade(im, side)
    d = ImageDraw.Draw(im)
    m = 90
    anchor = "la" if side == "left" else "ra"
    x = m if side == "left" else W - m

    # 제목 (두 줄: BLOCK / WINGS)
    tf = title_font(190)
    words = title.split()
    lines = [" ".join(words[: len(words) // 2 or 1]), " ".join(words[len(words) // 2 or 1 :])] if len(words) > 1 else [title]
    y = 70
    for ln in lines:
        if ln:
            outlined(d, (x, y), ln, tf, YELLOW, INK, 12, shadow=RED, anchor=anchor)
            y += 180

    # 한 줄 문구: 빨간 띠 위 흰 글자 (아래쪽)
    if tag:
        gf = tag_font(84)
        bw = d.textlength(tag, font=gf)
        bh = 120
        by = H - m - bh
        bx0 = m - 30 if tagside == "left" else W - m - bw - 60
        bx1 = bx0 + bw + 90
        sk = 28  # 기울기
        poly = [(bx0 + sk, by), (bx1 + sk, by), (bx1 - sk, by + bh), (bx0 - sk, by + bh)]
        d.polygon([(px + 8, py + 10) for px, py in poly], fill=INK)
        d.polygon(poly, fill=RED, outline=INK)
        d.line(poly + [poly[0]], fill=INK, width=8)
        outlined(d, ((bx0 + bx1) / 2, by + bh / 2 + 4), tag, gf, (255, 255, 255), INK, 6, anchor="mm")

    # 딱지 (PVP 등)
    if badge:
        bf = tag_font(60)
        bw = d.textlength(badge, font=bf) + 70
        bx = W - m - bw if side == "left" else m
        d.rounded_rectangle((bx + 6, m + 8, bx + bw + 6, m + 98), 24, fill=INK)
        d.rounded_rectangle((bx, m, bx + bw, m + 90), 24, fill=YELLOW, outline=INK, width=7)
        d.text((bx + bw / 2, m + 47), badge, font=bf, fill=INK, anchor="mm")

    # 테두리 (로블록스가 모서리를 둥글게 잘라서 안쪽에 그림)
    if frame:
        d.rounded_rectangle((10, 10, W - 11, H - 11), 36, outline=INK, width=14)
        d.rounded_rectangle((22, 22, W - 23, H - 23), 28, outline=YELLOW, width=9)

    im.save(out, quality=95)
    print("저장:", out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--title", default="BLOCK WINGS")
    ap.add_argument("--tag", default="")
    ap.add_argument("--side", default="left", choices=["left", "right"])
    ap.add_argument("--badge", default="")
    ap.add_argument("--noframe", action="store_true")
    ap.add_argument("--tagside", default=None, choices=["left", "right"])
    a = ap.parse_args()
    make(a.src, a.out, a.title, a.tag, a.side, a.badge, not a.noframe, a.tagside)
