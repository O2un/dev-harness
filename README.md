# dev-harness — 범용 개발 하네스 생성 스킬

어떤 기술 스택의 프로젝트든 "이 개발 작업을 AI 팀에게 맡기고 싶다"고 할 때, 먼저 **개발 목적과 기술 스택을 묻고**, **청사진**(역할표·흐름·검증)을 보여준 뒤, 승인하면 실제 `.claude/agents`, `.claude/skills`, `.claude/hooks`, `CLAUDE.md`, `artifacts/` 하네스를 만들어 주는 Claude Code 스킬입니다.

> 하네스는 AI 가 덜 추측하고, 더 안전하게(빌드·테스트로 검증되고), 더 반복 가능하게 개발 작업을 하도록 만드는 작업 환경이다.

대상: **자기 스택은 알지만 AI Agent 하네스는 처음인 개발자**. Unity 전용이었던 `unity-dev-harness`를 스택 독립 코어로 일반화한 것입니다.

## 특징

- **스택 무관**: Phase 0 에서 프로젝트 유형 → 언어·프레임워크·버전 → 작업 성격 → 도구 연동(MCP/CLI/없음) → 테스트 프레임워크 → 3rd-party 라이브러리 → 참조 문서를 묻고, 그 답으로 코드 위치·빌드/테스트 명령·Agent 이름·권장 라이브러리를 결정합니다.
- **스택 프로필 플러그인**: `references/stacks/<id>.md`에 프로필이 있으면 사용하고, 없으면 프로젝트 파일·사용자 답·웹 조사로 **초안**을 만들어 신뢰도와 함께 보여주고 프로젝트에 `.claude/harness-stack.md`로 저장합니다. 현재 버전은 코어만 포함하며 Unity·Unreal 프로필은 다음 단계입니다.
- **청사진 승인 게이트**: 파일을 만들기 전에 항상 설계안을 보여주고 명시적 승인을 받습니다.
- **덜 생각하는 라우팅**: 생성된 하네스는 모든 요청을 Agent Team 으로 보내지 않습니다. 기준은 파일 수가 아니라 남은 설계 결정·독립 책임·수명·회귀 위험입니다. 결정이 끝난 수정은 현재 대화에서 직접, 리뷰·배치 판단·에디터 조작은 해당 Agent 하나만 바로 호출, 새 시스템·여러 책임에 걸친 변경만 전체 Orchestrator.
- **Scope Gate 와 PRD**: 큰 요청은 `scope-gate`가 한 번에 진행 / 압축 / 분리로 판정하고, 문서 산출물은 `doc-planning`이 직접 참조된 파일만으로 PRD 를 씁니다. 승인된 하위 PRD 하나는 설계·Team 을 반복하지 않습니다.
- **조사 범위**: 요청·에러 → 대상 파일 → 공식 문서(Context7·웹) 순으로만 넓히고, 엔진·패키지 소스는 읽기 전에 묻습니다. `scope-guard` hook 이 승인 전 접근을 막습니다. 프로젝트 코드 읽기는 제한하지 않습니다.
- **4단계 검증 + 설정형 게이트**: ① 빌드/컴파일 ② 런타임 시작·로그 ③ 자동 테스트 ④ 사용자 확인. 1~3단계는 `.claude/hooks/gates.json`에 `command`(CLI) / `mcp`(MCP 서버) / `manual` 로 정의하고 Stop hook 이 실행합니다. 자동화 수단이 없는 단계는 거짓 통과 대신 "🔧 수동 검증 필요"로 남깁니다.
- **결과 뷰어**: 검증이 끝나면 로컬 Express 뷰어가 열려 게이트 상태·산출물·개선 기록을 보여주고, 4단계 사용자 피드백을 `artifacts/04-user-feedback.md`로 저장합니다.

