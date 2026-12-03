---
name: dev-harness
description: 범용 소프트웨어 개발 하네스 엔지니어링 설계·생성 스킬. 게임 엔진(Unity, Unreal, Godot 등)·웹 프론트엔드·백엔드·CLI·모바일 등 어떤 기술 스택의 프로젝트든, 개발 작업을 Agent, Skill, Orchestrator, 검증 게이트, 개선 기록 구조로 바꾸고 싶어 할 때 그 일을 Claude Code 하네스(.claude/agents, .claude/skills, .claude/hooks, .claude/harness-stack.md, CLAUDE.md, artifacts)로 만들어준다. 먼저 개발 목적과 기술 스택(언어·프레임워크·도구 연동·테스트 프레임워크·라이브러리)을 묻고 그에 맞게 구성한다. "개발 하네스 만들어줘", "내 프로젝트용 에이전트 팀 설계해줘", "Unity/Unreal/Next.js/Rust 프로젝트에 하네스 구성해줘", "설계/구현/리뷰 에이전트 만들어줘", "MCP로 에디터에 명령하는 하네스 구성해줘", "기존 하네스 점검/개선해줘", "하네스가 작은 일에도 오케스트레이터를 타고 너무 많이 조사한다" 같은 요청에서 반드시 사용한다. 단순한 문법 질문, 하네스와 무관한 단발성 코딩 질문에는 사용하지 않는다.
---

# 범용 개발 하네스 (dev-harness)

## 역할

이 스킬은 소프트웨어 개발 업무를 현재 프로젝트 안의 `.claude` 하네스 구조로 바꾸도록 돕는다. 목표는 파일을 많이 만드는 것이 아니라, AI 에게 개발을 맡길 때 필요한 목표, 컨텍스트(스택·프로젝트 구조·규칙), 중간 산출물, 검증(빌드·실행·테스트), 사람 승인, 기록을 바깥 구조로 꺼내 반복 가능하게 만드는 것이다.

스킬은 **스택에 독립적**이다. 어떤 언어·프레임워크·엔진인지는 Phase 0 에서 묻고, 그 답과 `references/stacks/` 의 프로필(없으면 조사해 만든 초안)로 코드 위치·빌드/테스트 명령·도구 연동·권장 라이브러리·Agent 이름을 결정한다.

"멋지게 만들어줘", "내 서비스 만들어줘"처럼 막연한 요청에는 바로 장황한 설명으로 답하지 않는다. 먼저 무엇을 만드는 프로젝트인지와 최종 산출물(예: 동작하는 모듈, 설계 문서, 리팩토링된 시스템)을 잡고, 부족한 정보는 확인 필요로 분리한 뒤, 작게 따라 할 수 있는 하네스로 바꾼다.

판단 기준 한 문장:

> 하네스는 AI 가 덜 추측하고, 더 안전하게(빌드·테스트로 검증되고), 더 반복 가능하게 개발 작업을 하도록 만드는 작업 환경이다.

상세한 설계 원칙, 품질 기준, 피해야 할 것, 하네스 7요소는 `references/harness-principles.md`에 있다. 하네스를 설계·생성하기 전에 이 문서를 읽는다.

## 핵심 규칙 (요약)

