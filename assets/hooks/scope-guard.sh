#!/bin/sh
# Dev Harness - scope guard (macOS/Linux, PreToolUse)
#
# 두 가지 조사 경계를 hook 단에서 강제한다. 산문 규칙만으로는 규칙을 어기는 쪽과 읽는 쪽이 같아 저항이 없다.
#   A. 문서 모드: .claude/.doc-scope.json 이 있으면 allow 에 없는 조사 채널(structure/web/context7)을 막는다.
#   B. 소스 읽기: .claude/hooks/scope-guard.json 의 sourcePaths(엔진·패키지 소스) 아래를 읽거나 검색하면,
#      사용자 승인 마커 .claude/.source-allow.json 이 없는 한 막는다. 프로젝트 코드는 대상이 아니다.
# 마커는 만든 세션에서만, 6시간 동안만 유효하다. 해제를 잊어도 다음 대화가 막히지 않게 하기 위해서다.
# 의존: python3. 없거나 입력·설정을 못 읽으면 통과한다(이 hook 으로 작업이 멈추지 않게).

HOOK_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(CDPATH= cd -- "$HOOK_DIR/../.." && pwd)}"

if ! command -v python3 >/dev/null 2>&1; then
    echo "scope-guard: python3 없음 → 통과" >&2
    exit 0
fi

HOOK_INPUT="$(cat)"
export HOOK_INPUT PROJECT_DIR
exec python3 - <<'PY'
import json, os, re, sys
from datetime import datetime, timezone

TTL_HOURS = 6
try:
    data = json.loads(os.environ.get("HOOK_INPUT") or "")
except Exception:
    sys.exit(0)
if not isinstance(data, dict):
    sys.exit(0)

project = os.environ.get("PROJECT_DIR") or os.getcwd()
session = str(data.get("session_id") or "")
tool = str(data.get("tool_name") or "")
ti = data.get("tool_input") or {}
if not isinstance(ti, dict):
    ti = {}


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                             "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}, ensure_ascii=False))
    sys.exit(0)


def active_marker(path):
    """유효한 마커면 dict, 아니면 None. 다른 세션 마커는 무시, 만료 마커는 지운다."""
    if not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8-sig") as f:
            m = json.load(f)
    except Exception:
        return None
    if not isinstance(m, dict):
        return None
    if m.get("session_id") and session and m["session_id"] != session:
        return None
    created = m.get("created")
    if created:
        try:
            dt = datetime.fromisoformat(str(created).replace("Z", "+00:00"))
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            if (datetime.now(timezone.utc) - dt).total_seconds() > TTL_HOURS * 3600:
                try:
                    os.remove(path)
                except OSError:
                    pass
                return None
        except Exception:
            pass
    return m


command = str(ti.get("command") or "")
SEARCHY = re.compile(r"(?i)(^|[|;&`(\s])(rg|grep|egrep|ag|ack|fd|find|tree|Select-String|sls|Get-ChildItem|gci)\b")
is_searchy = bool(SEARCHY.search(command) or re.search(r"(?i)\bls\s+-\w*[Rr]", command) or re.search(r"(?i)\bdir\s+/s", command))

# ---------------- A. 문서 모드 ----------------
doc = active_marker(os.path.join(project, ".claude", ".doc-scope.json"))
if doc is not None:
    allowed = doc.get("allow") or []
    need = None
    if tool in ("Grep", "Glob"):
        need = "structure"
    elif tool in ("WebSearch", "WebFetch"):
        need = "web"
    elif "context7" in tool:
        need = "context7"
    elif tool in ("Task", "Agent"):
        sub = str(ti.get("subagent_type") or ti.get("agent_type") or ti.get("name") or "")
        # doc-writer 는 탐색 도구가 없는 문서 전용 Agent 라 항상 허용한다.
        if not re.fullmatch(r"doc[-_]writer", sub):
            need = "structure"
    elif tool in ("Bash", "PowerShell") and is_searchy:
        need = "structure"
    if need and need not in allowed:
        label = {"structure": "프로젝트 구조 확인·코드 탐색", "web": "인터넷 검색", "context7": "Context7 문서 조회"}[need]
        deny(f"""[문서 작성 모드] '{label}' 은(는) 아직 사용자 승인을 받지 않은 조사 채널입니다.

이 모드에서는 사용자가 직접 참조로 넣은 파일만 근거로 씁니다. 스스로 조사하지 마세요.
1. 지금까지 쓴 초안에서 비어 있는 항목을 모읍니다.
2. 필요한 조사 채널(인터넷 검색 / Context7 / 프로젝트 구조 확인)을 사용자에게 한 번에 묻습니다.
3. 승인받은 채널만 .claude/.doc-scope.json 의 allow 배열에 추가한 뒤 다시 시도합니다 (이번 건은 "{need}").

문서 작업이 끝났으면 .claude/.doc-scope.json 을 삭제해 모드를 해제합니다.""")