표준 5개 역할(프로필이 이름을 바꿀 수 있음):
- **architect** — 설계/아키텍처
- **implementer** — 구현
- **debugger** — 버그 수정/디버깅
- **code-reviewer** — 코드 리뷰/리팩토링
- **tool-operator** — 에디터/런타임/외부 도구에 MCP·CLI 로 명령, 검증 요청

## 요구사항

- Claude Code (스킬·hooks·Agent 지원 버전)
- Node.js (결과 뷰어)
- Windows: PowerShell 5.1+ / macOS·Linux: `python3` (검증 hook), `jq` (선택형 Agent 라우터만)
- 게이트가 실행할 도구(dotnet, npm, cargo, 엔진 CLI, MCP 서버 등)는 프로젝트 환경에 있어야 합니다. 없으면 해당 게이트는 수동으로 표시됩니다.

## 설치

개인용 스킬로 설치하면 모든 Claude Code 프로젝트에서 쓸 수 있습니다.

```bash
git clone <repo-url> ~/.claude/skills/dev-harness
```

Windows PowerShell:

```powershell
git clone <repo-url> "$env:USERPROFILE\.claude\skills\dev-harness"
```

특정 프로젝트에서만 쓰려면 프로젝트 루트에서:

```bash
git clone <repo-url> .claude/skills/dev-harness
```

업데이트는 해당 폴더에서 `git pull`. Claude Code 를 새 세션으로 열면 `/dev-harness`로 호출하거나, 요청이 description 과 맞으면 자동으로 사용됩니다.

## 첫 사용 예시

```
/dev-harness Next.js 프로젝트에 결제 모듈 추가하는 하네스를 짜줘.
/dev-harness Unreal 5 C++ 프로젝트용 개발 하네스 만들어줘. 에디터는 Unreal MCP 로 연결돼 있어.
/dev-harness Rust CLI 도구에 서브커맨드 추가 작업을 에이전트 팀으로 돌리고 싶어.
```

흐름: 프로젝트 자동 읽기 → 감지 내용 확인 → 필수 질문 두 라운드(유형·스택·작업 성격·도구 연동 / 테스트·라이브러리·참조 문서) → 스택 프로필 확정(또는 초안) → 청사진. 청사진을 확인한 뒤 마음에 들면:

```
좋아, 이 구조로 실제 사용할 수 있게 만들어줘.
```

## 생성되는 것

```
<project>/
  CLAUDE.md                          하네스 안내 + 라우팅(Scope Gate·문서/코드·3단계) + 조사 범위 + 프로젝트 규칙(스택)
  .claude/
    harness-stack.md                 스택 프로필(초안일 때). 다음 실행이 읽음
    agents/{architect,implementer,debugger,code-reviewer,tool-operator,doc-writer}.md   (필요한 것만, 프로필 이름 적용)
    skills/{lang}-convention-guide/SKILL.md     컨벤션 + 허용 라이브러리 범위
    skills/scope-gate/SKILL.md                  작업 경계 판정 (읽기 전용)
    skills/doc-planning/SKILL.md                PRD·설계 문서 (직접 참조만, 조사는 허락 후)
    skills/dev-orchestrator/SKILL.md            설계→구현→검증→리뷰 Orchestrator
    hooks/                           assets 에서 복사된 검증 hook·뷰어·런처
    hooks/gates.json                 ★ 프로젝트에 맞게 작성된 Gate 1~3 설정
    hooks/scope-guard.json           ★ 승인 전 읽지 않는 엔진·패키지 소스 경로
    harness.config.json              선택형 Agent 백엔드 라우팅
    settings.json                    Stop/PreToolUse hook 등록
  artifacts/                         00-input, 01-design, 02-validation, 03-review, 04-user-feedback, improvement-log, chain-log, README
```

## 검증 게이트와 gates.json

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

## 스택 프로필