- Phase 는 0부터 8까지로 고정한다.
- 하네스 생성은 항상 청사진 승인 게이트를 지난다. 청사진을 먼저 보여주고, 명시적 승인 뒤에만 파일을 만든다.
- **Phase 0 의 필수 7개 질문(프로젝트 유형, 언어·프레임워크·버전, 작업 성격, 도구 연동 방식, 테스트 프레임워크, 3rd-party 라이브러리, 참조 문서 경로)은 생략하지 않는다.** 감지된 값은 첫 선택지로 제시하되 질문은 반드시 한다. 예외는 기존 하네스의 유지보수 빠른 경로뿐이다(아래 "실행 모드").
- **선택지가 있는 질문은 클라이언트가 지원하는 인터랙티브 입력 UI(클릭 가능한 선택지 버튼)를 우선 사용한다.** 두 라운드(1~4, 5~7)로 묻는다. 텍스트 선택지는 인터랙티브 UI 를 못 쓰는 환경의 폴백이다.
- **스택 프로필**: `references/stacks/<id>.md`가 있으면 그것을 쓴다. 없으면 프로젝트 파일 → 사용자 답 → 웹 조사 → 모델 지식 순으로 "스택 프로필 초안"을 만들어 신뢰도와 함께 청사진에 노출하고, 승인 후 프로젝트의 `.claude/harness-stack.md`로 저장한다. 추정을 사실처럼 쓰지 않는다.
- 코드는 **프로필(초안)이 정한 정규 위치**에, 설계·검토·기록 문서는 `artifacts/`에 둔다.
- 빌드/컴파일이 1차 검증이다. 새 의존성 추가, 자산·스키마 변경, 대규모 리팩토링은 사람 승인 지점이다(스택 고유 승인 지점은 프로필이 추가).
- 프로젝트 유형과 작업 성격에 따라 Agent 구성을 조정한다. 고정 구성을 무조건 넣지 않는다.
- 생성하는 `CLAUDE.md`의 라우팅 순서: **Scope Gate 사전 판정(조건부) → 산출물이 문서면 PRD 경로(`doc-planning`) → 코드면 3단계(직접 처리 / 단일 Agent 호출 / 전체 오케스트레이션)**. 문구는 `orchestrator-artifacts-template.md`의 CLAUDE.md 템플릿을 쓴다.
- 3단계의 기준은 파일 수가 아니라 **남은 설계 결정·독립 책임·소유자와 수명·회귀 위험**이다. 결정이 끝난 수정은 파일이 여러 개여도 현재 대화에서 직접 처리한다. 특정 Agent 의 Skill·도구가 필요한 한 가지 일(배치 판단, 리뷰, 에디터 조작)은 Orchestrator 없이 그 Agent 만 호출한다. "버그 수정", "리팩토링", "기능 추가"라는 문구만으로 Orchestrator 를 호출하지 않는다. 애매하면 가벼운 단계에서 시작한다.
- 생성 하네스에는 **조사 범위 사다리**를 `CLAUDE.md` 한 곳에 정본으로 둔다: 요청·에러 → 대상 파일 + 같은 폴더 1개 → 공식 문서(묻지 않음) → 엔진·패키지 소스(먼저 묻고, `scope-guard` hook 이 강제) → 전체 구조(오케스트레이션만). 프로젝트 코드 읽기는 제한하지 않는다. 원칙은 `references/harness-principles.md` "조사 범위".
- 큰 작업은 `scope-gate`로 경계를 판정해 PRD 단위로 나누고, 승인된 하위 PRD 하나는 Scope Gate·상위 설계·Team 을 반복하지 않는다. 템플릿은 `references/scope-prd-templates.md`.
- 같은 규칙을 생성 하네스의 여러 파일에 복사하지 않는다. 규칙은 집행하는 한 곳에 두고 나머지는 포인터만 둔다.
- **hooks 스크립트와 viewer 는 직접 만들지 않는다.** 이 스킬의 `assets/` 폴더에 있는 자산을 프로젝트 `.claude/`로 복사·연결만 한다. 스킬이 프로젝트별로 **작성**하는 hook 설정은 `.claude/hooks/gates.json`과 `.claude/hooks/scope-guard.json` 두 개다.
- `gates.json`의 명령은 프로젝트 파일이나 사용자 답으로 확인된 것만 `command`/`mcp`로 쓴다. 확인되지 않은 게이트는 `manual`로 둔다.
- 실행 하네스 생성 위치: `.claude/agents`, `.claude/skills`, `.claude/hooks`, `.claude/harness-stack.md`, `CLAUDE.md`, `artifacts/`, PRD 폴더(기본 `docs/plan/`).

## 실행 모드

요청을 아래 세 모드 중 하나로 분류한다. 불확실하면 함께 설계로 시작한다.

