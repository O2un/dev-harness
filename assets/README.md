# assets — Phase 8 자산 (복사해서 사용)

이 폴더의 파일들은 **이미 완성된 자산**이다. 스킬은 스크립트와 뷰어를 새로 만들지 않고, Phase 8에서 프로젝트의 `.claude/`로 복사·연결만 한다. 스킬이 **프로젝트에 맞게 직접 작성하는 것은 `gates.json`과 `scope-guard.json` 두 개**다. 앞은 스택 프로필(또는 초안)의 빌드·런타임·테스트 명령을, 뒤는 엔진·패키지 소스 경로를 채운다.

뷰어 서버는 Node.js(Express) 기반이다. Node.js 가 설치돼 있어야 자동 오픈이 동작한다.

## 구성

```
assets/
  hooks/
    harness-validate.ps1   Windows   Gate 1~3 자동 검증 Stop hook (gates.json 기반)
    harness-validate.sh    macOS/Linux Gate 1~3 자동 검증 Stop hook (python3 필요)
    gates.json             게이트 설정 기본 템플릿 (3개 모두 manual). 스킬이 프로젝트에 맞게 다시 작성
    open-viewer.ps1 / .cmd Windows 뷰어 런처 / 로그 래퍼
    open-viewer.sh / .command  macOS/Linux 뷰어 런처 / Finder 더블클릭 런처
    agent-router.ps1 / .sh 선택형 Agent 백엔드 라우터 (PreToolUse)
    scope-guard.ps1 / .sh  조사 범위 경계 (PreToolUse): 문서 모드 조사 채널, 승인 전 엔진·패키지 소스 접근 차단
    scope-guard.json       엔진·패키지 소스 경로 템플릿 (비어 있음). 스킬이 프로젝트에 맞게 다시 작성
    clear-artifacts.ps1 / .sh  artifacts 수동 정리 도구 (hook 에 등록하지 않음)
    viewer/
      server.js            로컬 Express 서버 (artifacts 서빙 + 피드백 저장 + SSE)
      package.json         의존성(express, chokidar)
      viewer.html          결과 확인 화면 (게이트 카드, 산출물, 4단계 피드백 폼)
  gates-examples/          스택별 gates.json 예시 (dotnet, cargo, node, MCP 에디터)
  settings.windows.json    Stop/PreToolUse hook 등록용 settings (Windows)
  settings.macos.json      Stop/PreToolUse hook 등록용 settings (macOS/Linux)
  settings.template.md     settings 병합 안내, timeout 설명
  harness.config.json      모든 표준 Agent 가 internal 인 기본 라우팅 설정
  HOOK-README.md           hook 동작·gates.json 스키마·환경변수·로그 상세
  artifacts-example/       예제 산출물 (Node.js API 엔드포인트 추가 시나리오)
```

## 복사·연결 (Phase 8)

대상 프로젝트 루트에서 `assets/hooks`를 `.claude/hooks`로 복사하고, OS 에 맞는 settings 를 병합한다. `<스킬경로>`는 스킬이 설치된 위치다(예: `~/.claude/skills/dev-harness` 또는 프로젝트의 `.claude/skills/dev-harness`).

Windows
```powershell
New-Item -ItemType Directory -Force .claude\hooks | Out-Null
Copy-Item -Recurse -Force <스킬경로>\assets\hooks\* .claude\hooks\
# 기존 settings 가 없는 단일 OS 프로젝트일 때
Copy-Item <스킬경로>\assets\settings.windows.json .claude\settings.json
# Agent 백엔드 기본 설정 (기존 파일이 없을 때만)
Copy-Item <스킬경로>\assets\harness.config.json .claude\harness.config.json
```

macOS / Linux
```bash
mkdir -p .claude/hooks
cp -R <스킬경로>/assets/hooks/* .claude/hooks/
chmod +x .claude/hooks/*.sh .claude/hooks/*.command
cp <스킬경로>/assets/settings.macos.json .claude/settings.json
cp <스킬경로>/assets/harness.config.json .claude/harness.config.json
```

