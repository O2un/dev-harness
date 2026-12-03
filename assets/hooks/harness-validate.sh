#!/bin/sh
# Dev Harness - Gate 1~3 자동 검증 Stop hook (macOS/Linux)
#
# .claude/hooks/gates.json 설정을 읽어 4단계 검증 게이트의 1~3단계를 자동으로 수행한다.
#   command : 셸 명령 실행 → exit code / failRegex / passRegex 로 판정 (빌드, 테스트, 프로세스 샘플링)
#   mcp     : MCP 서버(Streamable HTTP /mcp)에 JSON-RPC 로 tools/call · resources/read 를 순서대로 실행
#   manual  : 자동화 수단이 없음 → "🔧 수동 검증 필요" 로 기록하고 차단하지 않음
# 결과는 (a) Claude Stop 차단 {"decision":"block"} (b) artifacts/02-validation.md 두 곳에 남는다.
# gates.json 이 없거나 MCP 서버가 안 떠 있으면 차단하지 않고 "수동 검증 필요" 로 기록한 뒤 종료한다.
#
# 재시도 정책: 검증 실패 시 최대 VALIDATE_MAX_RETRIES(기본 2)회까지 {"decision":"block"} 로 Claude Stop 을
# 막고 수정을 유도한다. 그 이상 계속 실패하면 더 이상 막지 않는다(무한 루프 방지). stop_hook_active 로
# 재시도 사이클을 식별해 그때는 요청 마커 없이도 항상 재검증한다.
#
# 의존: python3 (gates.json 파싱, 명령 실행·타임아웃, MCP HTTP). curl/jq 불필요.
# 환경변수: CLAUDE_PROJECT_DIR, ARTIFACT_DIR, GATES_FILE, MCP_URL, VALIDATE_MAX_RETRIES
# stdout 에는 decision JSON 외에 아무것도 쓰지 않는다. 로그는 모두 stderr.

# ---- Stop hook 표준 입력(JSON, stdin) 읽기: stop_hook_active 확인 ----
HOOK_INPUT_JSON="$(cat 2>/dev/null || true)"
STOP_HOOK_ACTIVE="false"
if [ -n "$HOOK_INPUT_JSON" ] && command -v python3 >/dev/null 2>&1; then
    STOP_HOOK_ACTIVE="$(printf '%s' "$HOOK_INPUT_JSON" | python3 -c '
import json, sys
try:
    obj = json.load(sys.stdin)
    print("true" if obj.get("stop_hook_active") else "false")
except Exception:
    print("false")
' 2>/dev/null || echo false)"
fi

# ---- 프로젝트/artifacts 경로 해석 (open-viewer.sh 와 동일 규칙) ----
SCRIPT_PATH="$0"
HOOK_DIR="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$PROJECT_DIR" ]; then
    PROJECT_DIR="$(CDPATH= cd -- "$HOOK_DIR/../.." && pwd)"
fi
ARTIFACT_DIR="${ARTIFACT_DIR:-$PROJECT_DIR/artifacts}"
VALIDATION_FILE="$ARTIFACT_DIR/02-validation.md"
STATE_DIR="$HOOK_DIR/.viewer-state"
GATES_FILE="${GATES_FILE:-$HOOK_DIR/gates.json}"

log() { printf 'harness-validate: %s\n' "$1" >&2; }

# ---- 재시도 카운터 ----
FAIL_COUNT_FILE="$STATE_DIR/validate-fail-count.txt"
MAX_RETRIES="${VALIDATE_MAX_RETRIES:-2}"

get_fail_count() {
    if [ -f "$FAIL_COUNT_FILE" ]; then
        v="$(head -n 1 "$FAIL_COUNT_FILE" 2>/dev/null | tr -d '[:space:]')"
        case "$v" in ''|*[!0-9]*) printf '0' ;; *) printf '%s' "$v" ;; esac
    else
        printf '0'
    fi
}

set_fail_count() {
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    printf '%s\n' "$1" > "$FAIL_COUNT_FILE" 2>/dev/null || true
}