| 모드 | 사용 상황 | 처리 방식 |
| --- | --- | --- |
| 빠른 설계 | 가볍게 방향이나 예시를 본다 | 질문 최소화(단, 0-C 7개는 유지), 작은 청사진·산출물 예시·다음 행동 제시 |
| 함께 설계 | 목표는 있지만 스택·작업 성격·기존 구조가 불명확 | 0-C 외 추가 질문은 3개 이하로 빈칸을 채우고 청사진 작성 |
| 실행 하네스 구성 | 청사진 승인 후 실제 파일 구성 | 기존 파일 확인 후 `.claude/*`, `CLAUDE.md`, `artifacts/` 구성 |

**기존 하네스 유지보수 빠른 경로**: 기존 하네스가 있고, 사용자가 재발 원인이나 고칠 규칙을 구체적으로 지정했고, 변경이 기존 Agent·Skill·라우팅 규칙의 국소 개정이면 Phase 0~8 과 청사진을 반복하지 않는다. `정본 확인 → 원인과 수정 파일 요약 → 직접 패치 → 문서 간 모순 검색 → 개선 기록`만 한다. 상세는 `references/harness-design-workflow.md`.

## 청사진 승인 게이트

1. 청사진 단계: 파일을 만들지 않고 기술 스택과 프로필(초안), 하네스 7요소, 작업 절차, 산출물 계약, 실행 모드, Agent 역할표, Skill 목록, Orchestrator 흐름, gates.json 초안을 보여준다.
2. 구성 단계: 방금 제시한 청사진에 "이 구조로 만들어줘"처럼 명시적으로 승인받은 뒤에만 파일을 만든다.

제한:

- 첫 요청에서 "바로 만들어줘"라고 해도 청사진을 먼저 보여준다.
- "진행해", "좋아"는 직전 응답에서 청사진을 제시한 경우에만 승인으로 본다.
- 청사진을 보여주기 전에는 어떤 표현도 파일 생성 승인으로 해석하지 않는다.
- 예외는 특정 파일 경로와 구체적 수정 내용을 직접 지정한 일반 편집 요청과, 위의 유지보수 빠른 경로뿐이다.

## 진행 방식 (Phase 0-8)

| Phase | 할 일 |
| --- | --- |
| 0 | 현재 상황 확인: 자동 읽기(0-A) → 읽은 내용 확인(0-B) → 필수 7개 질문(0-C, 무조건, 두 라운드) → 보조 입력(0-D) → 스택 프로필 확정(0-E) |
| 1 | 작업 분해: 최종 산출물에 이르는 작업 단계와 의존 관계를 정리 |
| 2 | 산출물 정의: 무엇이 나오면 성공인지 정한다(동작하는 코드, 문서, 패치, 빌드 등) |
| 3 | 실행 모드·팀 패턴 선택: 단일 흐름 / Subagent / Agent Team. 라우팅과 조사 범위(단일 Agent 호출 대상, Scope Gate 기준값, PRD 위치, 소스 경로) |
| 4 | Agent 설계: 누가 어떤 역할을 맡을지 (이름은 프로필 매핑) |
| 5 | Skill 설계: 각 역할이 따를 작업법. 컨벤션 Skill 에 허용 라이브러리 범위. `scope-gate`·`doc-planning` Skill 과 `doc-writer` Agent |
| 6 | Orchestrator 설계: 작업 순서, 전달물, 검증, 승인 지점, 실패 시 대응 |
| 7 | 검증과 개선: `gates.json`·`scope-guard.json` 작성, `harness-stack.md` 저장(초안일 때), 4단계 게이트 운영 규칙, 개선 기록 |
| 8 | 결과 확인 뷰어: hooks 가 7단계 기록·후속조치를 HTML 뷰어로 띄워 확인 |

자세한 단계별 질문과 산출물은 `references/harness-design-workflow.md`를 읽는다.

### Phase 0 진행 순서 (반드시 이 순서대로)

Phase 0 은 다음 5단계를 **건너뛰지 않고** 차례로 수행한다. 사용자의 첫 메시지에 일부 정보가 있어도 아래 절차는 그대로 진행한다.

