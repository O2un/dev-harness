# 스택 프로필 (references/stacks/)

코어 문서는 스택에 독립적이다. 특정 언어·프레임워크·엔진의 사실(코드 위치, 빌드·테스트 명령, 도구 연동 수단, 권장 라이브러리, 승인 지점, Agent 이름)은 **스택 프로필** 한 파일에 모은다. 프로필은 `_template.md` 형식을 따르며 파일명이 `stack` id 다.

```
references/stacks/
  README.md        이 문서
  _template.md     프로필 형식 (여기서 복사해 시작)
  <id>.md          프로필 (예: unity.md, unreal.md, node-web.md) — 현재 포함: unreal-sample.md
assets/stacks/<id>/   선택. 프로필 전용 gates.json, 추가 hook, Agent 템플릿
```

## 1. 프로필 선택 (Phase 0-E)

1. 0-A 에서 감지한 매니페스트와 0-C 질문 2(언어·프레임워크·버전) 답을 각 프로필 frontmatter 의 `match.languages / frameworks / markers`와 비교한다. 프레임워크 이름이 맞으면 그 프로필, 언어만 맞으면 후보로 제시하고 사용자에게 고르게 한다.
2. 프로젝트에 `.claude/harness-stack.md`가 이미 있으면(이전 실행이 저장한 초안) 그것을 프로필로 취급하고 0-B 에서 "저장된 스택 프로필 초안 기준으로 진행할까요?"로 확인한다.
3. 프로필을 찾으면 청사진에 "프로필 사용: {display_name}"을 적고 아래 "Phase 별 소비" 대로 쓴다.
4. 없으면 §3 의 규칙으로 **초안을 도출**한다.

## 2. Phase 별 소비 섹션

| 프로필 섹션 | 쓰는 Phase | 어디에 반영되나 |
| --- | --- | --- |
| §1 개요, §2 구조 단서 | 0-A / 0-B | 자동 읽기 대상 추가, 감지 요약 |
| §2 엔진·패키지 소스 경로 | 7 | `.claude/hooks/scope-guard.json`의 `sourcePaths` |
| §3 빌드, §4 런타임, §5 테스트 | 7 | `.claude/hooks/gates.json` (gate 1·2·3) |
| §6 도구 연동 | 4, 6 | tool-operator 포함 여부·규칙, Orchestrator 수동 체크리스트 |
| §7 권장 라이브러리 | 0-C 질문 6, 5 | 추천표(사용자가 "추천 요청"일 때만), 컨벤션 Skill 의 허용 라이브러리 범위 |
| §8 코딩 컨벤션 기본값 | 5 | 참조 문서가 없을 때 컨벤션 Skill 의 최소 규칙 |
| §9 Agent 이름 매핑 | 4, 6, 8 | Agent 파일명, Orchestrator 이름·Task 담당자, `harness.config.json` 키 |
| §10 승인 지점·위험 작업 | 6 | Orchestrator 의 사람 승인 지점 |
| §11 gates.json 기본값 | 7 | 복사 후 프로젝트 값으로 수정 |
| §12 참조 | 청사진, 생성 `CLAUDE.md`의 조사 범위 | 출처 링크, 묻지 않고 쓰는 공식 문서 |

## 3. 프로필이 없을 때: 스택 프로필 초안 도출

`_template.md`의 각 섹션을 아래 **출처 우선순위**로 채우고, 필드마다 신뢰도를 적는다. 초안은 청사진의 "스택 프로필 초안" 절로 사용자에게 보여 승인받고, 승인 후 Phase 7 에서 프로젝트의 `.claude/harness-stack.md`(`source: derived`)로 저장한다. 다음 실행의 0-A 가 이 파일을 읽는다.

| 순위 | 출처 | 신뢰도 표기 | 예 |
| --- | --- | --- | --- |
| 1 | 프로젝트 파일 | `확인됨(파일)` | `package.json` scripts, `*.csproj`의 TargetFramework·테스트 패키지(NUnit/xunit/MSTest), `pyproject.toml`의 pytest 설정, `Cargo.toml`, `go.mod`, `CMakeLists.txt`의 `enable_testing`/gtest/Catch2, `*.uproject`, `.github/workflows/*.yml`의 build/test 단계(실제 명령의 최고 출처), `Makefile`, lockfile(라이브러리 실제 설치 여부) |
| 2 | 0-C 답변 | `사용자 입력` | 언어·버전, 도구 연동 방식·URL, 테스트 프레임워크, 라이브러리 목록 |
| 3 | 웹 조사 | `조사` + URL | 빈 칸이거나 버전 민감한 항목만: "{프레임워크} test runner CLI", "{엔진} headless automation", "{도구} MCP server". URL 을 §12 에 기록 |
| 4 | 모델 지식 | `추정` | 마지막 수단. 반드시 `추정`으로 표기 |

강제 규칙:

- `gates.json`의 `type: command`는 도구 존재가 확인된 경우(lockfile·의존성·CI·`where`/`which`)에만 쓴다. 미확인이면 그 게이트는 `manual` + 체크리스트, 청사진에는 `확인 필요`.
- `type: mcp`는 사용자가 MCP 서버 URL 을 주었거나 `.mcp.json`에서 확인된 경우에만 쓴다. 툴 이름은 서버의 툴 목록을 조회해 확정하고, 조회할 수 없으면 플레이스홀더로 두고 `확인 필요`로 표시한다.
- 권장 라이브러리는 사용자가 0-C 질문 6 에서 "추천 요청"을 고른 경우에만, 최대 5개, 각각 한 줄 이유와 함께 제시한다. 승인된 것만 컨벤션 Skill 에 기록한다.
- 버전을 못박지 않는다. "현재 설치된 버전 기준"으로 쓰고 확인 명령(§1)을 남긴다.

테스트 프레임워크 기본 매핑(출처가 없을 때 제안용, 반드시 사용자 확인):

| 언어 | 단위 테스트 | Gate 3 명령 예 |
| --- | --- | --- |
| C# (.NET) | NUnit / xUnit / MSTest | `dotnet test` |
| C# (Unity) | Unity Test Framework (NUnit 기반) | 에디터 CLI/MCP 로 실행 — Unity 프로필 참조 |
| C++ | 확인 필요: GoogleTest / Catch2 / doctest, 엔진이면 엔진 자동화 테스트(UE `Automation RunTests`) | `ctest` 또는 엔진 CLI |
| Rust | `#[test]` | `cargo test` |
| TypeScript/JavaScript | vitest / jest / node:test (package.json 으로 확인) | `npm test` |
| Python | pytest / unittest | `pytest` |
| Go | testing | `go test ./...` |
| Java/Kotlin | JUnit | `./gradlew test` / `mvn test` |
| Swift | XCTest | `swift test` / `xcodebuild test` |
| Dart/Flutter | test | `flutter test` |

## 4. 프로필 승격과 기여

- 프로젝트의 `.claude/harness-stack.md`가 몇 번의 실행을 거쳐 안정되면 `references/stacks/<id>.md`로 복사하고 frontmatter 를 `source: profile`로 바꾸면 정식 프로필이 된다. 프로젝트 고유 값(경로·포트)은 플레이스홀더로 바꾼다.
- 프로필 전용 hook·gates.json·Agent 템플릿이 필요하면 `assets/stacks/<id>/`에 두고 frontmatter `assets`에 경로를 적는다. Phase 8 은 코어 `assets/hooks/*`를 먼저 복사한 뒤 프로필 자산을 덮어쓴다.
- 프로필 하나가 코어 문서를 수정하게 만들지 않는다. 코어에 없는 개념이 필요하면 코어를 먼저 일반화한다.
