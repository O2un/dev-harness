---
stack: <id>                       # 파일명과 동일. 예: unity, unreal, node-web, python-cli
display_name: <표시 이름>          # 예: Unity (C#), Unreal Engine 5 (C++)
match:
  languages: [<언어>]             # 소문자. 예: [csharp], [cpp], [typescript, javascript]
  frameworks: [<프레임워크/엔진>]  # 예: [unity], [unreal, ue5], [nextjs, react]
  markers: ["<파일 글롭>"]         # 0-A 감지 단서. 예: ["Packages/manifest.json", "ProjectSettings/"], ["*.uproject"]
source: profile                   # profile | derived (프로젝트 .claude/harness-stack.md 로 저장될 때 derived)
confidence:                       # derived 일 때만. 값: 확인됨(파일) | 사용자 입력 | 조사 | 추정
  build: 
  runtime: 
  test: 
  tools: 
  libraries: 
assets: assets/stacks/<id>/       # 선택. 프로필 전용 gates.json·hook·Agent 템플릿
---

# <표시 이름> 스택 프로필

## 1. 개요
- 프로젝트 유형: (게임 엔진 / 웹 프론트엔드 / 백엔드·API / CLI·라이브러리 / 모바일 / …)
- 언어 / 프레임워크·엔진 / 버전 확인 방법: (예: `dotnet --version`, `ProjectSettings/ProjectVersion.txt`, `package.json` engines)
- 한 줄 요약: 이 스택에서 하네스가 특히 지켜야 할 것

## 2. 프로젝트 구조 단서
- 코드 정규 위치: (예: `src/`, `Assets/Scripts/`, `Source/<Module>/`)
- 테스트 위치·네이밍: (예: `tests/`, `*.test.ts`, `Assets/Tests/`)
- 설정 파일: (매니페스트, 빌드 설정, 환경 파일)
- 0-A 에서 추가로 읽을 것: (예: 렌더 파이프라인 설정, 모듈 정의 파일)
- 엔진·패키지 소스 경로: (예: `Library/PackageCache/`, `node_modules/`, `.venv/`, `~/.cargo/registry/src/`, 엔진 설치 폴더의 소스) — 생성 하네스가 승인 전 읽지 않는 곳. `scope-guard.json`의 `sourcePaths`가 된다
- 큰 참조 문서와 색인: (수백 줄 이상 컨벤션·아키텍처 문서가 흔한 스택이면, 주제 → 절 색인을 두는 위치)

## 3. 빌드/컴파일 (Gate 1)
- 수단: command | mcp | manual
- 명령 또는 MCP 툴: 
- 성공/실패 판정: (exit code, failRegex 예 `error [A-Z]+\d+:`)
- 평균 소요 시간 / timeoutSec: 
- 전제(설치 도구): 

## 4. 런타임 시작과 로그 (Gate 2)
- 수단: command(runForSec) | mcp(Play/시작 툴) | manual
- 시작 방법: 
- 에러 로그 위치·패턴: (failRegex / ignoreRegex)
- 종료 방법: (프로세스 종료 / `always` step)

## 5. 자동 테스트 (Gate 3)
- 프레임워크: 
- 명령 또는 MCP 툴: 
- 결과 파싱: (passRegex / failRegex / detailRegex)
- 테스트 작성 규칙: (파일 위치, 네이밍, 최소 커버 범위)

## 6. 도구 연동
- 방식: MCP 서버 | CLI | 없음
- MCP: URL·전송(`.mcp.json`), 툴 탐색 방법(메타툴), 이 하네스가 쓰는 툴 목록(이름 / 용도)
- CLI: 빌드·실행·테스트 외에 자주 쓰는 명령
- tool-operator 위임 규칙(스택 고유): 
- 연동이 없을 때의 수동 체크리스트: 

## 7. 권장 3rd-party 라이브러리
사용자가 0-C 질문 6 에서 "추천 요청"을 고른 경우에만 적용. 최대 5개.

| 라이브러리 | 용도 | 추천 이유(한 줄) | 허용 범위 / 주의 |
| --- | --- | --- | --- |
|  |  |  |  |

금지·주의 라이브러리: 

## 8. 코딩 컨벤션 기본값 (참조 문서가 없을 때)
- 네이밍: 
- 파일·폴더 규칙: 
- 리뷰어 체크 항목(성능·안전): (예: 프레임 루프 내 할당, 블로킹 I/O, N+1)

## 9. Agent 이름 매핑
| 범용 | 이 스택 |
| --- | --- |
| architect |  |
| implementer |  |
| debugger | debugger |
| code-reviewer | code-reviewer |
| tool-operator |  |
| dev-orchestrator |  |

파일명·Task 담당자·`harness.config.json` 키를 모두 이 이름으로 맞춘다.

## 10. 스택 고유 승인 지점 / 위험 작업
- (예: 씬·프리팹·레벨 변경, 마이그레이션, 배포, 패키지 버전 변경)

## 11. gates.json 기본값
```json
{ "version": 1, "stack": "<id>", "gates": [ ] }
```
또는 `assets/stacks/<id>/gates.json` 참조.

## 12. 참조
- (공식 문서 URL — 버전 고정 금지, "현재 설치 버전 기준")
- 생성 하네스의 조사 범위 3단계(묻지 않고 쓰는 공식 문서)가 이 목록을 쓴다. Context7 라이브러리 id 가 있으면 함께 적는다.
