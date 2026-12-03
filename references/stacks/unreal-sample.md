---
stack: unreal-sample
display_name: Unreal Engine 5 (C++) — 가벼운 공통 프로필
match:
  languages: [cpp]
  frameworks: [unreal, ue5, unreal-engine]
  markers: ["*.uproject", "Source/*.Target.cs"]
source: profile
---

# Unreal Engine 5 (C++) 스택 프로필 — 가벼운 공통판

언리얼 게임 개발에 공통인 내용만 담은 가벼운 프로필이다. 프로젝트마다 다른 값(엔진 설치 경로, 프로젝트·모듈 이름, 테스트 필터, MCP 툴 이름)은 플레이스홀더로 두었고, 하네스를 만들 때 0-A·0-C 에서 확인해 채운다. 그래서 §11 의 게이트는 모두 `manual`로 시작한다.

프로젝트에서 채울 값:

| 플레이스홀더 | 뜻 | 확인 방법 |
| --- | --- | --- |
| `<EngineRoot>` | 엔진 설치 폴더 | 런처 설치 위치 또는 소스 빌드 폴더 (사용자에게 묻는다) |
| `<ProjectName>` | `.uproject` 파일 이름 | 프로젝트 루트의 `*.uproject` |
| `<Module>` | 게임 모듈 이름 | `Source/` 아래 폴더, `*.Build.cs` |
| `<TestFilter>` | 자동화 테스트 이름 접두어 | 프로젝트 테스트 코드의 테스트 경로 문자열 |

## 1. 개요
- 프로젝트 유형: 게임 엔진
- 언어 / 프레임워크·엔진 / 버전 확인 방법: C++ (+ 블루프린트) / Unreal Engine 5. 작성 시점 기준은 5.8 이지만 버전은 못박지 않는다. 현재 설치된 버전 기준으로 쓰고, `<ProjectName>.uproject`의 `EngineAssociation` 값으로 확인한다.
- 한 줄 요약: `.uasset`·`.umap`은 바이너리라 텍스트로 고칠 수 없고 diff 도 볼 수 없다. 코드는 `Source/`에서만 고치고, 에셋·레벨 변경은 에디터(MCP 또는 사람)를 거치며 승인을 받는다.

## 2. 프로젝트 구조 단서
- 코드 정규 위치: `Source/<Module>/` (보통 `Public/`, `Private/`), 프로젝트 플러그인은 `Plugins/<Plugin>/Source/`
- 테스트 위치·네이밍: 공식 문서에 정해진 위치는 없다. 관례는 `Source/<Module>/Private/Tests/` (확인 필요 — 프로젝트의 기존 테스트 위치를 따른다). Spec 테스트 파일은 `.spec.cpp` 확장자를 쓰고 이름에 "Test"를 넣지 않는다(공식 권장, 강제 아님).
- 설정 파일: `<ProjectName>.uproject`(모듈·플러그인 목록), `Source/*.Target.cs`, `Source/<Module>/<Module>.Build.cs`(모듈 의존성), `Config/Default*.ini`
- 0-A 에서 추가로 읽을 것: `*.uproject`의 `Modules`·`Plugins`·`EngineAssociation`, 모든 `*.Build.cs`의 의존 모듈 목록, `Config/DefaultEngine.ini`의 기본 맵·GameMode, `.mcp.json`(Unreal MCP 연결 여부)
- 엔진·패키지 소스 경로: `<EngineRoot>/Engine/Source`, `<EngineRoot>/Engine/Plugins`. 프로젝트 안의 생성물 `Intermediate/`, `Saved/`, `Binaries/`, `DerivedDataCache/`는 읽기·수정 대상이 아니다.
- 큰 참조 문서와 색인: 팀 컨벤션·아키텍처 문서가 300줄을 넘으면 `.claude/reference/<문서>-index.md`

