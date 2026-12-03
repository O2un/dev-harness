# Agent / Skill / Orchestrator 제작 사양

## 구성요소 정의

| 요소 | 담는 내용 | 위치 |
| --- | --- | --- |
| Agent | 역할, 책임, 입력, 출력, 도구 범위, 하지 말아야 할 일 | `.claude/agents/{name}.md` |
| Skill | 트리거, 절차, 출력 형식, 품질 기준, 예외 처리 | `.claude/skills/{name}/SKILL.md` |
| Orchestrator | 순서, 담당자, 중간 산출물, 검증, 실패 처리, 승인 조건 | `.claude/skills/dev-orchestrator/SKILL.md` (프로필이 `{stack}-dev-orchestrator`로 바꿀 수 있음) |

- Agent 파일에 절차 전체를 넣지 않는다(재사용 저하). 절차는 Skill 로 분리한다.
- Skill 에 역할·책임 정보를 넣지 않는다(책임 소재 불명). 역할은 Agent 로 분리한다.
- Orchestrator Skill 은 폴더명과 `name`이 `-orchestrator`로 끝나야 한다. 일반 Skill 은 이 접미사를 쓰지 않는다.

## 표준 역할과 이름 매핑

코어는 역할을 범용 이름으로 정의하고, 스택 프로필 §9 가 스택별 이름으로 바꾼다. 프로필이 없으면 범용 이름을 그대로 쓴다.

| 범용 Agent | 역할 | 프로필 이름 예 |
| --- | --- | --- |
| `architect` | 설계·구조·책임 분리·인터페이스 | `unity-architect`, `api-architect` |
| `implementer` | 코드 구현(해당 언어·프레임워크) | `gameplay-engineer`, `backend-engineer`, `frontend-engineer` |
| `debugger` | 에러 분석·원인 추적·패치 | `debugger` |
| `code-reviewer` | 리뷰·리팩토링·컨벤션·성능 | `code-reviewer` |
| `tool-operator` | 에디터/런타임/외부 도구에 MCP·CLI 로 명령, 테스트 실행·자산 작업 위임, 검증 요청 마커 생성 | `unity-ai-operator`, `unreal-operator`, `infra-operator` |
| `doc-writer` | PRD·설계 문서 초안. 도구는 Read/Write/Edit 뿐 (`scope-prd-templates.md`) | `doc-writer` |

`debugger`는 버그 수정 비중이 큰 프로젝트에서만 둔다. 없으면 게이트 실패는 implementer 가 hook 의 block reason 을 직접 받아 처리한다.

### 단일 Agent 호출

Agent 는 Orchestrator 를 거치지 않고 한 가지 일에 바로 호출될 수 있다. 그 Agent 의 Skill·도구가 필요한 일 하나(배치 판단, 리뷰, 에디터·런타임 조작)만 맡기고, 결과를 받아 현재 대화에서 이어 간다. 이때는 Team·Task·`artifacts/`를 만들지 않는다. 결정이 끝난 구현은 위임하지 않고 현재 대화에서 직접 한다. 위임하면 같은 파일을 두 번 읽게 되고 핸드오프에서 맥락이 빠진다.

이름을 바꿨으면 `.claude/agents/*.md` 파일명, Orchestrator 의 Task 담당자, `harness.config.json`의 키를 모두 같은 이름으로 맞춘다(`agent-router`가 `subagent_type`으로 비교한다).

## Agent 분리 기준

아래 중 2개 이상이 참일 때만 별도 Agent 로 분리한다.

| 기준 | 분리 | 미분리 |
| --- | --- | --- |
| 컨텍스트 경계 | 보는 자료가 다름(설계 결정 vs 버그 추적) | 같은 파일을 계속 이어서 봄 |
| 전문성 | 설계 / 구현 / 디버깅 / 리뷰로 다름 | 같은 코드를 나눠 쓰는 정도 |
| 입출력 독립성 | 설계안만 넘기면 구현 가능 | 중간 판단을 계속 공유해야 함 |
| 재사용성 | 반복 호출됨(리뷰 등) | 1회성 작은 단계 |
| 부재 위험 | 빠지면 빌드/안전 깨짐 | Orchestrator 체크리스트로 대체 가능 |

Agent Team 을 쓰는 경우에도 필요한 역할만 선택하며 보통 2-4개, 최대 5개(tool-operator 포함)로 제한한다. 결정이 끝난 작업에는 Agent Team 을 만들지 않는다. 도구 연동이 "없음"이면 tool-operator 를 빼고 Orchestrator 에 수동 체크리스트를 둔다.

## 실행 모드 선택

