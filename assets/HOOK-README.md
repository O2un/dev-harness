# Dev Harness hooks — 동작·설정·로그 상세

## Layout

```txt
<project>/
├─ artifacts/
│  └─ .viewer-state/validate-requested      ← 검증 요청 마커 (tool-operator/Orchestrator/사람이 생성)
└─ .claude/
   ├─ harness.config.json                   ← 선택형 Agent 백엔드 설정
   └─ hooks/
      ├─ harness-validate.ps1 / .sh         ← Gate 1~3 자동 검증 (Stop, 1번째)
      ├─ gates.json                         ← 게이트 설정 (스킬이 프로젝트에 맞게 작성)
      ├─ open-viewer.ps1 / .cmd / .sh / .command   ← 뷰어 런처 (Stop, 2번째)
      ├─ agent-router.ps1 / .sh             ← 선택형 (PreToolUse Task|Agent)
      ├─ scope-guard.ps1 / .sh              ← 조사 범위 경계 (PreToolUse)
      ├─ scope-guard.json                   ← 엔진·패키지 소스 경로 (스킬이 프로젝트에 맞게 작성)
      ├─ clear-artifacts.ps1 / .sh          ← 수동 정리 (hook 등록 안 함)
      ├─ .viewer-state/                     ← 상태 파일 (validation-done, 카운터, 포트, 로그)
      └─ viewer/ (package.json, server.js, viewer.html)
```

마커 디렉터리가 두 곳인 점에 주의한다. **요청** 마커는 `artifacts/.viewer-state/`(Agent 가 쓰기 쉬운 위치), **완료** 마커와 hook 내부 상태는 `.claude/hooks/.viewer-state/`에 있다. 두 런처(`open-viewer.*`)가 이 경로에 의존하므로 바꾸지 않는다.

## 자동 검증 hook (harness-validate)

`harness-validate.ps1`(Windows) / `harness-validate.sh`(macOS/Linux, `python3` 필요)은 4단계 검증 게이트의 1~3단계를 `gates.json`에 따라 자동 수행하는 Stop hook 이다.

흐름:

1. stdin 의 `stop_hook_active`를 읽는다. `true`(직전 차단으로 인한 재시도)면 마커 없이 재검증, 아니면 `artifacts/.viewer-state/validate-requested`가 있을 때만 진행하고 마커를 소비한다.
2. `gates.json`(기본 `.claude/hooks/gates.json`, `GATES_FILE`로 변경)을 읽는다. 없거나 파싱 실패면 1~3단계를 `🔧 수동 검증 필요`로 기록하고 종료(차단 없음).
3. id 1→2→3 순서로 게이트를 실행한다. 실패(`❌`)하고 `onFail`이 `block`이면 남은 단계는 `⏳ 대기`로 두고 즉시 기록·차단한다.
4. `artifacts/02-validation.md`를 쓰고 `.claude/hooks/.viewer-state/validation-done`을 만든다.
5. 실패 시 `{"decision":"block","reason":...}`을 stdout 에 출력한다. `VALIDATE_MAX_RETRIES`(기본 2)를 넘기면 더 이상 차단하지 않고 카운터를 리셋한다.

stdout 에는 차단 JSON 외에 아무것도 쓰지 않는다(Claude Code 가 stdout 을 결정 JSON 으로 해석). 로그는 stderr.

### 02-validation.md 계약 (뷰어가 파싱)

```md
## 게이트 진행 요약
| 단계 | 결과 | 시간 |
| --- | --- | --- |
| 1. {name} | ✅ 통과 | 13:32 |
| 2. {name} | 🔧 수동 검증 필요 | 13:32 |
| 3. {name} | ❌ 실패 | 13:32 |
| 4. 사용자 확인 | ⏳ 대기 (hooks 뷰어에서 제출 예정) | - |
```

- 헤딩 `게이트 진행 요약`과 **정확히 4행**은 고정이다. 뷰어는 결과 셀의 이모지로 상태를 판정하고, 첫 셀에서 게이트 이름을 읽어 카드 제목을 바꾼다.
- 상태 어휘: `✅ 통과` / `❌ 실패` / `⏳ 대기` / `🔧 수동 검증 필요` / `⚠️ …`(경고·미실행) / `➖ 스킵`. 뷰어는 ✅·🔧·⚠️·➖ 를 "입력 가능" 으로, ❌·⏳ 를 "잠김" 으로 본다.

