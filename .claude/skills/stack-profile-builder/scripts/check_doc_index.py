#!/usr/bin/env python3
"""정본 문서와 그 색인이 맞는지 검사한다.

사용:
  python check_doc_index.py <문서.md>               # 길이·절 목록만 (색인이 필요한지)
  python check_doc_index.py <문서.md> <색인.md>     # 색인의 절 경로가 문서에 실제로 있는지

색인 표의 절 경로는 백틱 안에 `## 부모 > ### 자식` 형태로 쓴다. 각 조각의 제목은 문서 제목의
앞부분과 일치하면 맞은 것으로 본다(`### 배경`은 `### 배경 — 깊이는 명도 차로` 와 일치).

종료 코드: 색인에 문서에 없는 절 경로가 있으면 1.
"""
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass

INDEX_THRESHOLD = 300


def headings(path):
    """(줄, 레벨, 제목, 조상 [(레벨, 제목)]) 목록. 코드 블록 안의 # 은 무시한다."""
    out, stack, fence = [], [], False
    with open(path, encoding="utf-8-sig") as f:
        lines = f.read().splitlines()
    for i, line in enumerate(lines, 1):
        if re.match(r"^\s*(```|~~~)", line):
            fence = not fence
            continue
        if fence:
            continue
        m = re.match(r"^(#{1,6})\s+(.+?)\s*#*\s*$", line)
        if not m:
            continue
        lvl, title = len(m.group(1)), m.group(2).strip()
        while stack and stack[-1][0] >= lvl:
            stack.pop()
        out.append((i, lvl, title, list(stack)))
        stack.append((lvl, title))
    return out, len(lines)


def parse_path(s):
    segs = []
    for part in s.split(">"):
        m = re.match(r"^\s*(#{1,6})\s+(.+?)\s*$", part)
        if not m:
            return None
        segs.append((len(m.group(1)), m.group(2).strip()))
    return segs or None


def norm(t):
    return re.sub(r"\s+", " ", t).strip().lower()


def starts(title, seg):
    """제목이 seg 로 시작하고 바로 뒤가 단어 문자가 아니면 참 ('View' 는 'ViewBase' 와 불일치)."""
    t, s = norm(title), norm(seg)
    return t == s or (t.startswith(s) and not t[len(s)].isalnum() and t[len(s)] != "_")


def matches(h, segs):
    """제목 h 가 경로 segs 의 마지막 조각이고, 앞 조각들이 순서대로 조상에 있는가."""
    _, lvl, title, anc = h
    last_lvl, last_title = segs[-1]
    if lvl != last_lvl or not starts(title, last_title):
        return False
    j = 0
    for a_lvl, a_title in anc:
        if j < len(segs) - 1 and a_lvl == segs[j][0] and starts(a_title, segs[j][1]):
            j += 1
    return j == len(segs) - 1


def index_paths(path):
    paths = []
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            if not line.lstrip().startswith("|"):
                continue
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if len(cells) < 2 or set(cells[-1]) <= set("-: "):
                continue
            for code in re.findall(r"`([^`]+)`", cells[-1]):
                segs = parse_path(code)
                if segs:
                    paths.append((code, segs))
    return paths


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    doc = sys.argv[1]
    hs, n_lines = headings(doc)
    print(f"문서: {doc} — {n_lines}줄, 절 {len(hs)}개")
    if len(sys.argv) < 3:
        if n_lines > INDEX_THRESHOLD:
            print(f"WARN  {INDEX_THRESHOLD}줄을 넘습니다. .claude/reference/<문서>-index.md 색인을 만드세요.")
        else:
            print("INFO  색인 없이 통째로 읽어도 되는 길이입니다.")
        return 0

    errors = 0
    paths = index_paths(sys.argv[2])
    used = set()
    for code, segs in paths:
        hit = [h for h in hs if matches(h, segs)]
        if not hit:
            print(f"ERROR 색인의 절 경로가 문서에 없음: `{code}`")
            errors += 1
            continue
        if len(hit) > 1:
            print(f"WARN  절 경로가 여러 절과 일치함(부모를 붙여 구분): `{code}` → 줄 {[h[0] for h in hit]}")
        for h in hit:
            used.add(h[0])
            # 조상도 덮인 것으로 본다
            for a_lvl, a_title in h[3]:
                for g in hs:
                    if g[1] == a_lvl and g[2] == a_title:
                        used.add(g[0])

    levels = sorted({h[1] for h in hs})[:2]
    for h in hs:
        if h[1] in levels and h[0] not in used and not any(
                g[0] in used for g in hs if g[3] and (h[1], h[2]) in g[3]):
            print(f"WARN  색인에서 가리키지 않는 큰 절: {'#' * h[1]} {h[2]} (줄 {h[0]})")
    if re.search(r"\b줄\s*\d+|line\s*\d+", open(sys.argv[2], encoding="utf-8-sig").read(), re.I):
        print("WARN  색인에 줄 번호가 적혀 있습니다. 문서가 바뀌면 틀리므로 절 경로만 적으세요.")
    print(f"\n결과: 절 경로 {len(paths)}개 검사, ERROR {errors}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