# ---- 트리거 게이트: artifacts/.viewer-state/validate-requested 마커가 있을 때만 검증한다.
#      tool-operator(없으면 Orchestrator)가 검증 준비를 마쳤을 때, 또는 사람이 직접 만든다.
#      stop_hook_active=true 면 마커 없이도 항상 재검증한다. ----
REQUEST_FILE="$ARTIFACT_DIR/.viewer-state/validate-requested"
LAST_RUN_FILE="$STATE_DIR/last-validated-ts.txt"
if [ "$STOP_HOOK_ACTIVE" = "true" ]; then
    log "stop_hook_active=true (retry continuation). Skipping trigger-file gate."
elif [ ! -f "$REQUEST_FILE" ]; then
    log "no validate-requested marker at $REQUEST_FILE. Skipping. Create it (or ask tool-operator to) to run validation."
    exit 0
else
    rm -f "$REQUEST_FILE" 2>/dev/null || true
    set_fail_count 0
fi

stamp_last_run() {
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    date '+%Y-%m-%dT%H:%M:%S' > "$LAST_RUN_FILE" 2>/dev/null || true
    # open-viewer.sh 가 소비하는 신호: 검증이 이번 사이클에 실제로 수행됐음을 알린다.
    touch "$STATE_DIR/validation-done" 2>/dev/null || true
}

now_ts() { date '+%Y-%m-%d %H:%M'; }
now_hm() { date '+%H:%M'; }

# ---- 02-validation.md 기록 ----
# write_validation <author> <name1> <st1> <name2> <st2> <name3> <st3> <detail>
write_validation() {
    author="$1"; n1="$2"; s1="$3"; n2="$4"; s2="$5"; n3="$6"; s3="$7"; detail="$8"
    stamp_last_run
    [ -d "$ARTIFACT_DIR" ] || mkdir -p "$ARTIFACT_DIR" 2>/dev/null || return 0
    hm="$(now_hm)"
    {
        printf '# 02. 검증 (4단계 게이트)\n\n'
        printf '작성: %s\n' "$author"
        printf '일시: %s\n\n' "$(now_ts)"
        printf '## 게이트 진행 요약\n'
        printf '| 단계 | 결과 | 시간 |\n'
        printf '| --- | --- | --- |\n'
        printf '| 1. %s | %s | %s |\n' "$n1" "$s1" "$hm"
        printf '| 2. %s | %s | %s |\n' "$n2" "$s2" "$hm"
        printf '| 3. %s | %s | %s |\n' "$n3" "$s3" "$hm"
        printf '| 4. 사용자 확인 | ⏳ 대기 (hooks 뷰어에서 제출 예정) | - |\n'
        printf '\n'
        [ -n "$detail" ] && printf '%s\n' "$detail"
    } > "$VALIDATION_FILE" 2>/dev/null || return 0
}

MANUAL_ST="🔧 수동 검증 필요"
DEF1="빌드/컴파일"; DEF2="런타임 시작·로그"; DEF3="자동 테스트"

if ! command -v python3 >/dev/null 2>&1; then
    write_validation "harness-validate hook (python3 없음 → 수동 검증 필요)" "$DEF1" "$MANUAL_ST" "$DEF2" "$MANUAL_ST" "$DEF3" "$MANUAL_ST" \
"> python3 이 없어 1~3단계 자동 검증을 건너뛰었습니다. python3 을 설치하거나 직접 확인 후 4단계에 입력하세요."
    exit 0
fi

if [ ! -f "$GATES_FILE" ]; then
    write_validation "harness-validate hook (gates.json 없음/오류 → 수동 검증 필요)" "$DEF1" "$MANUAL_ST" "$DEF2" "$MANUAL_ST" "$DEF3" "$MANUAL_ST" \
"## 수동 검증 체크리스트 (gates.json 미설정)
1. [ ] 빌드/컴파일 명령을 직접 실행해 에러가 없는지 확인
2. [ ] 애플리케이션(또는 에디터)을 실행해 시작 직후 에러 로그·예외가 없는지 확인
3. [ ] 자동 테스트를 직접 실행해 통과하는지 확인
4. [ ] 이상 시 로그를 복사해 debugger 에 전달

> gates.json 을 읽지 못해 1~3단계 자동 검증을 건너뛰었습니다 (파일 없음: $GATES_FILE). 직접 확인 후 4단계에 입력하세요."
    exit 0
fi