### gates.json 스키마

```json
{
  "version": 1,
  "stack": "node-ts",
  "cwd": ".",
  "shell": "auto",
  "timeoutSec": 300,
  "maxDetailLines": 25,
  "mcp": { "url": "http://127.0.0.1:8000/mcp", "protocolVersion": "2024-11-05", "clientName": "harness-validate-hook", "timeoutSec": 15 },
  "gates": [
    { "id": 1, "name": "빌드/컴파일", "type": "command", "command": "npm run build", "commandWindows": "npm.cmd run build",
      "exitCodes": [0], "failRegex": "(?im)^.*error TS\\d+:", "detailRegex": "(?im)^.*(error|warning).*$" },
    { "id": 2, "name": "런타임 시작·로그", "type": "command", "command": "npm run dev", "runForSec": 12,
      "passRegex": "(?i)listening|ready", "failRegex": "(?i)unhandled|exception", "ignoreRegex": "(?i)deprecationwarning" },
    { "id": 3, "name": "자동 테스트", "type": "manual", "checklist": ["테스트 러너 실행 후 전체 통과 확인"] }
  ]
}
```

| 필드 | 적용 | 의미 |
| --- | --- | --- |
| `id`(1~3), `name` | 공통 | 표의 행 라벨 `{id}. {name}`. 1~3 외 id 는 무시. 정의가 없는 id 는 `➖ 스킵` |
| `type` | 공통 | `command` / `mcp` / `manual` |
| `enabled: false` | 공통 | `➖ 스킵` |
| `requires: [경로]` | 공통 | 하나라도 없으면 `⚠️ 미실행 (누락: …)`, 차단 없음 |
| `onFail` | 공통 | `block`(기본): `❌` + Stop 차단. `warn`: `⚠️ 경고`로 기록하고 계속 |
| `command` | command | 문자열(셸 경유) 또는 배열(셸 없이 직접 실행, 크로스플랫폼 권장). Windows 에선 `commandWindows`가 있으면 우선 |
| `shell` | command | `auto`(Windows `cmd.exe /d /s /c`, POSIX `sh -c`) / `powershell`(Windows `powershell`, POSIX `pwsh`) / `sh` / `bash` |
| `cwd`, `env`, `timeoutSec` | command | 프로젝트 루트 기준 상대 경로. 게이트 값이 최상위 값을 덮음. 제한 시간 초과 = `❌` + 프로세스 트리 종료 |
| `exitCodes` (기본 `[0]`) | command | `runForSec`가 없을 때만 평가 |
| `runForSec`, `failOnEarlyExit`(기본 true) | command | N초 실행 후 프로세스 트리를 종료하고 캡처 출력에 regex 만 적용(dev 서버·에디터 샘플링). 그 전에 비정상 종료하면 `❌` |
| `logFile` | command | 지정 시 stdout/stderr 대신 그 파일 내용에 regex 적용 |
| `ignoreRegex` → `failRegex` → `passRegex` → `exitCodes` | command / mcp step | 판정 순서. ignore 에 맞는 줄은 제거, fail 매치 = `❌`, pass 가 지정됐는데 미매치 = `❌` |
| `detailRegex` | command / mcp step | 차단 reason 과 02-validation 에 실을 줄 선택(.NET/Python 정규식 모두 통하는 문법 사용). 없으면 마지막 `maxDetailLines`줄 |
| `url`, `protocolVersion`, `clientName`, `timeoutSec` | mcp | 최상위 `mcp` 기본값을 덮음. 환경변수 `MCP_URL`이 최우선 |
| `steps[]` | mcp | 순서대로 실행. `{tool, args}`(tools/call), `{resource}`(resources/read), `{sleepSec}`, `{poll: {tool\|resource, args, untilRegex, intervalSec, timeoutSec}}`. 플래그: `ignoreError`, `capture`(결과 텍스트를 상세에 포함), `always`(실패 뒤에도 실행 — Play 종료 같은 정리용). 게이트 레벨 `tool/args/passRegex/failRegex`는 단일 step 축약. `untilRegex`는 응답의 텍스트 항목(`content[].text`, `contents[].text`, `structuredContent`)을 원문 그대로 하나씩 대조하고, 호환을 위해 `result` 전체를 직렬화한 문자열도 대조한다. 하나라도 맞으면 통과. 그래서 상태 JSON 은 `"is_compiling":\s*false`처럼 평범하게 쓰면 된다 |
| `checklist[]` | manual | `## 수동 검증 체크리스트`로 기록 |

