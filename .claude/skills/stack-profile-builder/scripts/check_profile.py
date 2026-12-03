#!/usr/bin/env python3
"""dev-harness 스택 프로필 검증기.

references/stacks/<id>.md (정식, source: profile) 또는 <project>/.claude/harness-stack.md
(초안, source: derived)를 _template.md 형식과 assets/HOOK-README.md 의 gates.json 스키마에
맞는지 검사한다. 외부 의존성 없음(PyYAML 이 있으면 사용).

사용:
  python check_profile.py <profile.md> [--mode profile|derived] [--repo <dev-harness 루트>]

종료 코드: ERROR 가 있으면 1, 없으면 0.
"""
import argparse
import json
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass

CONF_VOCAB = ("확인됨(파일)", "사용자 입력", "조사", "추정")
CONF_KEYS = ("build", "runtime", "test", "tools", "libraries")
GATE_TYPES = ("command", "mcp", "manual")
COMMON_KEYS = {"id", "name", "type", "enabled", "requires", "onFail", "_comment"}
COMMAND_KEYS = {"command", "commandWindows", "shell", "cwd", "env", "timeoutSec", "exitCodes",
                "runForSec", "failOnEarlyExit", "logFile", "ignoreRegex", "failRegex",
                "passRegex", "detailRegex"}
MCP_KEYS = {"url", "protocolVersion", "clientName", "timeoutSec", "steps", "tool", "args",
            "passRegex", "failRegex", "ignoreRegex", "detailRegex", "capture"}
MANUAL_KEYS = {"checklist"}
TOP_KEYS = {"_comment", "version", "stack", "cwd", "shell", "timeoutSec", "maxDetailLines",
            "mcp", "gates", "env"}
REGEX_KEYS = ("ignoreRegex", "failRegex", "passRegex", "detailRegex", "untilRegex")
WIN_SHIMS = re.compile(r"^\s*(npm|npx|yarn|pnpm|bun|ng|nx|tsc|vite|vitest|jest|eslint|next)\b")

results = []  # (level, msg)


def err(m):
    results.append(("ERROR", m))


def warn(m):
    results.append(("WARN", m))


def info(m):
    results.append(("INFO", m))


# ---------- frontmatter ----------

def _scalar(v):
    v = v.strip()
    if not v:
        return None
    if v.startswith("[") and v.endswith("]"):
        inner = v[1:-1].strip()
        if not inner:
            return []
        return [_scalar(x) for x in re.findall(r'"[^"]*"|\'[^\']*\'|[^,]+', inner) if x.strip()]
    if (v[0] == v[-1]) and v[0] in "\"'" and len(v) >= 2:
        return v[1:-1]
    return v


def _strip_comment(line):
    out, q = [], None
    for i, ch in enumerate(line):
        if q:
            if ch == q:
                q = None
        elif ch in "\"'":
            q = ch
        elif ch == "#" and (i == 0 or line[i - 1] in " \t"):
            break
        out.append(ch)
    return "".join(out).rstrip()


def mini_yaml(text):
    """frontmatter 용 최소 파서: 2단계 맵, 인라인 리스트, 주석."""
    root, cur = {}, None
    for raw in text.splitlines():
        line = _strip_comment(raw)
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        m = re.match(r"\s*([A-Za-z_][\w-]*)\s*:(.*)$", line)
        if not m:
            continue
        key, val = m.group(1), m.group(2)
        if indent == 0:
            if val.strip():
                root[key] = _scalar(val)
                cur = None
            else:
                root[key] = {}
                cur = root[key]
        elif cur is not None:
            cur[key] = _scalar(val)
    return root


def parse_frontmatter(text):
    if not text.startswith("---"):
        return None, text
    end = re.search(r"^---\s*$", text[3:], re.M)
    if not end:
        return None, text
    fm_text = text[3:3 + end.start()]
    body = text[3 + end.end():]
    try:
        import yaml  # type: ignore
        data = yaml.safe_load(fm_text) or {}
    except ImportError:
        data = mini_yaml(fm_text)
    except Exception as e:  # yaml 문법 에러
        err(f"frontmatter YAML 파싱 실패: {e}")
        data = mini_yaml(fm_text)
    return data, body


# ---------- sections ----------

def split_sections(body):
    heads = list(re.finditer(r"^##\s+(\d+)\.\s*(.*)$", body, re.M))
    secs = {}
    for i, h in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(body)
        secs.setdefault(int(h.group(1)), body[h.end():end])
    return secs, [int(h.group(1)) for h in heads]


# ---------- gates ----------

