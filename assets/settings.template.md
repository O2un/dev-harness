# Claude Code hook settings 병합 안내

이 파일은 Claude Code가 읽는 설정 파일이 아니다. OS에 맞는 `settings.windows.json` / `settings.macos.json`의 내용을 공유 프로젝트 설정 `.claude/settings.json`에 병합해서 쓴다. 개인 환경에만 적용할 때는 `.claude/settings.local.json`을 쓴다.

## 등록되는 hook

| 이벤트 | 순서 | 스크립트 | 역할 |
| --- | --- | --- | --- |
| `Stop` | 1 | `harness-validate.ps1` / `.sh` | `validate-requested` 마커가 있을 때만 `gates.json`의 Gate 1~3 실행, `02-validation.md` 기록, 실패 시 Stop 차단 |
| `Stop` | 2 | `open-viewer.ps1` / `.sh` | `validation-done` 마커를 소비한 경우에만 Node 뷰어 서버와 브라우저 오픈 |
| `PreToolUse` (`Read\|Grep\|Glob\|WebSearch\|WebFetch\|Bash\|PowerShell\|Task\|Agent\|.*context7.*`) | - | `scope-guard.ps1` / `.sh` | 문서 모드(`.claude/.doc-scope.json`)의 미승인 조사 채널과, 승인 전 엔진·패키지 소스(`scope-guard.json`의 `sourcePaths`) 접근을 거부 |
| `PreToolUse` (`Task\|Agent`) | - | `agent-router.ps1` / `.sh` | 선택형. `harness.config.json`에서 `external`로 지정된 Agent 호출을 거부 |

`Stop`에는 반드시 **harness-validate → open-viewer** 순서로 등록한다. `clear-artifacts.*`는 수동 정리 도구이므로 hook에 등록하지 않는다.

## `timeout` 필드

Claude Code hook 의 기본 제한 시간은 60초다. 빌드·테스트는 그보다 오래 걸릴 수 있으므로 validate 항목에 `"timeout": 900`(초)을 둔다. `gates.json`의 게이트별 `timeoutSec` 합이 이 값보다 작아야 한다. 제한 시간을 넘기면 hook 이 강제 종료되어 `02-validation.md`와 차단 JSON 이 기록되지 않는다.

## 병합 규칙

- 기존 `settings.json`이 있으면 덮어쓰지 않고 `hooks.Stop` 배열과 `hooks.PreToolUse`의 `scope-guard` 항목, (선택형) `agent-router` 항목만 추가한다.
- 기존 `.claude/harness.config.json`도 덮어쓰지 않는다. 없을 때만 `assets/harness.config.json`을 복사한다.
- Windows/macOS 사용자가 섞인 팀이면 실제 `settings.json` 하나를 강제하지 말고 샘플(`settings.*.json`)만 커밋하고 각자 `settings.local.json`에 병합하는 방식을 권장한다.
- macOS/Linux 는 복사 후 `chmod +x .claude/hooks/*.sh .claude/hooks/*.command`.

## Windows 변형

`settings.windows.json`은 `powershell -File` 직접 호출을 쓴다. 로그 파일을 남기는 래퍼가 필요하면 뷰어 항목만 `cmd.exe /c .claude\hooks\open-viewer.cmd` 로 바꿀 수 있다(검증 항목은 PowerShell 직접 호출 유지).

## 선택형 Agent 백엔드 라우팅

같은 OS용 샘플의 `hooks.PreToolUse`를 병합하고 `assets/harness.config.json`을 `.claude/harness.config.json`으로 복사한다. 기본값은 모든 Agent 가 `internal`이다. 프로필이 Agent 이름을 바꿨다면(예: `tool-operator` → `unity-ai-operator`) 설정 파일의 키도 실제 `.claude/agents/*.md` 파일명과 맞춘다. macOS/Linux 의 `agent-router.sh`에는 `jq`가 필요하다.