# ---- 게이트 엔진(python3): 1→2→3 순서로 실행하고 결과를 라인 프로토콜로 출력 ----
#   STACK|<stack>
#   ROW|<id>|<name b64>|<status b64>
#   DETAIL|<markdown b64>          (성공 시 "## 자동 검증 결과 ..." / 실패 시 실패 상세 포함)
#   RESULT|pass            또는    RESULT|fail|<prefix b64>|<reason detail b64>
#   CONFIG_ERROR|<msg b64>         (gates.json 파싱 실패)
RESULT_FILE="${TMPDIR:-/tmp}/harness-validate-result-$$.txt"
trap 'rm -f "$RESULT_FILE"' EXIT HUP INT TERM

GATES_FILE="$GATES_FILE" PROJECT_DIR="$PROJECT_DIR" MCP_URL="${MCP_URL:-}" PYTHONIOENCODING=utf-8 python3 - > "$RESULT_FILE" <<'PY'
import base64, json, os, re, signal, subprocess, sys, time, urllib.request, urllib.error

GATES_FILE = os.environ["GATES_FILE"]
PROJECT_DIR = os.environ["PROJECT_DIR"]
ENV_MCP_URL = os.environ.get("MCP_URL") or None
ST_PASS, ST_FAIL, ST_WAIT, ST_MANUAL, ST_SKIP = "✅ 통과", "❌ 실패", "⏳ 대기", "🔧 수동 검증 필요", "➖ 스킵"
DEFAULT_NAMES = ["빌드/컴파일", "런타임 시작·로그", "자동 테스트"]

def b64(s): return base64.b64encode(str(s).encode("utf-8")).decode("ascii")
def out(*parts): sys.stdout.write("|".join(parts) + "\n")
def log(msg): sys.stderr.write("harness-validate: %s\n" % msg)

try:
    with open(GATES_FILE, encoding="utf-8-sig") as f:
        cfg = json.load(f)
except Exception as e:
    out("CONFIG_ERROR", b64("%s: %s" % (GATES_FILE, e)))
    sys.exit(0)

def gp(obj, name, default=None):
    if isinstance(obj, dict) and obj.get(name) is not None:
        return obj[name]
    return default

def filter_lines(text, ignore_regex):
    lines = re.split(r"\r?\n", text or "")
    if ignore_regex:
        rx = re.compile(ignore_regex)
        lines = [l for l in lines if not rx.search(l)]
    return lines

def pick_detail(lines, detail_regex, max_lines):
    picked = []
    if detail_regex:
        try:
            for m in re.finditer(detail_regex, "\n".join(lines)):
                if m.group(0).strip():
                    picked.append(m.group(0).strip())
        except re.error:
            pass
    if not picked:
        non_empty = [l for l in lines if l.strip()]
        picked = non_empty[-max_lines:]
    return "\n".join(picked[:max_lines])

def judge(lines, gate, check_exit, exit_code):
    joined = "\n".join(lines)
    fr, pr = gp(gate, "failRegex"), gp(gate, "passRegex")
    if fr and re.search(fr, joined): return True, "failRegex 매치: %s" % fr
    if pr and not re.search(pr, joined): return True, "passRegex 미매치: %s" % pr
    if check_exit:
        codes = gp(gate, "exitCodes", [0])
        if exit_code not in codes: return True, "exit code %s (허용: %s)" % (exit_code, ",".join(str(c) for c in codes))
    return False, ""

def kill_tree(proc):
    if os.name == "nt":  # Git Bash + Windows python 폴백: 프로세스 트리 종료
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        time.sleep(1)
        os.killpg(proc.pid, signal.SIGKILL)
    except Exception:
        try: proc.kill()
        except Exception: pass

def resolve(path):
    return path if os.path.isabs(path) else os.path.join(PROJECT_DIR, path)

