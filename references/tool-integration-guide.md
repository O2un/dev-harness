# 도구 연동 사양 (tool-operator + 자동 검증 hook 제작용)

하네스가 코드 밖의 세계(빌드 도구, 런타임, 에디터, 외부 서비스)와 만나는 방법을 정한다. 스택별 구체 툴 이름·명령·URL 은 `stacks/<id>.md`(또는 프로젝트의 `.claude/harness-stack.md`) §3~6 이 정하고, 이 문서는 공통 패턴만 다룬다.

## 1. 연동 방식 3종

| 방식 | 무엇인가 | 대화 중(Agent) | Stop hook(자동 검증) |
| --- | --- | --- | --- |
| **MCP 서버** | 에디터·런타임이 Streamable HTTP(`/mcp`) 또는 stdio 로 MCP 툴을 노출 (게임 엔진 에디터, DB·브라우저 MCP 등) | Claude Code 의 MCP 도구로 tool-operator 가 호출 | `harness-validate.*`가 raw JSON-RPC 로 `tools/call`·`resources/read` (gate `type: mcp`) |
| **CLI·스크립트** | 빌드·테스트·실행 명령이 있음 (`dotnet`, `npm`, `cargo`, `pytest`, 엔진 헤드리스 CLI) | tool-operator 또는 implementer 가 Bash 로 실행 | gate `type: command` |
| **없음** | 둘 다 없거나 확인 안 됨 | tool-operator 제외, Orchestrator 에 수동 체크리스트 | gate `type: manual` |

하나의 프로젝트가 둘을 섞어 쓸 수 있다(예: 빌드·테스트는 CLI, 에디터 자산 조작은 MCP). Phase 0-C 질문 4·5 의 답과 0-A 에서 확인한 도구 존재 여부로 게이트별 type 을 정한다. **확인되지 않은 수단은 `manual`** 이다.

## 2. 작업 분담 (Claude 직접 vs 도구 위임)

| 작업 | 주체 |
| --- | --- |
| 코드 로직 작성·수정 | Claude (implementer) |
| 코드 리뷰·리팩토링 판단 | Claude (code-reviewer) |
| 버그 원인 분석 | Claude (debugger) |
| 빌드·컴파일 실행 / 상태 조회 | 도구 위임 (CLI 또는 MCP) |
| 런타임 시작·종료, 로그·에러 읽기 | 도구 위임 |
| 테스트 실행 | 도구 위임 |
| 에디터 자산(오브젝트·씬·레벨·블루프린트 등) 생성·배치 | MCP 위임 (사람 승인 후) |
| 외부 서비스 상태 조회(DB·브라우저·API) | MCP 위임 |

기준: 코드 작성·판단은 Claude, 환경의 상태를 바꾸거나 조회하는 작업은 도구에 위임한다.

## 3. tool-operator 설계 규칙

대화 중 능동적으로 환경을 조작하는 작업은 tool-operator 가 맡는다(자동 검증 hook 과 별개로, 작업 단계에서 사용).

- 명령 전 요약·승인: 되돌리기 어려운 변경(자산 생성·삭제, 스키마 변경, 배포)은 변경 내용을 사람에게 요약하고 승인받은 뒤 실행한다. 읽기·조회·빌드·테스트는 승인 없이 실행한다.
- 변경 후 검증: 실행 후 상태·로그를 다시 조회해 에러 여부를 확인하고 `artifacts/`에 기록한다.
- 자동 검증 준비: 코드·자산 변경이 끝나 "지금 검증해도 되는 상태"일 때만 `artifacts/.viewer-state/validate-requested`를 만든다. 중간 작업 턴에는 만들지 않는다. **tool-operator 가 없는 하네스에서는 Orchestrator 가 구현 단계 끝에 이 마커를 만든다.**
- 위임 단위: 작은 단위로 위임한다(예: "모듈 X 빌드 후 에러 확인").
- 실패 처리: 실패·예상 외 결과 시 자동 재시도 1회 후 사람에게 보고한다.
- 툴 탐색: MCP 서버의 툴 목록은 버전마다 바뀐다. 하네스 문서에 특정 버전의 툴 이름을 못박지 말고 "현재 연결된 서버의 툴 목록을 먼저 조회한다"로 쓴다. 메타툴(`list_toolsets`, `describe_tools` 류)을 제공하는 서버는 그것으로 먼저 탐색한다.

## 4. 위임 메시지 형식

```md
위임 대상: {MCP 서버 이름 | CLI}
작업 유형: 빌드 | 실행·로그 | 테스트 | 자산 생성·배치 | 상태 조회 | 기타
변경 요약 (사람 승인용, 되돌리기 어려운 변경일 때):
대상 파일/오브젝트:
사용할 도구·명령:
실행 후 확인할 것:
실패 시 대응:
결과 기록 위치: artifacts/{phase}-tool-result.md
```

## 5. hook 용 MCP 호출 패턴 (gate type: mcp)

`harness-validate.*`는 Claude Code 의 MCP 클라이언트를 쓰지 않고 HTTP 로 직접 JSON-RPC 를 보낸다.