# ---------------- B. 엔진·패키지 소스 ----------------
if tool not in ("Read", "Grep", "Glob", "Bash", "PowerShell"):
    sys.exit(0)
if tool in ("Bash", "PowerShell"):
    READY = re.compile(r"(?i)(^|[|;&`(\s])(cat|head|tail|less|more|sed|awk|type|gc|Get-Content|strings)\b")
    if not (is_searchy or READY.search(command)):
        sys.exit(0)

cfg_path = os.path.join(project, ".claude", "hooks", "scope-guard.json")
try:
    with open(cfg_path, encoding="utf-8-sig") as f:
        cfg = json.load(f)
except Exception:
    sys.exit(0)
sources = [str(s) for s in (cfg.get("sourcePaths") or []) if str(s).strip()] if isinstance(cfg, dict) else []
if not sources:
    sys.exit(0)
if active_marker(os.path.join(project, ".claude", ".source-allow.json")) is not None:
    sys.exit(0)

base = str(data.get("cwd") or project)
CASE_FOLD = os.name == "nt" or sys.platform == "darwin"


def norm(p, base_dir):
    """비교용 정규화: 절대 경로, 슬래시 통일, 끝 슬래시 제거. 와일드카드는 그 앞까지만 쓴다."""
    if not p or not str(p).strip():
        return None
    p = str(p).strip().strip("\"'")
    m = re.search(r"[*?\[{]", p)
    if m:
        p = p[:m.start()]
    if not p.strip():
        p = "."
    p = os.path.expanduser(p)
    if not os.path.isabs(p):
        p = os.path.join(base_dir, p)
    p = os.path.normpath(p).replace("\\", "/").rstrip("/") or "/"
    return p.lower() if CASE_FOLD else p


norm_sources = []
for s in sources:
    n = norm(s, project)
    if n:
        rel = s.replace("\\", "/").strip("/")
        norm_sources.append((s, n, rel.lower() if CASE_FOLD else rel))

def expand_braces(p, depth=0):
    """Glob 의 {a,b} 를 펼친다. '{uv.lock,.venv/...}'처럼 중괄호로 시작하는 패턴이 검사를 비껴가지 않게."""
    m = re.search(r"\{([^{}]*)\}", p)
    if not m or depth > 4:
        return [p]
    out = []
    for alt in m.group(1).split(","):
        out += expand_braces(p[:m.start()] + alt + p[m.end():], depth + 1)
    return out[:64]


hit = target = None
if tool in ("Read", "Grep", "Glob"):
    cands = []
    if tool == "Read":
        cands.append(ti.get("file_path"))
    else:
        path_arg = ti.get("path")
        if path_arg:
            cands.append(path_arg)
        if tool == "Glob" and ti.get("pattern"):
            for alt in expand_braces(str(ti["pattern"])):
                cands.append(os.path.join(path_arg, alt) if path_arg else alt)
    for c in cands:
        n = norm(c, base)
        if not n:
            continue
        for raw, sn, _ in norm_sources:
            if n == sn or n.startswith(sn.rstrip("/") + "/"):
                hit, target = raw, c
                break
        if hit:
            break
else:
    cmd = command.replace("\\", "/")
    cmd_cmp = cmd.lower() if CASE_FOLD else cmd
    for raw, sn, rel in norm_sources:
        if sn in cmd_cmp or (rel and rel in cmd_cmp):
            hit, target = raw, command
            break

if not hit:
    sys.exit(0)

deny(f"""[조사 범위] '{target}' 은(는) 엔진·패키지 소스입니다 (scope-guard.json sourcePaths: {hit}).
엔진·패키지 소스는 읽기 전에 사용자에게 묻습니다. 프로젝트 코드는 이 제한과 무관합니다.
1. 공식 문서(.claude/harness-stack.md §12 의 URL, Context7, 웹)로 먼저 확인했는지 봅니다. 대부분 여기서 끝납니다.
2. 그래도 소스가 필요하면, 문서로 무엇이 부족한지 한 줄과 함께 사용자에게 소스 조사 허락을 묻습니다.
3. 승인되면 .claude/.source-allow.json 에 {{"session_id":"<이번 세션 id>","created":"<UTC ISO8601>"}} 를 쓰고 다시 시도합니다.
   이 승인은 이번 세션에서 {TTL_HOURS}시간 동안만 유효합니다. 승인 없이 마커를 만들지 않습니다.""")
PY