- 현재 포함: 코어 + 프로필 형식(`references/stacks/_template.md`)과 선택·초안 도출 규칙(`references/stacks/README.md`). 정식 프로필은 아직 없음.
- 프로필이 없는 스택은 매니페스트·CI 설정·사용자 답·웹 조사로 초안을 만들고 필드마다 `확인됨(파일) / 사용자 입력 / 조사 / 추정`을 표기합니다. 확인되지 않은 명령은 게이트에 넣지 않습니다.
- 프로젝트의 `.claude/harness-stack.md`가 안정되면 `references/stacks/<id>.md`로 복사해 정식 프로필로 승격할 수 있습니다. 자세한 방법은 [references/stacks/README.md](references/stacks/README.md).
- 로드맵: Unity(C#, MCP for Unity), Unreal 5.8+(C++, Epic Unreal MCP) 프로필.

## 구성

```
dev-harness/
  SKILL.md
  references/
    harness-principles.md           설계 원칙·품질 기준·7요소
    harness-design-workflow.md      청사진 게이트, Phase 0-8 (0-A~0-E), 유형별 분기
    agent-team-design.md            Agent/Skill/Orchestrator 사양, 역할 매핑, 팀 계약
    tool-integration-guide.md       MCP/CLI/없음 연동 패턴, tool-operator, gates.json 가이드
    orchestrator-artifacts-template.md  청사진·Skill·Orchestrator·CLAUDE.md 템플릿
    scope-prd-templates.md          scope-gate·doc-planning Skill, doc-writer Agent, PRD 템플릿
    testing-qa-evolution.md         4단계 검증, type 분기, drift, 개선 기록
    stacks/README.md, _template.md  스택 프로필 선택·초안·형식
  assets/                           Phase 8 에서 복사해 쓰는 자산 (직접 만들지 않음)
    hooks/
      harness-validate.ps1 / .sh    Gate 1~3 자동 검증 Stop hook (gates.json 기반)
      gates.json                    게이트 설정 템플릿 (모두 manual)
      open-viewer.*                 뷰어 런처 (Windows / macOS·Linux)
      agent-router.*                선택형 Agent 백엔드 라우터
      scope-guard.* / .json         조사 범위 경계 PreToolUse hook (문서 모드 채널, 엔진·패키지 소스)
      clear-artifacts.*             artifacts 수동 정리
      viewer/                       Express 서버 + 결과 확인 화면
    gates-examples/                 dotnet / cargo / node / MCP 에디터 예시
    settings.windows.json / settings.macos.json / settings.template.md
    harness.config.json
    HOOK-README.md                  hook 동작·gates.json 스키마·환경변수·로그
    artifacts-example/              예제 산출물 (Node.js API 엔드포인트 추가 시나리오)
    README.md                       자산 복사·연결 안내
```

## 문제 해결

- **뷰어가 열리지 않음**: Node.js 설치 확인. `.claude/hooks/.viewer-state/*.log` 확인. `validate-requested` 마커 없는 일반 Stop 에서는 열리지 않는 것이 정상.
- **검증 hook 이 중간에 끊김**: settings 의 validate 항목 `timeout`(기본 900초)보다 게이트 `timeoutSec` 합이 큰지 확인.
- **PowerShell 파싱 에러**: `.ps1` 파일이 UTF-8 BOM 인지 확인 (`head -c3 file | xxd` → `efbbbf`). 도구로 재작성하면 BOM 이 빠질 수 있음.
- **게이트가 전부 🔧**: `gates.json`이 없거나 파싱 실패, 또는 명령 도구가 PATH 에 없음. `02-validation.md`의 사유 참조.
- **포트 충돌**: `VIEWER_PORT` 로 선호 포트 지정. 런처가 8765~8769 를 순서대로 시도.

## 기여

- 스택 프로필 추가: `references/stacks/_template.md`를 복사해 `<id>.md` 작성, 필요하면 `assets/stacks/<id>/`에 전용 gates.json·hook.
- 코어 변경은 스택 중립을 유지합니다. 특정 스택의 사실은 프로필로.