복사 뒤 스킬이 `.claude/hooks/gates.json`을 **프로젝트에 맞게 다시 작성**한다(프로필 §3~5 또는 초안의 명령). `.claude/hooks/scope-guard.json`의 `sourcePaths`도 프로필 §2 의 엔진·패키지 소스 경로로 채운다. 자동화 수단이 확인되지 않은 게이트는 `manual`로 남긴다. 프로필이 Agent 이름을 바꿨으면 `.claude/harness.config.json`의 키도 실제 Agent 파일명으로 맞춘다.

> 공유 하네스 hook 은 추적되는 `.claude/settings.json`에 병합한다. 개인 환경에만 적용할 때는 `.claude/settings.local.json`. 기존 settings 는 덮어쓰지 말고 `hooks.Stop`과 선택형 `hooks.PreToolUse`만 병합하며, 기존 `harness.config.json`도 덮어쓰지 않는다. 상세는 `settings.template.md`.

## 동작 흐름

1. tool-operator(없으면 Orchestrator) 또는 사람이 검증 준비 완료 시 `artifacts/.viewer-state/validate-requested`를 만든다.
2. Claude Code 가 응답을 마치면 Stop hook 이 실행되고, **`harness-validate.*`가 요청 마커를 소비한 경우에만** `gates.json`의 Gate 1~3 을 순서대로 실행한다. 마커가 없으면 즉시 종료한다.
   - 게이트 실패 시 `{"decision":"block","reason":...}`을 출력해 Claude Stop 을 막고(수정 루프), 게이트 표에 `❌`를 남긴다. 재시도 상한은 `VALIDATE_MAX_RETRIES`(기본 2).
   - `manual` 게이트, MCP 미연결, 명령 없음, gates.json 부재는 막지 않고 `🔧 수동 검증 필요`로 기록한다.
3. 결과를 `artifacts/02-validation.md`에 기록하면 `.claude/hooks/.viewer-state/validation-done`을 만들고, 이어지는 뷰어 런처가 이 마커를 소비한 경우에만 Node 서버를 띄운다.
4. 같은 서버가 이미 떠 있으면 재사용하고 브라우저만 연다. 포트 충돌·헬스체크 실패 시 이전 node 프로세스를 정리하고 새로 띄운다.
5. 뷰어는 `artifacts/`를 읽어 게이트 상태·산출물·개선 기록을 표시한다. 🔧 단계가 있으면 안내문과 함께 4단계 입력을 활성화한다.
6. 4단계 사용자 피드백을 submit 하면 서버가 `artifacts/04-user-feedback.md`로 저장한다.

검증 요청이 없는 일반 Stop 에서는 검증·뷰어가 모두 즉시 스킵된다.

## 선택형 Agent 백엔드 라우팅

`harness.config.json`의 기본값은 모든 Agent 가 `internal`이다. 특정 Agent 를 `external`로 바꾸면 `PreToolUse`의 `agent-router.*`가 내부 Agent 호출을 거부하고 해당 Agent 의 `reason`을 반환한다(예: 리뷰를 외부 도구에 맡기는 경우). `command`는 외부 실행 방법을 기록하는 선택 메타데이터이며 라우터가 직접 실행하지 않는다. 설정 파일이 없거나 Agent 항목이 없으면 internal 로 통과한다.

## 전제

- **Node.js** (뷰어). 미설치 시 자동 오픈이 동작하지 않는다.
- Windows: PowerShell 5.1+. macOS/Linux: `python3`(검증 hook, scope-guard), `jq`(선택형 라우터만).
- 게이트 명령 자체의 도구(dotnet, npm, cargo, 엔진 CLI, MCP 서버 등)는 프로젝트 환경에 있어야 한다. 없으면 해당 게이트는 `🔧`로 기록된다.
- 서버는 `127.0.0.1`에서만 동작하며 artifacts 디렉터리만 읽고, `04-user-feedback.md`만 쓴다.
