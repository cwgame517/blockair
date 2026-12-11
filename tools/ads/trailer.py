"""짧은 트레일러 편집 (게임 페이지 동영상·광고, 30초 이하, 1920x1080 30fps mp4).

컷 목록 파일(한 줄에 한 컷):  파일  시작초  끝초  [화면 글자]
  clips/c1.mp4  3.0  5.5  DOGFIGHT!
  clips/c2.mp4  10   12.5
  # 로 시작하는 줄은 무시

  python trailer.py cuts.txt out.mp4 --music bgm.mp3 --end end.png

--end   마지막 1.5초에 보일 끝 그림 (thumb.py 로 만든 그림 등). 비우면 없음.
--music 배경음 (끝 1초 서서히 작아짐). 비우면 원래 게임 소리.
ffmpeg 가 필요하다.
"""
import argparse
import os
import shlex
import subprocess
import tempfile

FONT_CANDIDATES = [
    "/usr/share/fonts/opentype/inter/InterDisplay-BlackItalic.otf",
    "C:/Windows/Fonts/ariblk.ttf",
]
MAX_LEN = 30.0
VF = "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,fps=30,format=yuv420p"


def run(args):
    subprocess.run(args, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def font_path():
    for p in FONT_CANDIDATES:
        if os.path.exists(p):
            return p.replace(":", "\\:")
    return ""


def cut(src, a, b, text, out):
    vf = VF
    if text:
        t = text.replace("'", "\u2019").replace(":", "\\:")
        vf += (
            f",drawtext=fontfile='{font_path()}':text='{t}':fontsize=110:fontcolor=0xFFD04A"
            ":borderw=10:bordercolor=0x10131B:x=(w-tw)/2:y=h-th-110"
            f":alpha='min(1,(t)*4)'"
        )
    run(["ffmpeg", "-y", "-ss", str(a), "-to", str(b), "-i", src, "-vf", vf,
         "-af", "aresample=48000,aformat=channel_layouts=stereo",
         "-c:v", "libx264", "-crf", "18", "-preset", "medium", "-c:a", "aac", "-b:a", "160k", out])


def end_card(img, out, sec=1.5):
    run(["ffmpeg", "-y", "-loop", "1", "-t", str(sec), "-i", img,
         "-f", "lavfi", "-t", str(sec), "-i", "anullsrc=r=48000:cl=stereo",
         "-vf", VF + ",fade=t=in:st=0:d=0.25", "-c:v", "libx264", "-crf", "18", "-c:a", "aac", "-shortest", out])


def has_audio(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a", "-show_entries", "stream=index",
                        "-of", "csv=p=0", path], capture_output=True, text=True)
    return bool(r.stdout.strip())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cuts")
    ap.add_argument("out")
    ap.add_argument("--music", default="")
    ap.add_argument("--end", default="")
    a = ap.parse_args()

    base = os.path.dirname(os.path.abspath(a.cuts))
    rows = []
    for line in open(a.cuts, encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        p = shlex.split(line)
        rows.append((os.path.join(base, p[0]), float(p[1]), float(p[2]), " ".join(p[3:])))

    tmp = tempfile.mkdtemp()
    parts, total = [], 0.0
    for i, (src, s, e, text) in enumerate(rows):
        dur = e - s
        if total + dur > MAX_LEN - (1.5 if a.end else 0):
            print("30초를 넘어 뒤 컷은 뺌:", src)
            break
        out = os.path.join(tmp, f"p{i}.mp4")
        if not has_audio(src):  # 소리 없는 녹화본이면 빈 소리를 붙여 이어 붙이기가 되게
            fixed = os.path.join(tmp, f"a{i}.mp4")
            run(["ffmpeg", "-y", "-i", src, "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
                 "-c:v", "copy", "-c:a", "aac", "-shortest", fixed])
            src = fixed
        cut(src, s, e, text, out)
        parts.append(out)
        total += dur
    if a.end:
        out = os.path.join(tmp, "end.mp4")
        end_card(a.end, out)
        parts.append(out)
        total += 1.5

    lst = os.path.join(tmp, "list.txt")
    with open(lst, "w") as f:
        for p in parts:
            f.write(f"file '{p}'\n")
    joined = os.path.join(tmp, "joined.mp4")
    run(["ffmpeg", "-y", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", joined])

    if a.music:
        run(["ffmpeg", "-y", "-i", joined, "-stream_loop", "-1", "-i", a.music,
             "-filter_complex", f"[1:a]atrim=0:{total},afade=t=out:st={max(0, total - 1)}:d=1,volume=0.9[m]",
             "-map", "0:v", "-map", "[m]", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-t", str(total), a.out])
    else:
        run(["ffmpeg", "-y", "-i", joined, "-c", "copy", a.out])
    print(f"저장: {a.out} ({total:.1f}초)")


if __name__ == "__main__":
    main()
