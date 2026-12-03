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

Agent Team 을 쓰는 경우에도 필요한 역할만 선택하며 보통 2-4개, 최대 5개(tool-operator 포함)로 제한한다. 국소 작업에는 Agent Team 을 만들지 않는다. 도구 연동이 "없음"이면 tool-operator 를 빼고 Orchestrator 에 수동 체크리스트를 둔다.

## 실행 모드 선택

| 조건 | 단일 흐름 | Subagent | Agent Team |
| --- | --- | --- | --- |
| 파일 1개 / 버그 1개 | 적합 | 과함 | 과함 |
| 독립 모듈 조사 후 결과 합침 | 가능 | 적합 | 과함 |
| 설계 결정이 구현 방향을 바꿈 | 부족 | 부족 | 적합 |
| 구현자-리뷰어 실시간 피드백 | 부족 | 제한적 | 적합 |
| 여러 모듈 병렬 구현 후 통합 | 순차만 | 주의 | 적합(파일 소유권 분리) |

판단 순서: 단일 흐름 → (컨텍스트 과대/독립 작업 많음) Subagent → (중간 상태 지속 동기화) Agent Team → 팀이면 동일 파일 동시 수정 금지(소유권 분리).

요청 문구가 아니라 실제 변경 범위로 판단한다. 질문·문서·설정·하네스 수정과 기존 구조 안의 1~2개 파일 국소 수정은 단일 흐름으로 시작하고, 조사 중 범위가 커질 때만 상향한다.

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
1. 진입 조건 확인 → 국소 작업이면 Orchestrator 를 종료하고 단일 흐름으로 직접 처리
2. 전체 오케스트레이션 대상일 때만 artifacts/ 확인 → 초기 실행 / 부분 재실행 / 새 실행 분기
3. 요청·스택·제약·승인 지점 → artifacts/00-input.md
4. TeamCreate: 필요한 Agent 팀원만 구성
5. TaskCreate: 필요한 설계 / 구현 / 검증 / 리뷰 단계만 등록
6. 각 Task: 담당자 / 입력 파일 / 출력 위치(코드 정규 위치, 문서 artifacts/) / 의존 관계 / 완료 기준
7. 팀원: TaskUpdate 로 시작·차단·완료 갱신
8. Orchestrator: TaskGet 으로 지연·누락·의존 막힘 확인
9. 팀원: SendMessage 로 빌드 에러·설계 충돌·검토 의견 공유
10. tool-operator(있으면): 빌드·실행·자산 작업·테스트 실행 결과 → artifacts/, 준비 완료 시 validate-requested 마커 생성
    (없으면 Orchestrator 가 구현 단계 끝에 마커를 만들고, 수동 체크리스트를 둔다)
11. Orchestrator: 산출물 읽고 누락·충돌·승인 필요 지점 정리
12. 최종 결과(동작 코드 + 필요한 설계/검토 요약) 정리
13. artifacts/improvement-log.md 갱신
14. TeamDelete 로 정리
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
- {받아야 할 자료: 설계안, 기존 코드, 컨벤션, 스택 프로필(.claude/harness-stack.md)}

## 출력
- {다음 단계가 바로 쓸 산출물 형식. 코드는 프로필의 정규 위치}

## 작업 방식
1. 목적과 산출물 확인
2. 설계안·기존 코드·컨벤션 읽기
3. 컨벤션과 허용 라이브러리 범위 안에서 작성
4. 빌드·테스트 가능 여부를 tool-operator(없으면 gates.json 명령 직접 실행)로 확인 요청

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
```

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
| 국소 수정 / 작은 기능 | Agent Team 없음, 단일 흐름 우선 |
| 설계·검증 분리가 필요한 기능 | 2-3명 |
| 소규모 팀 / 시스템 구현 | 3-5명 |

동일 코드를 전원이 계속 읽어야 하면 팀원을 늘리지 말고 Phase 를 분할한다.

## 에러 처리

| 상황 | 처리 |
| --- | --- |
| 빌드/테스트 실패 | debugger 에 SendMessage → 원인 분석 → implementer 수정 → 실패한 게이트부터 재검증 |
| 팀원 멈춤 | TaskGet 확인 → SendMessage 로 원인 확인 → 1회 재시도 |
| 설계-구현 충돌 | 한쪽을 지우지 않고 근거 남긴 뒤 Orchestrator 판단 |
| 입력 부족 | 추측 금지, 질문 목록 작성 후 멈춤 |
| 되돌리기 어려운 작업 | 사람 승인 전 생성·삭제·대규모 변경 완료 금지 |

## 금지 구조

- Agent 파일만 여러 개 만들고 `TeamCreate` 흐름이 없는 구조
- 코드를 `artifacts/`에만 두고 정규 위치에 두지 않는 구조
- 빌드·테스트 검증 없이 완료 처리하는 구조
- tool-operator 가 사람 승인 없이 되돌리기 어려운 자산을 변경하는 구조
- 프로필 §9 매핑과 다른 이름으로 Agent 파일·Task 담당자·harness.config.json 이 어긋난 구조