def run_command_gate(gate):
    max_lines = int(gp(cfg, "maxDetailLines", 25))
    cmd = gp(gate, "command")
    if cmd is None or (isinstance(cmd, str) and not cmd.strip()):
        return {"status": "⚠️ 명령 없음", "detail": "command 필드가 비어 있습니다.", "failed": False}
    shell = gp(gate, "shell", gp(cfg, "shell", "auto"))
    cwd = resolve(gp(gate, "cwd", gp(cfg, "cwd", ".")))
    timeout_sec = float(gp(gate, "timeoutSec", gp(cfg, "timeoutSec", 300)))
    run_for = gp(gate, "runForSec")
    fail_on_early_exit = bool(gp(gate, "failOnEarlyExit", True))
    env = dict(os.environ)
    for k, v in (gp(gate, "env", {}) or {}).items(): env[k] = str(v)

    if isinstance(cmd, list):
        argv, use_shell, display = [str(c) for c in cmd], False, " ".join(str(c) for c in cmd)
    else:
        display = cmd
        if shell == "bash": argv, use_shell = ["bash", "-c", cmd], False
        elif shell == "powershell": argv, use_shell = ["pwsh", "-NoProfile", "-NonInteractive", "-Command", cmd], False
        else: argv, use_shell = ["sh", "-c", cmd], False
    log("Gate %s command: %s (cwd=%s)" % (gate.get("id"), display, cwd))
    try:
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                start_new_session=(os.name != "nt"))
    except FileNotFoundError as e:
        return {"status": ST_MANUAL, "detail": "명령을 찾을 수 없음: %s (%s)" % (display, e), "failed": False}
    except Exception as e:
        return {"status": ST_FAIL, "detail": "실행 실패: %s (%s)" % (display, e), "failed": True}

    timed_out = sampled = exited_early = False
    text = ""
    if run_for is not None:
        try:
            text = proc.communicate(timeout=float(run_for))[0].decode("utf-8", "replace")
            exited_early = True
        except subprocess.TimeoutExpired:
            sampled = True
            kill_tree(proc)
            try: text = proc.communicate(timeout=10)[0].decode("utf-8", "replace")
            except Exception: text = ""
    else:
        try:
            text = proc.communicate(timeout=timeout_sec)[0].decode("utf-8", "replace")
        except subprocess.TimeoutExpired:
            timed_out = True
            kill_tree(proc)
            try: text = proc.communicate(timeout=10)[0].decode("utf-8", "replace")
            except Exception: text = ""
    exit_code = proc.returncode if proc.returncode is not None else -1
    log_file = gp(gate, "logFile")
    if log_file:
        try:
            with open(resolve(log_file), encoding="utf-8", errors="replace") as f: text = f.read()
        except Exception: pass
    lines = filter_lines(text, gp(gate, "ignoreRegex"))
    detail = pick_detail(lines, gp(gate, "detailRegex"), max_lines)

    if not sampled and not timed_out and (exit_code in (126, 127) or re.search(r"command not found|No such file or directory", text or "")):
        return {"status": ST_MANUAL, "detail": "명령을 찾을 수 없음: %s\n%s" % (display, detail), "failed": False}
    if timed_out:
        return {"status": "%s (timeout %ds)" % (ST_FAIL, timeout_sec), "detail": "제한 시간 %ds 초과: %s\n%s" % (timeout_sec, display, detail), "failed": True}
    if sampled:
        failed, reason = judge(lines, gate, False, 0)
        if failed: return {"status": ST_FAIL, "detail": "%s\n%s" % (reason, detail), "failed": True}
        return {"status": ST_PASS, "detail": "%ss 실행 샘플링 통과: %s" % (run_for, display), "failed": False}
    if exited_early and fail_on_early_exit and exit_code != 0:
        return {"status": ST_FAIL, "detail": "runForSec 이전에 비정상 종료 (exit %s): %s\n%s" % (exit_code, display, detail), "failed": True}
    failed, reason = judge(lines, gate, not exited_early, exit_code)
    if failed: return {"status": ST_FAIL, "detail": "%s: %s\n%s" % (reason, display, detail), "failed": True}
    return {"status": ST_PASS, "detail": "exit %s : %s" % (exit_code, display), "failed": False}

# ---- MCP ----
sessions = {}
request_id = [0]

