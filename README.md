# dev-harness

어떤 기술 스택의 프로젝트든 Claude Code 개발 하네스(`.claude/agents`, `.claude/skills`, `.claude/hooks`, `CLAUDE.md`, `artifacts/`)를 만들어 주는 스킬입니다. 개발 목적과 기술 스택을 먼저 묻고, 청사진을 보여준 뒤, 승인하면 파일을 만듭니다.

## 요구사항

- Claude Code (스킬·hooks·Agent 지원 버전)
- Node.js (결과 뷰어)
- Windows: PowerShell 5.1+ / macOS·Linux: `python3` (검증·조사 범위 hook), `jq` (선택형 Agent 라우터만)
- 게이트가 실행할 도구(dotnet, npm, cargo, 엔진 CLI, MCP 서버 등)는 프로젝트 환경에 있어야 합니다. 없으면 해당 게이트는 수동으로 표시됩니다.

## 설치

모든 프로젝트에서 쓰려면:

```bash
git clone <repo-url> ~/.claude/skills/dev-harness
```

```powershell
git clone <repo-url> "$env:USERPROFILE\.claude\skills\dev-harness"
```

특정 프로젝트에서만 쓰려면 프로젝트 루트에서:

```bash
git clone <repo-url> .claude/skills/dev-harness
```

업데이트는 해당 폴더에서 `git pull`. 새 세션에서 `/dev-harness`로 호출하거나, 요청이 description 과 맞으면 자동으로 사용됩니다.

## 사용법

```
/dev-harness Next.js 프로젝트에 결제 모듈 추가하는 하네스를 짜줘.
/dev-harness Unreal 5 C++ 프로젝트용 개발 하네스 만들어줘. 에디터는 Unreal MCP 로 연결돼 있어.
/dev-harness Rust CLI 도구에 서브커맨드 추가 작업을 에이전트 팀으로 돌리고 싶어.
```

진행 순서:

1. 프로젝트 파일(매니페스트, CI, 기존 `.claude/`)을 읽고 감지한 내용을 확인받습니다.
2. 필수 질문 두 라운드: 프로젝트 유형·언어/프레임워크·작업 성격·도구 연동(MCP/CLI/없음), 그다음 테스트 프레임워크·3rd-party 라이브러리·참조 문서.
3. 스택 프로필을 정합니다. `references/stacks/<id>.md`가 있으면 쓰고, 없으면 초안을 만들어 필드마다 출처와 신뢰도를 표시합니다.
4. 청사진(역할표, 흐름, 검증 게이트, gates.json 초안)을 보여줍니다. 이 단계까지는 파일을 만들지 않습니다.
5. 승인하면 하네스 파일을 만듭니다.

```
좋아, 이 구조로 실제 사용할 수 있게 만들어줘.
```

이미 하네스가 있는 프로젝트에서 고칠 규칙을 구체적으로 말하면, 질문과 청사진 없이 해당 부분만 고칩니다.

```
/dev-harness code-reviewer 가 리뷰하면서 빌드를 돌리려고 해. 리뷰는 읽기만 하도록 고쳐줘.
```

## 생성되는 하네스

```
<project>/
  CLAUDE.md                          라우팅 + 조사 범위 + 프로젝트 규칙(스택)
  .claude/
    harness-stack.md                 스택 프로필(초안일 때)
    agents/{architect,implementer,debugger,code-reviewer,tool-operator,doc-writer}.md   필요한 것만, 프로필 이름 적용
    skills/{lang}-convention-guide/SKILL.md     컨벤션 + 허용 라이브러리 범위
    skills/scope-gate/SKILL.md                  작업 경계 판정 (읽기 전용)
    skills/doc-planning/SKILL.md                PRD·설계 문서 작성
    skills/dev-orchestrator/SKILL.md            설계→구현→검증→리뷰 Orchestrator
    hooks/                           검증·조사 범위 hook, 뷰어, 런처
    hooks/gates.json                 Gate 1~3 설정 (프로젝트에 맞게 작성)
    hooks/scope-guard.json           승인 전 읽지 않는 엔진·패키지 소스 경로
    harness.config.json              선택형 Agent 백엔드 라우팅
    settings.json                    Stop/PreToolUse hook 등록
  docs/plan/                         PRD
  artifacts/                         00-input, 01-design, 02-validation, 03-review, 04-user-feedback, improvement-log, chain-log, README
```

생성된 하네스의 동작:

- **라우팅**: 요청을 남은 설계 결정·독립 책임·수명·회귀 위험으로 분류합니다. 결정이 끝난 수정은 현재 대화에서 직접 처리하고, 리뷰·배치 판단·에디터 조작은 해당 Agent 하나만 호출하며, 새 시스템이나 여러 책임에 걸친 변경만 Orchestrator 로 보냅니다.
- **Scope Gate 와 PRD**: 큰 요청은 `scope-gate`가 한 번에 진행 / 압축 필요 / 분리 필요로 판정하고 분할안을 승인받습니다. 문서 산출물은 `doc-planning`이 직접 참조된 파일만으로 쓰고, 더 조사해야 하면 허락을 묻습니다. 승인된 하위 PRD 하나는 설계·Team 을 다시 만들지 않습니다.
- **조사 범위**: 요청·에러 → 대상 파일 → 공식 문서(Context7·웹) 순으로만 넓힙니다. 엔진·패키지 소스는 읽기 전에 묻고, `scope-guard` hook 이 승인 전 접근을 막습니다. 프로젝트 코드 읽기는 제한하지 않습니다.
- **검증**: ① 빌드/컴파일 ② 런타임 시작·로그 ③ 자동 테스트 ④ 사용자 확인. 1~3단계는 Stop hook 이 `gates.json`대로 실행하고, 실패하면 수정 루프로 돌아갑니다.
- **결과 뷰어**: 검증이 끝나면 로컬 뷰어가 열려 게이트 상태·산출물·개선 기록을 보여주고, 4단계 피드백을 `artifacts/04-user-feedback.md`로 저장합니다.

역할:

- **architect** — 설계/아키텍처, 배치 판단
- **implementer** — 구현
- **debugger** — 버그 수정/디버깅 (선택)
- **code-reviewer** — 코드 리뷰/리팩토링 (읽기 전용)
- **tool-operator** — 에디터/런타임/외부 도구에 MCP·CLI 로 명령, 검증 요청
- **doc-writer** — PRD·설계 문서 초안

## 검증 게이트 설정 (gates.json)

| 단계 | 내용 | type 예 |
| --- | --- | --- |
| 1 | 빌드/컴파일 | `command: "dotnet build"` / `mcp` 컴파일 툴 |
| 2 | 런타임 시작·로그 | `command: "npm run dev"` + `runForSec` / `mcp` Play 툴 + 로그 읽기 |
| 3 | 자동 테스트 | `command: "cargo test"` / `mcp` 테스트 툴 / `manual` |
| 4 | 사용자 확인 | 뷰어 제출 |

```json
{
  "version": 1, "stack": "node-ts",
  "gates": [
    { "id": 1, "name": "빌드", "type": "command", "command": "npm run build", "commandWindows": "npm.cmd run build" },
    { "id": 2, "name": "dev 서버", "type": "command", "command": "npm run dev", "runForSec": 12, "passRegex": "(?i)listening", "failRegex": "(?i)unhandled|EADDRINUSE" },
    { "id": 3, "name": "vitest", "type": "command", "command": "npm test -- --run" }
  ]
}
```

상태 표기: `✅ 통과` / `❌ 실패`(Stop 차단, 최대 2회 재시도) / `🔧 수동 검증 필요`(자동화 수단 없음·도구 미설치·MCP 미연결) / `⚠️ 경고` / `➖ 스킵`. 스키마와 예시는 [assets/HOOK-README.md](assets/HOOK-README.md), [assets/gates-examples/](assets/gates-examples/).

## 조사 범위 설정 (scope-guard.json)

```json
{ "version": 1, "sourcePaths": ["node_modules", ".venv"] }
```

`sourcePaths` 아래의 Read·Grep·Glob·검색형 셸 명령은 사용자가 승인해 `.claude/.source-allow.json`이 생길 때까지 막힙니다. 승인은 그 세션에서 6시간 동안 유효합니다. 동작 상세는 [assets/HOOK-README.md](assets/HOOK-README.md).

## 스택 프로필

- 형식은 [references/stacks/_template.md](references/stacks/_template.md), 선택·초안 도출 규칙은 [references/stacks/README.md](references/stacks/README.md).
- 현재 포함된 프로필: [unreal-sample](references/stacks/unreal-sample.md) — Unreal Engine 5 (C++) 가벼운 공통 프로필. 게이트는 모두 `manual`로 시작하고, 엔진 경로와 MCP 툴 이름은 하네스 생성 시 확인해 채웁니다.
- 프로필이 없는 스택은 매니페스트·CI 설정·사용자 답·웹 조사로 초안을 만들고 필드마다 `확인됨(파일) / 사용자 입력 / 조사 / 추정`을 표기합니다. 확인되지 않은 명령은 게이트에 넣지 않습니다.
- 프로젝트의 `.claude/harness-stack.md`가 안정되면 `references/stacks/<id>.md`로 승격할 수 있습니다.
- 이 저장소에서는 `stack-profile-builder` 스킬로 프로필 작성·승격·검증을 할 수 있습니다("unity 프로필 만들어줘", "이 harness-stack.md 승격해줘").