## 3. 빌드/컴파일 (Gate 1)
- 수단: manual (기본값). 하네스 생성 시 `<EngineRoot>`가 확인되면 command 로 올린다.
- 명령 또는 MCP 툴: command 후보는 아래와 같다 (확인 필요 — 공식 문서에서 이 형식을 확인하지 못했고 커뮤니티 자료 기준이다. `<EngineRoot>`에 `Build.bat`이 실제로 있는지 본 뒤에 쓴다).
  ```
  "<EngineRoot>/Engine/Build/BatchFiles/Build.bat" <ProjectName>Editor Win64 Development -Project="<프로젝트 절대 경로>/<ProjectName>.uproject" -WaitMutex
  ```
- 성공/실패 판정: exit code 만 쓴다. failRegex 는 비워 둔다(UBT 출력은 컴파일러마다 형식이 달라 실제 출력을 본 뒤 정한다).
- 평균 소요 시간 / timeoutSec: 증분 빌드 수 분, 전체 빌드는 수십 분까지 걸린다. command 로 올릴 때 `timeoutSec` 1800 을 제안한다 (확인 필요).
- 전제(설치 도구): Unreal Engine, Visual Studio C++ 빌드 도구(Windows). 에디터가 열려 있으면 에디터 타깃 빌드가 실패할 수 있다. 그때는 에디터의 Live Coding 으로 컴파일하고 사람이 결과를 확인한다.

## 4. 런타임 시작과 로그 (Gate 2)
- 수단: manual (기본값). Unreal MCP 가 연결돼 있고 PIE·로그 툴 이름이 확인되면 mcp 로 올린다.
- 시작 방법: 에디터에서 Play In Editor(PIE) 시작
- 에러 로그 위치·패턴: Output Log 와 `Saved/Logs/<ProjectName>.log`. 패턴 후보 `Error:`, `Ensure condition failed`, `Fatal error` (확인 필요 — 실제 로그를 본 뒤 failRegex 로 정한다)
- 종료 방법: PIE Stop. mcp 게이트로 올리면 Stop step 에 `always`를 둔다.

## 5. 자동 테스트 (Gate 3)
- 프레임워크: Unreal Automation Test Framework (Spec 포함). 엔진에 의존하지 않는 순수 단위 테스트는 Low-Level Tests(Catch2 기반)가 따로 있지만 이 프로필의 기본값은 아니다.
- 명령 또는 MCP 툴: 수단은 manual (기본값). command 후보는 아래와 같다.
  ```
  "<EngineRoot>/Engine/Binaries/Win64/UnrealEditor-Cmd.exe" "<프로젝트 절대 경로>/<ProjectName>.uproject" -ExecCmds="Automation RunTest <TestFilter>;Quit" -ReportExportPath="<출력 폴더>" -unattended -nullrhi -log
  ```
  `-ExecCmds="Automation RunTest …;Quit"`와 `-ReportExportPath`는 공식 문서에서 확인했다. 실행 파일 경로와 `-unattended -nullrhi -log`는 커뮤니티 자료 기준이다 (확인 필요). `-nullrhi`는 렌더링이 필요한 테스트를 깨뜨릴 수 있다.
- 결과 파싱: 공식 문서에 결과를 알리는 로그 문자열이 없다. `-ReportExportPath`가 쓰는 JSON 보고서로 판정하는 쪽이 안전하다. passRegex / failRegex 는 실제 출력을 본 뒤 정한다 (확인 필요).
- 테스트 작성 규칙: 테스트 이름은 `<ProjectName>.<기능>.<케이스>`처럼 프로젝트 접두어로 시작해 `<TestFilter>` 하나로 전부 고를 수 있게 한다. 새 게임플레이 로직에는 최소 한 개의 테스트를 둔다.