def check_regex(where, pat):
    if not isinstance(pat, str):
        err(f"{where}: regex 는 문자열이어야 함")
        return
    try:
        re.compile(pat)
    except re.error as e:
        warn(f"{where}: Python 정규식으로 컴파일 안 됨({e}). .NET/Python 공통 문법인지 확인")


def check_step(where, st):
    kinds = [k for k in ("tool", "resource", "sleepSec", "poll") if k in st]
    if len(kinds) != 1:
        err(f"{where}: step 은 tool/resource/sleepSec/poll 중 정확히 하나를 가져야 함 (현재 {kinds or '없음'})")
    if "poll" in st:
        p = st["poll"]
        if not isinstance(p, dict) or not ("tool" in p or "resource" in p) or "untilRegex" not in p:
            err(f"{where}: poll 에는 tool|resource 와 untilRegex 가 필요")
        elif "untilRegex" in p:
            check_regex(f"{where}.poll.untilRegex", p["untilRegex"])
    for k in REGEX_KEYS:
        if k in st:
            check_regex(f"{where}.{k}", st[k])
    poll = st.get("poll") if isinstance(st.get("poll"), dict) else {}
    tool = st.get("tool") or poll.get("tool")
    if isinstance(tool, str) and re.search(r"[<{]", tool):
        info(f"{where}: 툴 이름 플레이스홀더 '{tool}' — 확인 필요로 표시됐는지 확인")


def check_gates(cfg, stack_id, src):
    if not isinstance(cfg, dict):
        err(f"{src}: gates 설정이 JSON 객체가 아님")
        return
    for k in cfg:
        if k not in TOP_KEYS:
            warn(f"{src}: 알 수 없는 최상위 키 '{k}'")
    if cfg.get("version") != 1:
        err(f"{src}: version 은 1 이어야 함")
    if stack_id and cfg.get("stack") not in (stack_id, None):
        warn(f"{src}: stack '{cfg.get('stack')}' 이 프로필 id '{stack_id}' 와 다름")
    gates = cfg.get("gates")
    if not isinstance(gates, list) or not gates:
        err(f"{src}: gates 배열이 비었거나 없음")
        return
    ids = [g.get("id") for g in gates if isinstance(g, dict)]
    for need in (1, 2, 3):
        c = ids.count(need)
        if c == 0:
            warn(f"{src}: gate id {need} 정의 없음 → 실행 시 '➖ 스킵'. 의도가 아니면 manual 로라도 두기")
        elif c > 1:
            err(f"{src}: gate id {need} 가 {c}번 정의됨")
    for i in ids:
        if i not in (1, 2, 3):
            warn(f"{src}: gate id {i} 는 1~3 밖이라 무시됨")
    has_mcp = False
    for g in gates:
        if not isinstance(g, dict):
            err(f"{src}: gate 항목이 객체가 아님")
            continue
        w = f"{src} gate {g.get('id')}"
        t = g.get("type")
        if t not in GATE_TYPES:
            err(f"{w}: type '{t}' 는 command|mcp|manual 중 하나여야 함")
            continue
        if not g.get("name"):
            warn(f"{w}: name 없음 (뷰어 카드 제목)")
        allowed = COMMON_KEYS | {"command": COMMAND_KEYS, "mcp": MCP_KEYS, "manual": MANUAL_KEYS}[t]
        for k in g:
            if k not in allowed:
                warn(f"{w}: type {t} 에서 쓰이지 않는 키 '{k}'")
        if g.get("onFail") not in (None, "block", "warn"):
            err(f"{w}: onFail 은 block|warn")
        for k in REGEX_KEYS:
            if k in g:
                check_regex(f"{w}.{k}", g[k])
        if t == "command":
            cmd = g.get("command")
            if not cmd or not (isinstance(cmd, str) or (isinstance(cmd, list) and all(isinstance(x, str) for x in cmd))):
                err(f"{w}: command 는 비어 있지 않은 문자열 또는 문자열 배열이어야 함")
            elif isinstance(cmd, str) and WIN_SHIMS.match(cmd) and "commandWindows" not in g:
                warn(f"{w}: '{cmd.split()[0]}' 는 Windows 에서 .cmd shim 이라 commandWindows(예: npm.cmd …) 권장")
            if "exitCodes" in g and not (isinstance(g["exitCodes"], list) and all(isinstance(x, int) for x in g["exitCodes"])):
                err(f"{w}: exitCodes 는 정수 배열")
            if "runForSec" in g and not isinstance(g["runForSec"], (int, float)):
                err(f"{w}: runForSec 는 숫자")
            if "runForSec" in g and "exitCodes" in g:
                info(f"{w}: runForSec 가 있으면 exitCodes 는 평가되지 않음")
        elif t == "mcp":
            has_mcp = True
            steps = g.get("steps")
            if steps is None and "tool" not in g:
                err(f"{w}: mcp 게이트에는 steps 또는 tool 이 필요")
            if steps is not None:
                if not isinstance(steps, list) or not steps:
                    err(f"{w}: steps 는 비어 있지 않은 배열")
                else:
                    for j, st in enumerate(steps):
                        if not isinstance(st, dict):
                            err(f"{w}.steps[{j}]: 객체가 아님")
                        else:
                            check_step(f"{w}.steps[{j}]", st)
        elif t == "manual":
            cl = g.get("checklist")
            if not (isinstance(cl, list) and cl and all(isinstance(x, str) for x in cl)):
                warn(f"{w}: manual 게이트에 checklist(문자열 배열)가 없음 → 사람이 무엇을 확인할지 모름")
    if has_mcp and not (isinstance(cfg.get("mcp"), dict) and cfg["mcp"].get("url")) and not any(
            isinstance(g, dict) and g.get("url") for g in gates):
        warn(f"{src}: mcp 게이트가 있는데 mcp.url 이 없음 (MCP_URL 환경변수에만 의존)")