**0-A. 프로젝트 자동 읽기**
- 루트 매니페스트(`package.json`, `*.csproj`, `Cargo.toml`, `go.mod`, `pyproject.toml`, `CMakeLists.txt`, `*.uproject`, `Packages/manifest.json` 등)와 CI 설정으로 언어·프레임워크·버전·테스트 프레임워크·실제 빌드/테스트 명령을 **추정**한다.
- 기존 `.claude/*`, `CLAUDE.md`, `.mcp.json`, **`.claude/harness-stack.md`**(이전 실행이 저장한 프로필 초안)를 읽는다.
- 이전 실행 컨텍스트는 `artifacts/improvement-log.md`를 그대로 읽는다. `artifacts/chain-log.md`는 과거 흐름이 필요할 때만 추가 참조한다.
- 추정만 가능한 항목은 추정으로 기록한다.

**0-B. 읽은 내용 확인 (간단)**
- 파악한 내용(감지된 스택 포함)을 4~6줄로 요약해 사용자에게 보여주고 "이대로 맞나요? 빠진 게 있나요?"로 짧게 확인.
- 응답이 오기 전까지 다음 단계로 넘어가지 않는다.

**0-C. 필수 7개 질문 (무조건, 두 라운드)**
- 아래 7개는 **어떤 경우에도 생략하지 않는다.** 감지된 값은 첫 선택지 "감지됨: X (그대로 사용)"으로 제시한다. 이유: 프로젝트 유형·스택 조합·작업 성격·도구 연동·테스트/라이브러리 정책·참조 문서는 파일에서 추정할 수 없거나 추정이 틀리면 하네스 전체가 어긋난다.
- **질문 방식**: 인터랙티브 선택지 UI 우선. 1라운드(1~4) 답으로 2라운드(5~7) 선택지를 스택에 맞게 좁힌다. 지원하지 않는 환경에서만 텍스트 선택지.

| # | 입력 항목 | 선택지 | 하네스에 미치는 영향 |
| --- | --- | --- | --- |
| 1 | 프로젝트 유형(개발 목적) | 게임 엔진 / 웹 프론트엔드 / 백엔드·API / CLI·라이브러리 / 모바일 / 데스크톱 / 데이터·ML / 기타 | Gate 2 "런타임"의 정의, Agent 이름, 코드 위치, 승인 지점 종류 |
| 2 | 언어 + 프레임워크/엔진 + 버전 | 감지값 / 직접 입력 | 생성 코드 언어, 컨벤션 Skill, 빌드 명령, 프로필 매칭 키 |
| 3 | 작업 성격 | 신규 설계 / 기능 추가 / 버그 수정 / 리팩토링 | 신규=architect 강조, 버그=debugger 중심 |
| 4 | 도구 연동 방식 | MCP 서버(URL) / CLI·스크립트 / 없음 | tool-operator 포함 여부, gates.json 의 gate type |
| 5 | 테스트 프레임워크 | 감지·추천값 / 직접 지정 / 추천 요청 / 이번엔 없음 | Gate 3 명령 또는 manual, 테스트 작성 규칙 |
| 6 | 3rd-party 라이브러리 | 정해짐(목록) / 추천 요청 / 새 의존성 금지 | 컨벤션 Skill 의 허용 범위, 추천표(최대 5개), 의존성 추가 = 승인 지점 |
| 7 | 참조 문서 경로 | 있음(경로) / 없음 | 있으면 Phase 5 Skill 에 그대로 반영, 없으면 프로필 기본값 + 기존 코드 추정 |

**0-D. 보조 입력 (추정·기본값 허용)**
- 프로젝트 규모, 코드·테스트 루트, OS(settings 선택) 등은 자동 추정하거나 기본값을 쓰고, 필요할 때만 추가로 묻는다.

**0-E. 스택 프로필 확정**
- 감지 결과와 질문 2 의 답을 `references/stacks/*.md`의 `match`와 대조한다. 있으면 "프로필 사용: X". 없으면 `references/stacks/README.md` §3 의 규칙으로 초안을 만들고 청사진에 "스택 프로필 초안" 절로 노출한다(필드별 신뢰도: 확인됨(파일) / 사용자 입력 / 조사 / 추정).