## 6. 도구 연동
- 방식: MCP 서버 (선택) | 없음
- MCP: 엔진 내장 **Unreal MCP** 플러그인(5.8 부터, Experimental — API 가 바뀔 수 있다). 그 이전 버전에는 없다.
  - 켜는 법: Edit > Plugins 에서 "Unreal MCP"와 "All Toolsets"를 켜고 에디터를 재시작한다. Editor Preferences > General > Model Context Protocol > Auto Start Server 를 켜거나, 콘솔에서 `ModelContextProtocol.StartServer`.
  - URL·전송: 기본 `http://127.0.0.1:8000/mcp`, HTTP 전송만 지원한다(stdio 불가). 콘솔 명령 `ModelContextProtocol.GenerateClientConfig ClaudeCode`가 프로젝트 루트에 `.mcp.json`(서버 이름 `unreal-mcp`)을 만든다.
  - 툴 탐색 방법(메타툴): `list_toolsets` → `describe_toolset` → `call_tool`
  - 이 하네스가 쓰는 툴 목록:

    | 용도 | 툴 이름 |
    | --- | --- |
    | PIE 시작 / 종료 | `<pie_start_tool>` / `<pie_stop_tool>` (확인 필요) |
    | Output Log 읽기 | `<read_log_tool>` (확인 필요) |
    | 자동화 테스트 실행 | `<run_tests_tool>` (확인 필요) |
    | 액터·레벨 조회·편집 | SceneTools, ActorTools 툴셋 안의 툴 (이름 확인 필요) |

    공식 문서에는 개별 툴 이름이 없다. 하네스 생성 시 `list_toolsets`와 `describe_toolset`으로 조회해 채운다. 해당 툴이 없으면 그 게이트는 manual 로 둔다.
- CLI: §3 의 Build.bat, §5 의 UnrealEditor-Cmd (둘 다 `<EngineRoot>` 확인 후)
- tool-operator 위임 규칙(스택 고유): 에디터 조작(MCP 호출)은 `editor-operator`만 한다. 툴 호출은 게임 스레드에서 차례로 실행되므로 겹쳐 보내지 않는다. 서버에 인증이 없으므로 로컬 밖으로 열지 않는다. Live Coding 뒤에는 툴 스키마가 낡을 수 있어 `ModelContextProtocol.RefreshTools` 후 다시 연결한다.
- 연동이 없을 때의 수동 체크리스트:
  1. 에디터 또는 IDE 에서 컴파일하고 에러 0 인지 본다.
  2. PIE 를 실행해 바꾼 기능을 재현하고 Output Log 에 새 Error 가 없는지 본다.
  3. Session Frontend > Automation 에서 프로젝트 테스트를 돌려 전부 통과하는지 본다.

## 7. 권장 3rd-party 라이브러리
사용자가 0-C 질문 6 에서 "추천 요청"을 고른 경우에만 적용. 최대 5개.

해당 없음 — 가벼운 공통 프로필이라 추천 목록을 두지 않는다. 엔진 내장 모듈·플러그인을 먼저 쓰고, 프로젝트가 쓰는 플러그인은 하네스 생성 시 `*.uproject`의 `Plugins`와 `*.Build.cs`에서 읽는다.

금지·주의 라이브러리: 새 플러그인·모듈 의존성 추가는 승인 지점이다(§10).

## 8. 코딩 컨벤션 기본값 (참조 문서가 없을 때)
- 네이밍: Epic C++ 코딩 표준을 따른다. PascalCase, 타입 접두어(`U` UObject 파생, `A` AActor 파생, `S` SWidget 파생, `I` 인터페이스, `T` 템플릿, `E` enum, `F` 그 밖의 타입), bool 변수는 `b` 접두어, bool 을 돌려주는 함수는 `IsVisible()`처럼 질문형.
- 파일·폴더 규칙: 모듈 밖에 공개하는 헤더는 `Public/`, 구현과 내부 헤더는 `Private/`. 모듈 의존성은 `*.Build.cs`에만 적는다.
- 리뷰어 체크 항목(성능·안전):
  - `Tick` 안의 할당, 액터 전체 검색, 동기 에셋 로드
  - UObject 포인터 멤버에 `UPROPERTY` 누락(GC 가 수거해 댕글링 포인터가 된다)
  - 게임 스레드 밖에서 UObject 접근
  - 헤더의 불필요한 include (전방 선언으로 대체)
  - 멀티플레이 프로젝트면 서버 권한 확인 없이 상태를 바꾸는 코드

## 9. Agent 이름 매핑
| 범용 | 이 스택 |
| --- | --- |
| architect | architect |
| implementer | gameplay-engineer |
| debugger | debugger |
| code-reviewer | code-reviewer |
| tool-operator | editor-operator |
| dev-orchestrator | unreal-dev-orchestrator |

