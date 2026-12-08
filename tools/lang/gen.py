"""영어 번역표(tools/lang/en.tsv)를 게임 모듈(src/shared/Lang/en.luau)로 만든다.
코드에서 새 한국어 문구를 찾아 번역이 빠진 것을 알려 준다.

  python3 tools/lang/gen.py            # en.luau 만들기 + 빠진 문구 목록
  python3 tools/lang/gen.py --missing  # 빠진 문구를 tools/lang/missing.tsv 로 (오른쪽 칸에 영어를 써서 en.tsv 끝에 붙이면 됨)

en.tsv: 한 줄에 「한국어<TAB>영어」. 줄바꿈은 \\n, 바뀌는 자리는 {1} {2} … (영어에서 순서를 바꿔도 됨).
"""
import json, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TSV = os.path.join(ROOT, 'tools', 'lang', 'en.tsv')
OUT = os.path.join(ROOT, 'src', 'shared', 'Lang', 'en.luau')

def lua_str(s):
    s = s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
    return '"' + s + '"'

def unesc(s):
    return s.replace('\\n', '\n')

pairs = {}
for line in open(TSV, encoding='utf8'):
    line = line.rstrip('\n')
    if not line or line.startswith('#') or '\t' not in line:
        continue
    ko, en = line.split('\t', 1)
    if en.strip():
        pairs[unesc(ko)] = unesc(en)

with open(OUT, 'w', encoding='utf8') as f:
    f.write('--!strict\n-- 자동 생성 파일: tools/lang/gen.py 가 tools/lang/en.tsv 에서 만든다. 직접 고치지 말고 en.tsv 를 고쳐요.\n')
    f.write('-- 한국어 화면 문구(바뀌는 자리는 {1} {2} …) → 영어\n')
    f.write('return {\n')
    for ko in sorted(pairs):
        f.write(f'\t[{lua_str(ko)}] = {lua_str(pairs[ko])},\n')
    f.write('} :: { [string]: string }\n')
print(f'en.luau: {len(pairs)}개')

found = json.loads(subprocess.check_output([sys.executable, os.path.join(ROOT, 'tools', 'lang', 'extract.py')], cwd=ROOT))
missing = [k for k in found if k not in pairs]
print(f'코드의 문구 {len(found)}개 중 번역 없는 것 {len(missing)}개')
if '--missing' in sys.argv:
    with open(os.path.join(ROOT, 'tools', 'lang', 'missing.tsv'), 'w', encoding='utf8') as f:
        for k in missing:
            f.write(k.replace('\n', '\\n') + '\t\n')
else:
    for k in missing[:40]:
        print('  ', k.replace('\n', '\\n'), '  ←', found[k][0])