def mcp_send(url, payload, timeout):
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if sessions.get(url): headers["Mcp-Session-Id"] = sessions[url]
    req = urllib.request.Request(url, data=json.dumps(payload).encode("utf-8"), headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        sid = resp.headers.get("Mcp-Session-Id")
        if sid: sessions[url] = sid
        body = resp.read().decode("utf-8", "replace").strip()
    if not body: return None
    for line in body.splitlines():
        if line.startswith("data:"):
            body = line[5:].strip(); break
    return json.loads(body) if body else None

def mcp_init(url, protocol, client, timeout):
    request_id[0] += 1
    mcp_send(url, {"jsonrpc": "2.0", "id": request_id[0], "method": "initialize",
                   "params": {"protocolVersion": protocol, "capabilities": {}, "clientInfo": {"name": client, "version": "2.0"}}}, timeout)
    mcp_send(url, {"jsonrpc": "2.0", "method": "notifications/initialized", "params": {}}, timeout)
    sessions.setdefault(url, "")

def mcp_tool(url, name, args, timeout):
    request_id[0] += 1
    return mcp_send(url, {"jsonrpc": "2.0", "id": request_id[0], "method": "tools/call", "params": {"name": name, "arguments": args or {}}}, timeout)

def mcp_resource(url, uri, timeout):
    request_id[0] += 1
    return mcp_send(url, {"jsonrpc": "2.0", "id": request_id[0], "method": "resources/read", "params": {"uri": uri}}, timeout)

def mcp_text(res):
    if not res: return ""
    r = res.get("result") or {}
    payload = None
    if r.get("structuredContent"): payload = r["structuredContent"]
    elif "content" in r:
        text = ""
        for item in r.get("content") or []:
            if item.get("type") == "text": text = item.get("text") or ""; break
        if not text.strip(): return ""
        try: payload = json.loads(text)
        except Exception: return text
    elif "contents" in r:
        c = r.get("contents") or []
        return (c[0].get("text") or "") if c else ""
    if payload is None: return ""
    if isinstance(payload, str): return payload
    if isinstance(payload, dict):
        data = payload.get("data")
        if data is not None:
            if isinstance(data, list): return "\n".join(str(x) for x in data)
            return data if isinstance(data, str) else json.dumps(data, ensure_ascii=False)
        if payload.get("message"): return str(payload["message"])
    return json.dumps(payload, ensure_ascii=False)

def poll_texts(res):
    # untilRegex 대상. 응답 안의 텍스트(JSON 이면 원문 그대로)를 먼저 보고,
    # 이전 동작과의 호환을 위해 result 전체를 직렬화한 문자열도 함께 본다.
    # result 전체 직렬화만 쓰면 text 안 JSON 의 따옴표가 \" 로 이스케이프돼
    # '"key":\s*false' 같은 패턴이 절대 맞지 않는다.
    r = (res or {}).get("result") or {}
    texts = []
    if r.get("structuredContent") is not None:
        texts.append(json.dumps(r["structuredContent"], ensure_ascii=False))
    for item in r.get("content") or []:
        if isinstance(item, dict) and item.get("type") == "text" and item.get("text"): texts.append(item["text"])
    for item in r.get("contents") or []:
        if isinstance(item, dict) and item.get("text"): texts.append(item["text"])
    texts.append(json.dumps(r, ensure_ascii=False))
    return texts

def mcp_error(res):
    if not res: return None
    if res.get("error"): return str(res["error"].get("message", res["error"]))
    r = res.get("result") or {}
    if r.get("isError") is True: return mcp_text(res)
    sc = r.get("structuredContent")
    if isinstance(sc, dict) and sc.get("success") is False: return mcp_text(res)
    for item in r.get("content") or []:
        if item.get("type") == "text" and item.get("text"):
            try:
                p = json.loads(item["text"])
                if isinstance(p, dict) and p.get("success") is False: return mcp_text(res)
            except Exception: pass
            break
    return None

def run_mcp_gate(gate):
    max_lines = int(gp(cfg, "maxDetailLines", 25))
    mcp_cfg = gp(cfg, "mcp", {}) or {}
    url = ENV_MCP_URL or gp(gate, "url", gp(mcp_cfg, "url", "http://127.0.0.1:8000/mcp"))
    protocol = gp(gate, "protocolVersion", gp(mcp_cfg, "protocolVersion", "2024-11-05"))
    client = gp(gate, "clientName", gp(mcp_cfg, "clientName", "harness-validate-hook"))
    timeout = float(gp(gate, "timeoutSec", gp(mcp_cfg, "timeoutSec", 15)))
    if url not in sessions:
        try: mcp_init(url, protocol, client, timeout)
        except Exception as e:
            return {"status": ST_MANUAL, "detail": "MCP 연결 실패 %s: %s" % (url, e), "failed": False}
    steps = gp(gate, "steps")
    if steps is None:
        if gp(gate, "tool"): steps = [gate]
        else: return {"status": "⚠️ steps 없음", "detail": "mcp 게이트에 steps 또는 tool 이 없습니다.", "failed": False}
    failed, fail_reason, captured = False, "", []
    for step in steps:
        always = bool(gp(step, "always", False))
        if failed and not always: continue
        ignore_error = bool(gp(step, "ignoreError", False))
        try:
            if gp(step, "sleepSec") is not None:
                time.sleep(float(step["sleepSec"])); continue
            poll = gp(step, "poll")
            if poll is not None:
                deadline = time.time() + float(gp(poll, "timeoutSec", 60))
                interval = float(gp(poll, "intervalSec", 0.5))
                until = gp(poll, "untilRegex")
                ok = False
                while True:
                    res = mcp_tool(url, poll["tool"], gp(poll, "args", {}), timeout) if gp(poll, "tool") else mcp_resource(url, poll["resource"], timeout)
                    if not until or any(re.search(until, t) for t in poll_texts(res)): ok = True; break
                    if time.time() >= deadline: break
                    time.sleep(interval)
                if not ok: raise RuntimeError("poll timeout (untilRegex: %s)" % until)
                continue
            tool, resource = gp(step, "tool"), gp(step, "resource")
            if tool:
                res = mcp_tool(url, tool, gp(step, "args", {}), timeout)
                err = mcp_error(res)
                if err is not None and not ignore_error: raise RuntimeError("tool '%s' error: %s" % (tool, err))
                text = mcp_text(res)
            elif resource:
                res = mcp_resource(url, resource, timeout)
                err = mcp_error(res)
                if err is not None and not ignore_error: raise RuntimeError("resource '%s' error: %s" % (resource, err))
                text = mcp_text(res)
            else:
                continue
            lines = filter_lines(text, gp(step, "ignoreRegex"))
            if bool(gp(step, "capture", False)): captured.append(pick_detail(lines, gp(step, "detailRegex"), max_lines))
            f, reason = judge(lines, step, False, 0)
            if f and not always:
                failed, fail_reason = True, "step '%s': %s" % (tool or resource, reason)
                captured.append(pick_detail(lines, gp(step, "detailRegex"), max_lines))
        except Exception as e:
            if ignore_error: continue
            if always: log("always-step failed (ignored): %s" % e); continue
            failed, fail_reason = True, str(e)
    detail = "\n".join(c for c in captured if c)
    if failed: return {"status": ST_FAIL, "detail": "%s\n%s" % (fail_reason, detail), "failed": True}
    return {"status": ST_PASS, "detail": "MCP %s 통과\n%s" % (url, detail), "failed": False}

def run_manual_gate(gate):
    items = gp(gate, "checklist", []) or []
    md = "\n".join("%d. [ ] %s" % (i + 1, it) for i, it in enumerate(items))
    return {"status": ST_MANUAL, "detail": md, "failed": False}

stack = gp(cfg, "stack", "unknown")
out("STACK", b64(stack))
rows = [{"name": DEFAULT_NAMES[i], "status": ST_WAIT} for i in range(3)]
summary, manual_blocks = [], []
block = None
for gid in range(1, 4):
    i = gid - 1
    gate = next((g for g in (gp(cfg, "gates", []) or []) if gp(g, "id") == gid), None)
    if gate is None:
        rows[i]["status"] = ST_SKIP; summary.append("- %d단계 %s: gates.json 에 정의 없음" % (gid, rows[i]["name"])); continue
    name = gp(gate, "name", DEFAULT_NAMES[i]); rows[i]["name"] = name
    if gp(gate, "enabled", True) is False:
        rows[i]["status"] = ST_SKIP; summary.append("- %d단계 %s: enabled=false" % (gid, name)); continue
    missing = [r for r in (gp(gate, "requires", []) or []) if not os.path.exists(resolve(r))]
    if missing:
        rows[i]["status"] = "⚠️ 미실행 (누락: %s)" % ", ".join(missing)
        summary.append("- %d단계 %s: 전제 파일 누락 → %s" % (gid, name, ", ".join(missing))); continue
    gtype = str(gp(gate, "type", "manual")).lower()
    try:
        if gtype == "command": res = run_command_gate(gate)
        elif gtype == "mcp": res = run_mcp_gate(gate)
        elif gtype == "manual": res = run_manual_gate(gate)
        else: res = {"status": "⚠️ 알 수 없는 type (%s)" % gtype, "detail": "", "failed": False}
    except Exception as e:
        res = {"status": ST_FAIL, "detail": "게이트 실행 중 예외: %s" % e, "failed": True}
    rows[i]["status"] = res["status"]
    if gtype == "manual": manual_blocks.append("### %d단계 %s 수동 체크리스트\n%s" % (gid, name, res["detail"]))
    if res["failed"]:
        if str(gp(gate, "onFail", "block")).lower() == "warn":
            rows[i]["status"] = "⚠️ 경고"
            summary.append("- %d단계 %s: 실패했지만 onFail=warn → 계속\n  %s" % (gid, name, res["detail"].replace("\n", "\n  "))); continue
        extra = ("## 자동 검증 결과\n" + "\n".join(summary) + "\n\n") if summary else ""
        block = ("Gate %d %s 실패" % (gid, name), res["detail"], extra)
        break
    first = (res["detail"] or "").split("\n")[0]
    summary.append("- %d단계 %s: %s — %s" % (gid, name, rows[i]["status"], first))

for i, r in enumerate(rows): out("ROW", str(i + 1), b64(r["name"]), b64(r["status"]))
if block:
    prefix, reason, extra = block
    out("DETAIL", b64("%s### 실패 상세\n%s\n%s" % (extra, prefix, reason)))
    out("RESULT", "fail", b64(prefix), b64(reason))
else:
    detail_md = "## 자동 검증 결과\n" + "\n".join(summary)
    if manual_blocks:
        detail_md += "\n\n" + "\n\n".join(manual_blocks) + "\n\n> 🔧 표시된 단계는 자동화 수단이 없어 직접 확인해야 합니다. 확인 후 4단계에 입력하세요."
    out("DETAIL", b64(detail_md))
    out("RESULT", "pass")
PY

unb64() { printf '%s' "$1" | python3 -c 'import base64,sys; sys.stdout.buffer.write(base64.b64decode(sys.stdin.read()))'; }

STACK="unknown"; N1="$DEF1"; N2="$DEF2"; N3="$DEF3"; S1="⏳ 대기"; S2="⏳ 대기"; S3="⏳ 대기"
DETAIL=""; RESULT=""; PREFIX=""; REASON=""; CONFIG_ERROR=""
while IFS='|' read -r kind a b c d; do
    case "$kind" in
        STACK) STACK="$(unb64 "$a")" ;;
        ROW)
            case "$a" in
                1) N1="$(unb64 "$b")"; S1="$(unb64 "$c")" ;;
                2) N2="$(unb64 "$b")"; S2="$(unb64 "$c")" ;;
                3) N3="$(unb64 "$b")"; S3="$(unb64 "$c")" ;;
            esac ;;
        DETAIL) DETAIL="$(unb64 "$a")" ;;
        RESULT) RESULT="$a"; [ "$a" = "fail" ] && { PREFIX="$(unb64 "$b")"; REASON="$(unb64 "$c")"; } ;;
        CONFIG_ERROR) CONFIG_ERROR="$(unb64 "$a")" ;;
    esac