파일명·Task 담당자·`harness.config.json` 키를 모두 이 이름으로 맞춘다.

## 10. 스택 고유 승인 지점 / 위험 작업
- `.uasset`·`.umap`(블루프린트, 레벨, 데이터 에셋)의 생성·수정·삭제·이름 변경·이동. 바이너리라 되돌리기 어렵고, 이동·이름 변경은 리디렉터를 남긴다.
- `*.uproject`, `*.Build.cs`, `*.Target.cs` 변경(모듈·플러그인 의존성 추가 포함)
- `Config/Default*.ini` 변경
- 리플렉션에 노출된 `UCLASS`·`USTRUCT`·`UPROPERTY`의 이름 변경이나 삭제. 블루프린트와 저장된 에셋의 참조가 깨진다.
- 헤더(`UCLASS`·`UFUNCTION` 선언)를 바꾼 뒤 Live Coding 으로만 반영하는 것. 에디터 재시작과 전체 빌드가 필요하므로 사용자에게 알린다.
- `Intermediate/`, `Saved/`, `Binaries/`, `DerivedDataCache/` 삭제와 프로젝트 파일 재생성
- 엔진 소스 수정(소스 빌드 엔진일 때)

## 11. gates.json 기본값
세 게이트 모두 `manual`로 시작한다. 하네스 생성 시 `<EngineRoot>`와 MCP 툴 이름이 확인된 게이트만 §3~§5 의 후보로 바꾼다.

```json
{
  "_comment": "가벼운 공통 프로필 기본값. 엔진 경로와 Unreal MCP 툴 이름이 프로젝트에서 확인되기 전까지 모두 manual 이다. 확인 후 references/stacks/unreal-sample.md 의 3~5절 후보로 바꾼다.",
  "version": 1,
  "stack": "unreal-sample",
  "cwd": ".",
  "timeoutSec": 1800,
  "maxDetailLines": 25,
  "gates": [
    {
      "id": 1,
      "name": "빌드/컴파일",
      "type": "manual",
      "checklist": [
        "에디터(Live Coding) 또는 IDE 에서 에디터 타깃을 컴파일하고 에러 0 확인",
        "헤더의 UCLASS·UFUNCTION 선언을 바꿨다면 에디터를 닫고 전체 빌드로 확인"
      ]
    },
    {
      "id": 2,
      "name": "런타임 시작·로그",
      "type": "manual",
      "checklist": [
        "PIE 를 실행해 변경한 기능을 재현",
        "Output Log 에 새 Error·Ensure·Fatal 이 없는지 확인",
        "PIE 종료"
      ]
    },
    {
      "id": 3,
      "name": "자동 테스트",
      "type": "manual",
      "checklist": [
        "Session Frontend > Automation 에서 프로젝트 테스트(<TestFilter>)를 실행",
        "전부 통과 확인, 실패가 있으면 테스트 이름과 메시지를 기록"
      ]
    }
  ]
}
```

## 12. 참조
현재 설치된 버전 기준으로 읽는다.

- Unreal MCP in Unreal Editor: https://dev.epicgames.com/documentation/unreal-engine/unreal-mcp-in-unreal-editor
- Run Automation Tests: https://dev.epicgames.com/documentation/en-us/unreal-engine/run-automation-tests-in-unreal-engine
- Automation Test Framework: https://dev.epicgames.com/documentation/en-us/unreal-engine/automation-test-framework-in-unreal-engine
- Automation Spec: https://dev.epicgames.com/documentation/en-us/unreal-engine/automation-spec-in-unreal-engine
- Low-Level Tests: https://dev.epicgames.com/documentation/en-us/unreal-engine/lowlevel-tests-in-unreal-engine
- Unreal Build Tool: https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-build-tool-in-unreal-engine
- Epic C++ Coding Standard: https://dev.epicgames.com/documentation/en-us/unreal-engine/epic-cplusplus-coding-standard-for-unreal-engine
- Context7 라이브러리 id: 확인 필요 (이 세션에서 Context7 을 쓸 수 없었다)