비차단 폴백: gates.json 부재/파싱 실패 → 3개 모두 `🔧`; MCP `initialize` 실패 → 해당 게이트 `🔧 MCP 연결 실패`; 명령을 찾을 수 없음(PATH 에 없음, exit 126/127) → `🔧 명령을 찾을 수 없음`. 엄격 JSON 이어야 한다(주석 대신 `"_comment"` 필드).

예시: `assets/gates-examples/` (dotnet·cargo·node·MCP 에디터).

### 알려진 한계

- Windows `cmd.exe` 셸 명령은 `chcp 65001`로 UTF-8 출력을 강제하지만, 명령 안에서 다시 `cmd /c`를 중첩하면 OEM 코드페이지 출력이 깨질 수 있다. 그런 경우 `shell: "powershell"` 또는 배열 명령을 쓴다.
- MCP 응답은 SSE 첫 `data:` 줄만 사용한다. 긴 작업은 `poll` step 으로 완료를 기다린다.
- 뷰어는 표 2~5행만 읽으므로 자동 게이트는 항상 3개다. 더 세분하고 싶으면 하나의 `mcp` 게이트 안에서 여러 step 으로 나눈다.

## 조사 범위 hook (scope-guard)

`scope-guard.ps1`(Windows) / `scope-guard.sh`(macOS/Linux, `python3` 필요)은 PreToolUse hook 이다. 산문 규칙만으로는 지켜지지 않던 두 경계를 막는다. 입력·설정을 못 읽거나 `python3`이 없으면 통과한다(이 hook 때문에 작업이 멈추지 않게).

| 경계 | 켜지는 조건 | 막는 것 | 해제 |
| --- | --- | --- | --- |
| 문서 모드 | `.claude/.doc-scope.json` 존재 (doc-planning Skill 이 만듦) | `allow`에 없는 채널. `structure`=Grep·Glob·탐색 Agent·검색형 셸, `web`=WebSearch·WebFetch, `context7`=Context7 툴. `doc-writer` Agent 와 Read 는 허용 | 사용자 승인 후 `allow`에 값 추가, 작업 끝나면 마커 삭제 |
| 엔진·패키지 소스 | `.claude/hooks/scope-guard.json`의 `sourcePaths`가 비어 있지 않음 | 그 경로 아래의 Read·Grep·Glob, 그 경로를 읽거나 검색하는 셸 명령(cat·head·rg·find 등). 프로젝트 코드는 대상 아님 | 사용자 승인 후 `.claude/.source-allow.json` 생성 |

두 마커 모두 `{"session_id": "...", "created": "<UTC ISO8601>"}`를 가진다. 다른 세션의 마커는 무시하고, 6시간 지난 마커는 지운다. 세션 id 를 모르면 빈 문자열로 두며 그때는 만료 시간으로만 꺼진다.

`scope-guard.json`:

```json
{ "version": 1, "sourcePaths": ["node_modules", ".venv", "~/engines/UE_5.5/Engine/Source"] }
```

경로는 프로젝트 루트 기준 상대 경로 또는 절대 경로이고 `~`를 쓸 수 있다. 접두어로 비교하며(`node_modules_extra`는 `node_modules`에 걸리지 않음), Glob 패턴의 `{a,b}`는 펼쳐서 각각 검사하고, Windows·macOS 에서는 대소문자를 구분하지 않는다. 셸 명령은 읽기·검색 명령일 때만 경로 문자열 포함 여부로 본다(`npm install`, `rm -rf node_modules`는 막지 않는다).

수동 테스트:

```bash
echo '{"session_id":"s","tool_name":"Read","tool_input":{"file_path":"node_modules/x/index.js"}}' | sh ./.claude/hooks/scope-guard.sh
```

```powershell
'{"session_id":"s","tool_name":"Read","tool_input":{"file_path":"node_modules/x/index.js"}}' | powershell -NoProfile -ExecutionPolicy Bypass -File .\.claude\hooks\scope-guard.ps1
```

막히면 `permissionDecision: deny` JSON 이 나오고, 통과하면 아무것도 출력하지 않는다.

## 환경변수