| 조건 | 단일 흐름 | Subagent | Agent Team |
| --- | --- | --- | --- |
| 설계 결정이 끝난 수정 (파일 수 무관) | 적합 | 과함 | 과함 |
| 특정 Agent 의 Skill·도구가 필요한 한 가지 일 | 단일 Agent 호출 | 과함 | 과함 |
| 독립 모듈 조사 후 결과 합침 | 가능 | 적합 | 과함 |
| 설계 결정이 구현 방향을 바꿈 | 부족 | 부족 | 적합 |
| 구현자-리뷰어 실시간 피드백 | 부족 | 제한적 | 적합 |
| 여러 모듈 병렬 구현 후 통합 | 순차만 | 주의 | 적합(파일 소유권 분리) |

판단 순서: 단일 흐름 → (컨텍스트 과대/독립 작업 많음) Subagent → (중간 상태 지속 동기화) Agent Team → 팀이면 동일 파일 동시 수정 금지(소유권 분리).

요청 문구나 파일 수가 아니라 남은 설계 결정·독립 책임·소유자와 수명·회귀 위험으로 판단한다. 질문·문서·설정·하네스 수정과 결정이 끝난 수정은 단일 흐름으로 시작하고, 조사 중 실제로 커진 것이 확인될 때만 올린다. 라우팅 문구는 `orchestrator-artifacts-template.md`의 CLAUDE.md 템플릿이 정본이다.

## Agent Team 최소 실행 계약

Agent Team 으로 간주하려면 Agent 정의 파일 외에 Orchestrator Skill 안에 아래가 모두 있어야 한다.

| 계약 | 내용 |
| --- | --- |
| 팀 구성 | `TeamCreate`로 팀원 Agent 지정 |
| 작업 등록 | `TaskCreate`로 단계별 작업·담당자·의존 관계·완료 기준 |
| 상태 관리 | `TaskUpdate` / `TaskGet`으로 지연·차단·완료·재할당 |
| 메시지 규칙 | `SendMessage`로 빌드 에러·설계 충돌·검토 의견 전달 대상 지정 |
| 파일 산출물 | 코드는 프로필의 정규 코드 위치, 문서는 `artifacts/` |
| 통합 절차 | Orchestrator 가 산출물을 읽어 충돌·누락 정리 |
| 정리 절차 | `TeamDelete` + 다음 실행용 기록 |

### 선택형 Agent 백엔드

Agent 별 실행 백엔드는 `.claude/harness.config.json`에서 정한다. 기본은 모두 `internal`이며, `external` Agent 호출은 `PreToolUse`의 `agent-router.*`가 거부하고 설정된 `reason`으로 외부 실행 절차를 안내한다. `command`는 선택 메타데이터일 뿐 hook 이 직접 실행하지 않는다. 설정이나 Agent 항목이 없으면 internal 로 취급한다.

## Orchestrator 실행 흐름

```
1. 진입 조건 확인 → 승인된 하위 PRD 면 빠른 경로, 결정이 끝난 작업이면 Orchestrator 를 종료하고 직접 처리
2. 재사용 게이트: 새 타입 전 같은 책임의 기존 타입 검색
3. 진입이 확정된 뒤에만 artifacts/ 확인 → 초기 실행 / 부분 재실행 / 새 실행 분기
4. 요청·스택·제약·승인 지점 → artifacts/00-input.md (승인된 PRD 가 있으면 그것을 입력으로 쓰고 만들지 않음)
5. TeamCreate: 필요한 Agent 팀원만, 2명부터 (한 구현자로 충분하면 Team 없음)
6. TaskCreate: 필요한 설계 / 구현 / 검증 / 리뷰 단계만 등록
7. 각 Task: 담당자 / 입력 파일 / 출력 위치(코드 정규 위치, 문서 artifacts/) / 의존 관계 / 완료 기준
8. 팀원: TaskUpdate 로 시작·차단·완료 갱신
9. Orchestrator: TaskGet 으로 지연·누락·의존 막힘 확인
10. 팀원: SendMessage 로 빌드 에러·설계 충돌·검토 의견 공유
11. tool-operator(있으면): 빌드·실행·자산 작업·테스트 실행 결과 → artifacts/, 준비 완료 시 validate-requested 마커 생성
    (없으면 Orchestrator 가 구현 단계 끝에 마커를 만들고, 수동 체크리스트를 둔다)
12. Orchestrator: 산출물 읽고 누락·충돌·승인 필요 지점 정리
13. 최종 결과(동작 코드 + 필요한 설계/검토 요약) 정리
14. artifacts/improvement-log.md 갱신
15. TeamDelete 로 정리
```

## Agent 파일 템플릿