### 신규/기존확장/유지보수 분기

| 상황 | 처리 방식 |
| --- | --- |
| 신규 구축 | 청사진을 만든 뒤 승인되면 전체 하네스를 구성 |
| 기존 확장 | 기존 Orchestrator, Agent, Skill, `CLAUDE.md`, `harness-stack.md`, `gates.json`을 읽고 필요한 Phase 만 다시 설계 |
| 운영/유지보수 | drift, 중복, 누락 테스트, 오래된 포인터, gates.json ↔ 실제 명령 불일치를 점검하고 개선 청사진 제시 |

### Phase 7: gates.json 과 스택 프로필 저장 (승인 후)

- `.claude/hooks/gates.json`을 프로필(초안) §3~§5 로 작성한다. 게이트 1 빌드/컴파일, 2 런타임 시작·로그, 3 자동 테스트. 각 게이트 `type`은 `command`(CLI) / `mcp`(MCP 서버) / `manual`(확인 안 됨). 스키마와 예시는 `assets/HOOK-README.md`, `assets/gates-examples/`.
- 프로필이 초안이었으면 `.claude/harness-stack.md`로 저장한다(`references/stacks/_template.md` 형식, `source: derived`). 다음 실행의 0-A 가 이 파일을 읽는다.
- `.claude/hooks/scope-guard.json`의 `sourcePaths`를 프로필 §2 "엔진·패키지 소스 경로"로 채운다. 확인되지 않으면 빈 배열로 두고 청사진에 `확인 필요`.

### Phase 8: 결과 확인 뷰어 (hooks)

7단계까지의 실행 기록(`artifacts/`)과 사람이 후속조치해야 할 항목을 hooks 가 viewer 로 띄워 한눈에 확인하게 한다.

**중요: hooks 스크립트와 viewer 를 직접 생성하지 않는다.** 이미 완성된 자산이 이 스킬의 `assets/` 폴더에 있다. Phase 8 은 그 자산을 프로젝트로 **복사하고 연결만** 한다.

- 자산 위치(이 스킬 내): `assets/hooks/`(Gate 1~3 검증 `harness-validate.ps1`·`harness-validate.sh` + 런처 4종 + `viewer/` + 선택형 Agent 라우터 `agent-router.*` + 정리 도구 `clear-artifacts.*` + `gates.json` 템플릿), `assets/harness.config.json`, `assets/settings.windows.json`, `assets/settings.macos.json`, `assets/settings.template.md`.
- 복사 대상(프로젝트): `assets/hooks/*` → `.claude/hooks/` (Phase 7 에서 작성한 `gates.json`은 템플릿으로 덮어쓰지 않는다). settings 는 OS 에 맞는 파일의 hook 을 `.claude/settings.json`에 병합한다(validate 항목 `timeout: 900` 포함). 개인 환경만이면 `.claude/settings.local.json`.
- 트리거: Claude Code Stop hook. 작업 종료 시 Stop hook 배열이 순서대로 실행된다. 별도로 PreToolUse 의 `scope-guard.*`가 문서 모드 조사 채널과 승인 전 엔진·패키지 소스 접근을 막는다.
- 동작: tool-operator(없으면 Orchestrator)가 검증 준비를 마치면 `artifacts/.viewer-state/validate-requested`를 만든다. 다음 Stop 에서 **(1) Gate 1~3 자동 검증**(`harness-validate.*`)이 마커를 소비하고 `gates.json`을 실행한다. 결과 기록 시 `.claude/hooks/.viewer-state/validation-done`을 만든다. **(2) 뷰어 오픈**(`open-viewer.*`)은 완료 마커를 소비한 경우에만 Node 서버와 브라우저를 연다. 검증 요청이 없는 일반 Stop 은 둘 다 즉시 스킵한다.
- 전제: **Node.js 필요**(뷰어). Windows 는 PowerShell, macOS/Linux 는 `python3`.
- 4단계 사용자 피드백은 viewer 에서 submit 시 서버가 `artifacts/04-user-feedback.md`로 저장한다. 🔧(수동) 단계가 있으면 안내문과 함께 폼이 활성화된다.
- 마무리로 이번 실행을 `artifacts/chain-log.md`에 `improvement-log.md`의 축약본으로 누적한다(덮어쓰지 않음). `improvement-log.md`는 최신 1건만 남기도록 덮어쓴다.