done < "$RESULT_FILE"

if [ -n "$CONFIG_ERROR" ]; then
    write_validation "harness-validate hook (gates.json 없음/오류 → 수동 검증 필요)" "$DEF1" "$MANUAL_ST" "$DEF2" "$MANUAL_ST" "$DEF3" "$MANUAL_ST" \
"> gates.json 을 읽지 못해 1~3단계 자동 검증을 건너뛰었습니다 ($CONFIG_ERROR). 직접 확인 후 4단계에 입력하세요."
    exit 0
fi

AUTHOR="harness-validate hook (gates.json: $STACK)"
write_validation "$AUTHOR" "$N1" "$S1" "$N2" "$S2" "$N3" "$S3" "$DETAIL"

if [ "$RESULT" = "fail" ]; then
    count="$(get_fail_count)"
    count=$((count + 1))
    set_fail_count "$count"
    if [ "$count" -le "$MAX_RETRIES" ]; then
        log "Validation failed ($count/$MAX_RETRIES): $PREFIX. Blocking Stop so Claude can retry."
        REASON_TEXT="검증 실패 ($count/$MAX_RETRIES 회): $PREFIX
$REASON" python3 -c 'import json, os; print(json.dumps({"decision": "block", "reason": os.environ.get("REASON_TEXT", "")}))'
        exit 0
    else
        log "Validation failed $count times in a row. Giving up retries, letting Stop proceed. Set VALIDATE_MAX_RETRIES to change the threshold."
        set_fail_count 0
        exit 0
    fi
fi

set_fail_count 0
exit 0