def find_repo_root(start, explicit):
    if explicit:
        return explicit
    d = os.path.abspath(start)
    for _ in range(8):
        if os.path.isdir(os.path.join(d, "references", "stacks")) and os.path.isdir(os.path.join(d, "assets")):
            return d
        nd = os.path.dirname(d)
        if nd == d:
            break
        d = nd
    here = os.path.dirname(os.path.abspath(__file__))
    cand = os.path.abspath(os.path.join(here, "..", "..", "..", ".."))
    return cand if os.path.isdir(os.path.join(cand, "references", "stacks")) else None


# ---------- main ----------

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--mode", choices=("profile", "derived"))
    ap.add_argument("--repo")
    a = ap.parse_args()

    if not os.path.isfile(a.path):
        print(f"ERROR 파일 없음: {a.path}")
        return 1
    with open(a.path, encoding="utf-8-sig") as f:
        text = f.read()
    fname = os.path.basename(a.path)
    stem = os.path.splitext(fname)[0]

    fm, body = parse_frontmatter(text)
    if fm is None:
        err("frontmatter(--- ... ---)가 없음")
        fm = {}

    # 모드 결정
    source = fm.get("source")
    expected = a.mode or ("derived" if fname == "harness-stack.md" else "profile")
    if source not in ("profile", "derived"):
        err(f"source 는 profile|derived 여야 함 (현재 {source!r})")
    elif source != expected:
        err(f"source '{source}' 가 기대 모드 '{expected}' 와 다름 "
            f"({'harness-stack.md 는 derived' if fname == 'harness-stack.md' else 'references/stacks/<id>.md 는 profile'})")

    stack_id = fm.get("stack")
    if not stack_id or not isinstance(stack_id, str):
        err("stack id 없음")
    else:
        if "<" in stack_id:
            err(f"stack 이 템플릿 플레이스홀더 그대로: {stack_id}")
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", stack_id):
            err(f"stack id '{stack_id}' 는 소문자 kebab-case 여야 함")
        if expected == "profile" and stem != stack_id:
            err(f"파일명 '{fname}' 과 stack id '{stack_id}' 불일치 (파일명이 id)")
    dn = fm.get("display_name")
    if not dn or (isinstance(dn, str) and "<" in dn):
        err("display_name 없음 또는 플레이스홀더")

    match = fm.get("match")
    if not isinstance(match, dict):
        err("match 맵 없음")
    else:
        for k in ("languages", "frameworks", "markers"):
            v = match.get(k)
            if not isinstance(v, list) or not v:
                (warn if k == "frameworks" else err)(f"match.{k} 가 비어 있음 (0-E 매칭 키)")
            elif any(isinstance(x, str) and "<" in x for x in v):
                err(f"match.{k} 에 템플릿 플레이스홀더가 남음: {v}")
        langs = match.get("languages") or []
        if isinstance(langs, list) and any(isinstance(x, str) and x != x.lower() for x in langs):
            warn("match.languages 는 소문자 권장")

    conf = fm.get("confidence")
    conf_filled = isinstance(conf, dict) and any(v for v in conf.values())
    if expected == "derived":
        if not isinstance(conf, dict):
            err("derived 초안에는 confidence 맵이 필요")
        else:
            for k in CONF_KEYS:
                v = conf.get(k)
                if not v:
                    err(f"confidence.{k} 비어 있음")
                elif not any(str(v).startswith(x) for x in CONF_VOCAB):
                    err(f"confidence.{k} = '{v}' 는 {' / '.join(CONF_VOCAB)} 중 하나여야 함")
    elif conf_filled:
        err("정식 프로필(source: profile)에는 confidence 를 두지 않음. 불확실한 값은 본문에 '(확인 필요)'로")

    assets = fm.get("assets")
    repo = find_repo_root(os.path.dirname(a.path), a.repo)
    if isinstance(assets, str) and "<id>" in assets:
        err("assets 가 템플릿 플레이스홀더 그대로. 쓰지 않으면 줄을 지울 것")

    # 섹션
    secs, order = split_sections(body)
    missing = [n for n in range(1, 13) if n not in secs]
    if missing:
        err(f"섹션 누락: §{', §'.join(map(str, missing))} (해당 없으면 '해당 없음 — 이유'로 남길 것)")
    if order and order != sorted(order):
        warn(f"섹션 순서가 1→12 가 아님: {order}")
    for n, s in secs.items():
        if not re.sub(r"[\s|:\-()]", "", re.sub(r"^\s*-\s*[^:\n]+:\s*$", "", s, flags=re.M)):
            warn(f"§{n} 내용이 비어 있음")

    # §11 gates
    s11 = secs.get(11, "")
    blocks = re.findall(r"```json\s*\n(.*?)```", s11, re.S)
    gates_checked = False
    for b in blocks:
        try:
            cfg = json.loads(b)
        except json.JSONDecodeError as e:
            err(f"§11 JSON 파싱 실패: {e} (엄격 JSON, 주석 금지 → \"_comment\")")
            continue
        if isinstance(cfg, dict) and "gates" in cfg:
            check_gates(cfg, stack_id, "§11")
            gates_checked = True
    m = re.search(r"assets/stacks/[\w.-]+/gates\.json", s11)
    if m:
        p = os.path.join(repo or "", m.group(0)) if repo else None
        if p and os.path.isfile(p):
            try:
                with open(p, encoding="utf-8-sig") as f:
                    check_gates(json.load(f), stack_id, m.group(0))
                gates_checked = True
            except json.JSONDecodeError as e:
                err(f"{m.group(0)} JSON 파싱 실패: {e}")
        elif blocks:
            info(f"§11 이 {m.group(0)} 을 언급하지만 파일이 없음 (인라인 블록으로 검사)")
        else:
            err(f"§11 이 {m.group(0)} 을 가리키는데 파일을 찾을 수 없음 (repo={repo})")
    if not gates_checked:
        err("§11 에서 gates 설정(인라인 ```json 블록 또는 assets/stacks/<id>/gates.json)을 찾지 못함")
    if blocks and m and os.path.isfile(os.path.join(repo or "", m.group(0))):
        warn("§11 인라인 gates 와 assets 파일이 둘 다 있음 → 내용이 갈라질 수 있으니 한 곳에만")

    # 정식 프로필: 프로젝트 고유 값 누출
    if expected == "profile":
        # 드라이브 문자 바로 앞에 글자가 있으면(예: regex 의 'local:\s+') 경로가 아니다
        leaks = re.findall(r"(?:(?<![A-Za-z0-9_])[A-Za-z]:\\\\?[A-Za-z0-9_][^\s`'\"]*|/(?:Users|home)/[^\s`'\"]+)", body)
        if leaks:
            warn(f"절대 경로로 보이는 값 {len(leaks)}개 (프로젝트 고유 값이면 플레이스홀더로): {leaks[:3]}")
        urls = re.findall(r"https?://(?!127\.0\.0\.1|localhost)\S+", secs.get(12, ""))
        if not urls:
            warn("§12 에 참조 URL 이 없음 (정식 프로필은 조사 출처를 남김)")

    todo = len(re.findall(r"확인 필요", body))
    guess = len(re.findall(r"추정", body))
    info(f"본문 '확인 필요' {todo}건, '추정' {guess}건")

    # 출력
    for lvl in ("ERROR", "WARN", "INFO"):
        for l, msg in results:
            if l == lvl:
                print(f"{l:5} {msg}")
    ne = sum(1 for l, _ in results if l == "ERROR")
    nw = sum(1 for l, _ in results if l == "WARN")
    print(f"\n결과: {fname} ({expected}) — ERROR {ne}, WARN {nw}")
    return 1 if ne else 0


if __name__ == "__main__":
    sys.exit(main())