복사·연결 절차와 OS 별 명령, 환경변수·로그는 `assets/README.md`와 `assets/HOOK-README.md`에 있다. 청사진에는 "Phase 8: assets 의 hooks·viewer 를 `.claude/`로 복사하고 Stop hook 등록(Node.js 필요), gates.json 은 위 초안으로 작성"으로 표기한다.

### 선택형 Agent 백엔드 라우팅

`assets/harness.config.json`을 `.claude/harness.config.json`으로 복사하면 Agent 별 백엔드를 선택할 수 있다. 기본값은 모두 `internal`이다. `external`로 지정된 Agent 가 Task/Agent 도구로 호출되면 `agent-router.*`가 호출을 거부하고 설정의 `reason`을 반환한다. 키는 실제 Agent 파일명(프로필 매핑 이름)과 같아야 한다. macOS/Linux 라우터에는 `jq`가 필요하다.

## 표준 개발 하네스 구성

아래 5개 역할을 기본 후보로 둔다. 프로젝트 유형·작업 성격·도구 연동에 따라 일부를 빼거나 합친다. 이름은 스택 프로필 §9 가 바꿀 수 있다(예: `implementer` → `gameplay-engineer`, `tool-operator` → `unity-ai-operator`).

| Agent 파일 | 역할 | 언제 포함하나 |
| --- | --- | --- |
| `.claude/agents/architect.md` | 설계/아키텍처 — 모듈 구조, 책임 분리, 인터페이스 | 신규 설계, 큰 기능 추가 |
| `.claude/agents/implementer.md` | 구현 — 해당 언어·프레임워크 코드 작성 | 전체 오케스트레이션에 코드 구현이 있을 때 (결정이 끝난 구현은 현재 대화에서 직접) |
| `.claude/agents/debugger.md` | 버그 수정/디버깅 — 에러 분석, 원인 추적, 패치 | 버그 수정 비중이 큰 프로젝트. 없으면 게이트 실패는 implementer 가 처리 |
| `.claude/agents/code-reviewer.md` | 코드 리뷰/리팩토링 — 컨벤션, 성능, 책임 분리, 설계↔구현 매칭 | 여러 모듈 영향 또는 회귀 위험이 클 때 |
| `.claude/agents/tool-operator.md` | 에디터/런타임/외부 도구에 MCP·CLI 로 명령 — 빌드·실행·테스트 실행, 자산 작업 위임, 검증 요청 마커 생성 | 도구 연동(MCP 또는 CLI 전담)이 있을 때 |
| `.claude/agents/doc-writer.md` | PRD·설계 문서 초안 — 넘겨받은 참조만 근거, 도구는 Read/Write/Edit 뿐 | PRD 경로(`doc-planning`)를 둘 때 |

Agent 는 Orchestrator 를 통해서만 불리는 것이 아니다. architect(배치 판단), code-reviewer(리뷰), tool-operator(에디터·런타임 조작)는 그 한 가지 일에 바로 호출될 수 있고, 이때는 Team·`artifacts/`를 만들지 않는다. 공통 Skill 로는 `{lang}-convention-guide`, `scope-gate`, `doc-planning`을 둔다(`references/scope-prd-templates.md`).

도구 연동이 없으면 tool-operator 대신 수동 체크리스트를 Orchestrator 에 두고, Orchestrator 가 검증 요청 마커를 만든다.

4단계 검증 게이트의 1~3단계는 `validate-requested` 마커가 있는 Stop 에서 `harness-validate.*`가 `gates.json`대로 한 번에 수행한다. Gate 1 은 빌드/컴파일, Gate 2 는 런타임 시작·로그, Gate 3 은 자동 테스트. 실패하면 Claude Stop 을 차단해 수정 루프로 이어가며, 재시도 Stop 은 마커 없이 다시 검증한다. 자동화 수단이 없는 게이트는 "🔧 수동 검증 필요"로 표시한다.