## 프로젝트 정본 문서

`stack-profile-builder` 스킬은 프로젝트의 `architecture.md`(구조), `convention.md`(컨벤션), `design.md`(디자인 시스템)와 UI 기술별 표현 판(`design-<기술>.md`)도 씁니다. 하네스의 architect·implementer·reviewer 가 판정 근거로 읽는 문서입니다.

```
우리 프로젝트 컨벤션 문서랑 아키텍처 문서 만들어줘.
이 노션 규칙(docs/rules-export.md)으로 convention.md 정리해줘.
```

1. 먼저 참조할 파일이 있는지 묻습니다(기존 규칙 문서, 위키·노션 내보내기, 스타일 가이드, 디자인 토큰 파일).
2. 참조가 있으면 그 파일만 근거로 템플릿 구조에 재배치합니다. 원문의 예외 조항을 살리고, 빈 곳과 충돌은 `❓ 확인 필요`로 남깁니다.
3. 없으면 설정 파일·대표 코드 몇 개·공식 가이드로 추천 초안을 쓰고, 항목마다 출처(기존 코드 / 설정 / 공식 가이드 / 추천)를 표시합니다.
4. 300줄이 넘는 문서는 `.claude/reference/<문서>-index.md` 색인을 만들고 `check_doc_index.py`로 절 경로를 검사합니다.

## 저장소 구성

```
dev-harness/
  SKILL.md
  references/
    harness-principles.md           설계 원칙·품질 기준·조사 범위
    harness-design-workflow.md      청사진 게이트, Phase 0-8, 유지보수 빠른 경로
    agent-team-design.md            Agent/Skill/Orchestrator 사양, 역할 매핑, 팀 계약
    tool-integration-guide.md       MCP/CLI/없음 연동 패턴, gates.json 가이드
    orchestrator-artifacts-template.md  청사진·Skill·Orchestrator·CLAUDE.md 템플릿
    scope-prd-templates.md          scope-gate·doc-planning Skill, doc-writer Agent, PRD 템플릿
    testing-qa-evolution.md         4단계 검증, drift 점검, 개선 기록
    stacks/README.md, _template.md  스택 프로필 선택·초안·형식
  assets/                           하네스 생성 시 프로젝트로 복사하는 자산
    hooks/
      harness-validate.ps1 / .sh    Gate 1~3 자동 검증 (Stop)
      scope-guard.ps1 / .sh / .json 조사 범위 경계 (PreToolUse)
      gates.json                    게이트 설정 템플릿 (모두 manual)
      open-viewer.*                 뷰어 런처
      agent-router.*                선택형 Agent 백엔드 라우터
      clear-artifacts.*             artifacts 수동 정리
      viewer/                       Express 서버 + 결과 확인 화면
    gates-examples/                 dotnet / cargo / node / MCP 에디터 예시
    settings.windows.json / settings.macos.json / settings.template.md
    harness.config.json
    HOOK-README.md                  hook 동작·스키마·환경변수·로그
    artifacts-example/              예제 산출물
    README.md                       자산 복사·연결 안내
  .claude/skills/stack-profile-builder/   스택 프로필, 프로젝트 정본 문서 작성·검증 스킬 (이 저장소용)
```

## 문제 해결

- **뷰어가 열리지 않음**: Node.js 설치 확인. `.claude/hooks/.viewer-state/*.log` 확인. `validate-requested` 마커 없는 일반 Stop 에서는 열리지 않는 것이 정상.
- **검증 hook 이 중간에 끊김**: settings 의 validate 항목 `timeout`(기본 900초)보다 게이트 `timeoutSec` 합이 큰지 확인.
- **PowerShell 파싱 에러**: `.ps1` 파일이 UTF-8 BOM 인지 확인 (`head -c3 file | xxd` → `efbbbf`).
- **게이트가 전부 🔧**: `gates.json`이 없거나 파싱 실패, 또는 명령 도구가 PATH 에 없음. `02-validation.md`의 사유 참조.
- **필요한 소스 읽기가 막힘**: 사용자에게 승인받은 뒤 `.claude/.source-allow.json`(`session_id`, `created`)을 만들거나, `scope-guard.json`의 `sourcePaths`를 조정.
- **포트 충돌**: `VIEWER_PORT` 로 선호 포트 지정. 런처가 8765~8769 를 순서대로 시도.