```txt
CLAUDE_PROJECT_DIR       프로젝트 루트. 미지정 시 hook 위치 기준 ../.. 추정
ARTIFACT_DIR             artifacts 디렉터리. 기본 <project>/artifacts
GATES_FILE               gates.json 경로. 기본 <project>/.claude/hooks/gates.json
MCP_URL                  mcp 게이트의 URL 을 강제로 덮어씀
VALIDATE_MAX_RETRIES=2   실패 시 block 으로 재시도를 유도하는 최대 횟수
VIEWER_PORT              선호 포트
VIEWER_KILL_NON_NODE=1   기록된 뷰어 포트의 non-node 프로세스도 종료 허용
VIEWER_NO_OPEN=1         브라우저를 열지 않고 서버만(스크립트 테스트용)
FORCE_REOPEN_VIEWER=1    세션당 1회 오픈 제한을 무시하고 다시 열기
```

## 로그

```txt
<project>/.claude/hooks/open-viewer.bootstrap.log
<project>/.claude/hooks/.viewer-state/open-viewer-cmd.log
<project>/.claude/hooks/.viewer-state/open-viewer.log
<project>/.claude/hooks/.viewer-state/server.stdout.log
<project>/.claude/hooks/.viewer-state/server.stderr.log
<project>/.claude/hooks/.viewer-state/npm-install.log
<project>/.claude/hooks/.viewer-state/validate-fail-count.txt
<project>/.claude/hooks/.viewer-state/last-validated-ts.txt
```

## 뷰어 런처 동작

- 같은 뷰어 서버(`app: dev-harness-viewer`)가 이미 떠 있으면 재사용하고 브라우저만 연다.
- 기록된 이전 포트가 점유됐지만 헬스체크가 실패하거나 다른 artifacts 디렉터리를 가리키면 그 포트의 node 프로세스를 정리하고 새로 띄운다. 기본은 `node`만 종료한다.
- `validation-done` 마커를 소비한 경우에만 열린다. 같은 `CLAUDE_SESSION_ID`에서는 1회만 열며 `FORCE_REOPEN_VIEWER=1`로 무시할 수 있다.
- 서버 기본 포트는 5179 지만 런처가 `PORT`를 넘기므로 실제 포트는 이전 포트 → `VIEWER_PORT` → 8765~8769 순으로 정해진다.

## 수동 테스트

```bash
mkdir -p artifacts/.viewer-state
touch artifacts/.viewer-state/validate-requested
echo '{"stop_hook_active":false}' | sh ./.claude/hooks/harness-validate.sh
cat artifacts/02-validation.md
```

```powershell
New-Item -ItemType Directory -Force artifacts\.viewer-state | Out-Null
New-Item -ItemType File -Force artifacts\.viewer-state\validate-requested | Out-Null
'{"stop_hook_active":false}' | powershell -NoProfile -ExecutionPolicy Bypass -File .\.claude\hooks\harness-validate.ps1
Get-Content artifacts\02-validation.md -Encoding UTF8
```

뷰어만: `powershell -NoProfile -ExecutionPolicy Bypass -File .\.claude\hooks\open-viewer.ps1` 또는 `./.claude/hooks/open-viewer.sh` (`FORCE_REOPEN_VIEWER=1` 로 마커 없이 열기).

## 선택형 Agent 백엔드 라우터

`agent-router.*`는 `hooks.PreToolUse`의 `Task|Agent` 호출을 검사한다. `.claude/harness.config.json`이 없거나 대상 Agent 의 `backend`가 `internal`이면 통과한다. `external`이면 내부 호출을 거부하고 `reason`을 반환한다. `command`는 외부 실행 안내용 메타데이터이며 hook 이 실행하지 않는다. 키는 실제 `.claude/agents/*.md` 파일명(=`subagent_type`)과 같아야 한다. macOS/Linux 는 `jq`가 필요하다.

## 중요(Windows): .ps1 는 UTF-8 BOM

`harness-validate.ps1`, `open-viewer.ps1`, `agent-router.ps1`, `clear-artifacts.ps1`, `scope-guard.ps1`은 한글과 이모지를 포함하므로 **UTF-8 BOM** 으로 저장돼야 한다. BOM 없이 저장하면 Windows PowerShell 5.1 이 멀티바이트 문자를 오해석해 파싱 에러가 난다. 도구로 파일을 전체 재작성했다면 BOM 유지 여부를 확인한다(`head -c3 file | xxd` → `efbbbf`).