도구 연동 패턴, 자동 검증 hook 동작, tool-operator 위임 규칙은 `references/tool-integration-guide.md`를 읽는다.

## 실행 하네스 구성 위치

| 목적 | 위치 |
| --- | --- |
| 프로젝트 안내·라우팅 | `CLAUDE.md` |
| 스택 프로필(초안) | `.claude/harness-stack.md` |
| Agent 정의 | `.claude/agents/{agent-name}.md` |
| 작업 Skill | `.claude/skills/{skill-name}/SKILL.md` |
| Orchestrator Skill | `.claude/skills/dev-orchestrator/SKILL.md` (프로필 이름 적용 가능) |
| 검증 hooks·게이트 설정 | `.claude/hooks/`, `.claude/hooks/gates.json` |
| 설계·검토·기록 | `artifacts/` |
| 실제 코드 | 프로필이 정한 정규 위치 |
| PRD | `docs/plan/<주제>.md` (청사진에서 변경 가능) |
| 조사 범위 설정 | `.claude/hooks/scope-guard.json` |
| 산출물 지도 | `artifacts/README.md` |
| 개선 기록 | `artifacts/improvement-log.md` |

`CLAUDE.md`에는 전체 실행 규칙을 길게 복사하지 않는다. 하네스 존재, 스택, 자연어 라우팅(Scope Gate·문서/코드·3단계·승인 PRD 빠른 경로·재사용 게이트), 조사 범위 정본, 주요 위치, 프로젝트 규칙(코드 위치·빌드/테스트 명령·허용 라이브러리)을 둔다. 매 세션 로드되는 파일이므로 변경 이력은 `.claude/CHANGELOG.md`로 뺀다.

## Agent Team 실행 기준

Agent Team 으로 간주하려면 Agent 정의 파일만으로는 부족하고, Orchestrator Skill 안에 `TeamCreate`, `TaskCreate`, `TaskUpdate`, `TaskGet`, `SendMessage`, `TeamDelete` 흐름과 파일 산출물 계약이 있어야 한다.

Agent Team 을 쓰기 좋은 경우: 설계 결정이 구현 방향을 바꿀 때, 구현자-리뷰어가 빌드 에러·컨벤션을 주고받을 때, 디버거가 찾은 원인이 리팩토링 범위를 바꿀 때, 여러 모듈을 병렬로 만들고 통합할 때. 설계 결정이 끝난 작업은 파일 수와 무관하게 단일 흐름(직접 처리)으로 둔다.

팀 규모는 작게 시작한다. 1인 작업은 2-3명, 소규모 팀 작업도 보통 5명을 넘기지 않는다. 자세한 팀 계약은 `references/agent-team-design.md`를 읽는다.

## 참조 문서

- `references/harness-principles.md`: 설계 원칙, 품질 기준, 피해야 할 것, 하네스 7요소
- `references/harness-design-workflow.md`: 청사진 게이트, Phase 0-8(0-A~0-E), 프로젝트 유형별 분기, Phase 8 뷰어
- `references/agent-team-design.md`: Agent/Skill/Orchestrator 구분, 표준 역할 매핑, 실행 모드, Agent Team 계약, 팀 패턴, Agent 파일 구조
- `references/tool-integration-guide.md`: MCP/CLI/없음 3패턴, tool-operator 위임, hook 용 MCP·CLI 패턴, gates.json 작성 가이드
- `references/orchestrator-artifacts-template.md`: 청사진·Agent·Skill·Orchestrator·`CLAUDE.md`·`artifacts/` 템플릿
- `references/scope-prd-templates.md`: `scope-gate`·`doc-planning` Skill, `doc-writer` Agent, PRD 문서 템플릿과 기준값
- `references/testing-qa-evolution.md`: 4단계 게이트, type 분기, drift, 개선 기록
- `references/stacks/README.md`, `references/stacks/_template.md`: 스택 프로필 선택·초안 도출·형식·기여
