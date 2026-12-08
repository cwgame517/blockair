"""src 의 Luau 코드에서 한국어가 든 화면 문구를 모아 템플릿 목록으로 뽑는다.
- "..." / `...` 문자열, string.format 의 %d/%s, `{식}`, "a" .. 식 .. "b" 이어 붙이기를 {} 자리로 바꾼다.
- print/warn/error 줄과 주석, DevService(Studio 전용 명령)는 뺀다.
사용: python3 tools/lang/extract.py > tools/lang/templates.txt
"""
import os, re, sys, json

KO = re.compile(r'[가-힣]')
SKIP_FILES = {'DevService.luau', 'Build.luau'}
LOG = re.compile(r'^\s*(print|warn|error)\s*\(')

def strip_comment(line):
    # 문자열 밖의 -- 부터 지운다
    out = []; i = 0; q = None
    while i < len(line):
        c = line[i]
        if q:
            out.append(c)
            if c == '\\' and i + 1 < len(line):
                out.append(line[i+1]); i += 2; continue
            if c == q: q = None
        else:
            if c in '"`\'': q = c; out.append(c)
            elif line.startswith('--', i): break
            else: out.append(c)
        i += 1
    return ''.join(out)

def literals(line):
    """(시작, 끝, 따옴표, 내용) 목록"""
    res = []; i = 0
    while i < len(line):
        c = line[i]
        if c in '"`\'':
            j = i + 1; depth = 0
            while j < len(line):
                if line[j] == '\\': j += 2; continue
                if c == '`' and line[j] == '{': depth += 1
                elif c == '`' and line[j] == '}': depth -= 1
                elif line[j] == c and depth <= 0: break
                j += 1
            res.append((i, j + 1, c, line[i+1:j]))
            i = j + 1
        else:
            i += 1
    return res

def unescape(s):
    return s.replace('\\n', '\n').replace('\\"', '"').replace("\\'", "'").replace('\\\\', '\\')

FMT = re.compile(r'%[-+ #0]*\d*(?:\.\d+)?[dsfiqx]')
def to_tmpl(q, body):
    if q == '`':
        out = []; i = 0
        while i < len(body):
            if body[i] == '\\' and i + 1 < len(body):
                out.append(body[i:i+2]); i += 2; continue
            if body[i] == '{':
                d = 1; j = i + 1
                while j < len(body) and d:
                    if body[j] == '{': d += 1
                    elif body[j] == '}': d -= 1
                    j += 1
                out.append('\x00'); i = j; continue
            out.append(body[i]); i += 1
        s = ''.join(out)
    else:
        s = FMT.sub('\x00', body.replace('%%', '\x01'))
    s = unescape(s).replace('\x01', '%')
    return s

CONCAT_GAP = re.compile(r'^\s*\.\.\s*(.+?)\s*\.\.\s*$')
def balanced(e):
    return e.count('(') == e.count(')') and e.count('[') == e.count(']') and e.count('{') == e.count('}')

def number(t):
    n = 0; out = []
    for ch in t:
        if ch == '\x00':
            n += 1; out.append('{%d}' % n)
        else:
            out.append(ch)
    return ''.join(out)

found = {}
for root, _, files in os.walk('src'):
    for f in sorted(files):
        if not f.endswith('.luau') or f in SKIP_FILES: continue
        p = os.path.join(root, f)
        for ln, raw in enumerate(open(p, encoding='utf8'), 1):
            line = strip_comment(raw.rstrip('\n'))
            if LOG.match(line) or 'print(' in line and not KO.search(line.split('print(')[0]):
                if LOG.match(line): continue
            lits = literals(line)
            if not any(KO.search(l[3]) for l in lits): continue
            # 이어 붙이기 묶기
            groups = []; cur = None
            for k, (a, b, q, body) in enumerate(lits):
                t = to_tmpl(q, body)
                if cur is not None:
                    gap = line[cur['end']:a]
                    m = CONCAT_GAP.match(gap)
                    if m and balanced(m.group(1)) and '"' not in m.group(1):
                        cur['t'] += '\x00' + t; cur['end'] = b; continue
                    if re.match(r'^\s*\.\.\s*$', gap):
                        cur['t'] += t; cur['end'] = b; continue
                    groups.append(cur)
                cur = {'t': t, 'start': a, 'end': b}
            if cur: groups.append(cur)
            for g in groups:
                t = g['t']
                before = line[:g['start']]; after = line[g['end']:]
                if re.search(r'\.\.\s*$', before) and not re.search(r'\]\s*\.\.\s*$', before) or re.search(r'[\w\)\]]\s*\.\.\s*$', before):
                    t = '\x00' + t
                if re.match(r'^\s*\.\.', after):
                    t = t + '\x00'
                if not KO.search(t): continue
                # 줄바꿈이 든 것은 줄마다 따로도 넣는다 (table.concat 줄 단위 번역)
                parts = [t] + (t.split('\n') if '\n' in t else [])
                for s in parts:
                    if not KO.search(s): continue
                    key = number(s)
                    found.setdefault(key, []).append(f'{p}:{ln}')

json.dump({k: v[:3] for k, v in sorted(found.items())}, sys.stdout, ensure_ascii=False, indent=0)