1. `initialize`(protocolVersion, clientInfo) → `notifications/initialized`. 응답 헤더 `Mcp-Session-Id`가 있으면 이후 요청에 그대로 보낸다. 연결 실패 = 서버 미실행으로 보고 해당 게이트를 `🔧 MCP 연결 실패`로 기록한다(차단 없음).
2. step 마다 `tools/call {name, arguments}` 또는 `resources/read {uri}`.
3. 응답 본문이 SSE(`data: {...}`)면 첫 `data:` 줄만 JSON 으로 파싱한다.
4. 결과 텍스트 추출 순서: `result.structuredContent` → `result.content[].text`(JSON 이면 `data`/`message`) → `result.contents[].text`.
5. 에러 판정: `error` 필드, `result.isError: true`, 페이로드의 `success: false`.
6. 긴 작업(컴파일, 리로드)은 `poll` step 으로 리소스/툴을 반복 조회하며 `untilRegex`가 맞을 때까지 기다린다.
7. 실패해도 반드시 실행할 정리(Play 종료 등)는 step 에 `always: true`를 둔다.

이 패턴은 서버 구현에 독립적이다. 서버마다 다른 것은 툴 이름·인자·리소스 URI 이며 프로필 §6·§11 이 정한다.

## 6. CLI 패턴 (gate type: command)

- 판정 순서: `ignoreRegex`로 줄 제거 → `failRegex` 매치면 `❌` → `passRegex`가 있는데 미매치면 `❌` → `exitCodes`(기본 `[0]`).
- 종료되지 않는 프로세스(dev 서버, 에디터, 워치 모드)는 `runForSec`로 N초 샘플링 후 프로세스 트리를 종료하고 캡처 출력에 regex 만 적용한다. 그 전에 비정상 종료하면 `❌`.
- 로그가 파일로 가는 도구는 `logFile`을 지정한다.
- Windows 호환: `npm`처럼 `.cmd` 셔틀인 도구는 `commandWindows`를 두거나 배열 명령(`["npx", ...]`)을 쓴다. 배열 명령은 셸을 거치지 않아 따옴표 문제가 없다.
- 제한 시간: 게이트 `timeoutSec`의 합이 settings 의 hook `timeout`(기본 900) 아래여야 한다.
- 정규식은 .NET(PowerShell)과 Python 양쪽에서 통하는 문법만 쓴다(`(?im)`, `\b`, `\d`, `^…$`). 전방탐색·명명 그룹은 피한다.

## 7. 수동 체크리스트 템플릿 (연동 없음)

도구 연동이 없으면 tool-operator 를 제외하고 Orchestrator 와 `gates.json`(`manual`)에 아래를 둔다. hook 은 자동으로 `🔧 수동 검증 필요`와 체크리스트를 `02-validation.md`에 기록한다.

```md
## 수동 적용 체크리스트
1. [ ] implementer 가 만든 {정규 위치}/… 파일 확인
2. [ ] {빌드 명령 또는 IDE 빌드}로 에러 없는지 확인
3. [ ] {실행 방법}으로 시작 직후 에러 로그·예외 없는지 확인
4. [ ] {테스트 러너}로 테스트 통과 확인
5. [ ] 이상 시 로그 복사 → debugger 에 전달
```

## 8. gates.json 작성 가이드

Phase 7 에서 스킬이 프로필(또는 초안) §3~5 로 `.claude/hooks/gates.json`을 쓴다. 스키마 전체는 `assets/HOOK-README.md`, 예시는 `assets/gates-examples/`.

| 게이트 | 출처 | command 예 | mcp 예 |
| --- | --- | --- | --- |
| 1 빌드/컴파일 | 프로필 §3 | `dotnet build`, `npm run build`, `cargo build`, `cmake --build` | 컴파일 요청 툴 + 상태 리소스 `poll` + 에러 로그 읽기 |
| 2 런타임 시작·로그 | 프로필 §4 | `npm run dev`(runForSec), 바이너리 실행(runForSec), 엔진 헤드리스 실행 | 로그 clear → Play/시작 툴 → sleep → 에러 로그 읽기 → 종료(`always`) |
| 3 자동 테스트 | 프로필 §5 | `dotnet test`, `npm test`, `cargo test`, `pytest`, `go test ./...`, 엔진 자동화 테스트 CLI | 테스트 실행 툴 + 결과 텍스트 pass/fail regex |

규칙:

- 명령은 프로젝트 파일(`package.json` scripts, CI 워크플로, Makefile, 매니페스트)이나 사용자 답으로 **확인된 것만** 쓴다. 미확인이면 그 게이트는 `manual`.
- 각 게이트에 `name`을 스택 용어로 적는다(뷰어 카드 제목이 된다). 예: "컴파일", "Play 모드 콘솔", "NUnit 테스트".
- 경고만 있는 빌드를 막고 싶지 않으면 `onFail: "warn"`.
- 테스트 프레임워크가 "아직 없음"이면 gate 3 을 `manual`로 두고, improvement-log 에 "테스트 도입" 후속을 남긴다.

## 9. 안전 점검

- 되돌리기 어려운 변경(자산 삭제·대규모 리팩토링·스키마 변경·배포) 전 커밋/백업을 권장 단계로 둔다.
- 자동 검증 hook 은 프로세스를 띄우고 죽인다. 종료 시 프로세스 트리를 정리하지만, 에디터처럼 저장되지 않은 상태가 있는 도구는 Play 진입 전 사람이 저장하도록 안내한다.
- MCP 서버는 로컬(127.0.0.1)에서 돈다고 가정한다. 포트·전송은 환경마다 다르므로 특정 값을 못박지 않고 `gates.json`·`.mcp.json`에서 읽는다.
- 외부 서비스에 쓰기(배포, 결제, 메일 발송 등)를 하는 툴은 자동 검증 게이트에 넣지 않는다.
- AI 생성 자산에는 생성 표시 메타데이터가 붙을 수 있다. 상용 배포 시 사용 권리·스토어 정책은 사람 책임으로 명시한다.