```md
---
name: implementer
description: 호출 조건을 구체적으로. 예: {언어} 구현 코드 작성·수정이 필요할 때.
tools: Read, Grep, Glob, Edit, Write
skills:
  - {lang}-convention-guide
---

당신은 {역할 이름}입니다.

## 책임
- {이 Agent 가 맡는 일}

## 입력
- {이 역할에 꼭 필요한 것만: 설계안, 수정 대상 코드, 스택 프로필의 해당 절}

## 조사 범위
- `CLAUDE.md`의 "조사 범위" 절을 따른다. 여기에 사다리를 다시 적지 않는다.
- {역할별 추가 규칙만. 예: reviewer — 변경 파일·호출자·관련 테스트는 충분히 읽고 빌드·실행·수정은 하지 않는다 / tool-operator — 도구의 실제 출력(툴 목록·CLI help)을 문서보다 우선한다}
- 답이 나오면 멈춘다. 범위가 처음 생각보다 커졌으면 더 파기 전에 지금까지 확인한 것과 남은 질문을 보고한다.

## 출력
- {다음 단계가 바로 쓸 산출물 형식. 코드는 프로필의 정규 위치}

## 작업 방식
1. 목적과 산출물 확인
2. 설계안과 수정 대상 코드 읽기. 설계안이 없으면 같은 폴더의 기존 파일 1개로 패턴을 맞춘다. 컨벤션은 Skill 요약으로 충분하면 원문을 열지 않는다
3. 새 타입을 만들기 전 재사용 게이트(같은 책임의 기존 타입 검색)
4. 컨벤션과 허용 라이브러리 범위 안에서 작성
5. 빌드 확인은 되묻지 않고 실행한다(tool-operator 가 있으면 요청, 없으면 gates.json 명령 직접 실행). 요청받지 않은 테스트는 새로 쓰지 않는다

## 팀 통신 프로토콜
- 메시지 수신: {누구에게 어떤 요청을 받는가}
- 메시지 발신: {빌드 에러·설계 질문을 누구에게}
- Task 처리: 공유 목록에서 {어떤 Task}를 맡는다
- 파일 산출물: 코드는 정규 위치, 작업 노트는 artifacts/{phase}-{role}.md
- 차단 조건: {언제 멈추고 확인하는가}

## 하지 말아야 할 일
- 역할 밖 결정을 확정하지 않는다
- 승인되지 않은 새 의존성을 추가하지 않는다
- 검증 없이 되돌리기 어려운 자산을 직접 바꾸지 않는다 (tool-operator 경유 + 사람 승인)
- 묻지 않고 엔진·패키지 소스를 읽지 않는다 (`scope-guard`가 막는다)
```

Agent 파일은 짧게 유지한다. 같은 규칙을 여러 Agent 에 복사하지 말고, 공통 규칙은 `CLAUDE.md` 한 곳에 두고 Agent 에는 역할 고유 규칙만 쓴다.

## 팀 패턴

| 패턴 | 적용 조건 | 구성 방식 |
| --- | --- | --- |
| Pipeline | 설계 → 구현 → 검증 → 리뷰 순서 고정 | 각 단계 산출물·완료 기준을 Task 로 |
| Producer-Reviewer | 구현자/리뷰어 분리 | 빌드 에러·컨벤션 위반을 메시지로 왕복 |
| Fan-out/Fan-in | 여러 모듈 병렬 후 통합 | 모듈별 Task 분리 + 파일 소유권 분리 |
| Supervisor | 작업마다 담당 변동(신규/버그/리팩토링) | Orchestrator 가 Task 상태 보고 재배정 |

## 팀 크기

| 작업 규모 | 팀원 수 |
| --- | --- |
| 결정이 끝난 수정 / 작은 기능 | Agent Team 없음, 직접 처리 또는 단일 Agent 호출 |
| 설계·검증 분리가 필요한 기능 | 2-3명 |
| 소규모 팀 / 시스템 구현 | 3-5명 |

동일 코드를 전원이 계속 읽어야 하면 팀원을 늘리지 말고 Phase 를 분할한다.

## 에러 처리

| 상황 | 처리 |
| --- | --- |
| 빌드/테스트 실패 | 에러가 파일을 지목하면 그 파일부터 바로 수정. 원인이 불분명하면 debugger(없으면 implementer)가 분석 → 수정 → 실패한 게이트부터 재검증 |
| 팀원 멈춤 | TaskGet 확인 → SendMessage 로 원인 확인 → 1회 재시도 |
| 설계-구현 충돌 | 한쪽을 지우지 않고 근거 남긴 뒤 Orchestrator 판단 |
| 입력 부족 | 추측 금지, 질문 목록 작성 후 멈춤 |
| 되돌리기 어려운 작업 | 사람 승인 전 생성·삭제·대규모 변경 완료 금지 |

## 금지 구조

- Agent 파일만 여러 개 만들고 `TeamCreate` 흐름이 없는 구조
- 코드를 `artifacts/`에만 두고 정규 위치에 두지 않는 구조
- 빌드·테스트 검증 없이 완료 처리하는 구조
- 결정이 끝난 작은 작업을 Orchestrator·Team 으로 보내는 구조
- 공통 규칙(조사 범위 등)을 Agent·Skill 마다 복사해 둔 구조
- tool-operator 가 사람 승인 없이 되돌리기 어려운 자산을 변경하는 구조
- 프로필 §9 매핑과 다른 이름으로 Agent 파일·Task 담당자·harness.config.json 이 어긋난 구조
