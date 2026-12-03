# Orchestrator 와 산출물 템플릿

이 문서는 실제 `.claude` 파일이나 하네스 청사진을 작성할 때 사용한다. Orchestrator 는 일을 직접 다 하는 존재가 아니라, 역할을 나누고 산출물을 이어받고 검증·승인 지점을 관리하는 입구다. `{...}`는 채워 넣는 자리다. Agent 이름은 프로필 §9 매핑을 따른다(없으면 범용 이름).

## 하네스 청사진 템플릿

```md
## 하네스 청사진: {프로젝트/작업 이름}

### 목표
- 이 하네스가 돕는 일:
- 최종 산출물: (동작하는 코드 / 설계 문서 / 버그 패치 / 실행 가능한 빌드 등)
- 작업 성격: (신규/기능추가/버그/리팩토링)
- 참조 문서: (경로 또는 없음)

### 기술 스택과 프로필
| 항목 | 값 | 출처·신뢰도 |
| --- | --- | --- |
| 프로젝트 유형 | {게임 엔진 / 웹 / 백엔드 / CLI …} | 사용자 입력 |
| 언어 / 프레임워크 / 버전 | {예: C# / Unity 6000.x} | 확인됨(파일) / 사용자 입력 |
| 도구 연동 | {MCP 서버 (URL) / CLI / 없음} | 사용자 입력 |
| 테스트 프레임워크 | {예: NUnit} | 확인됨(파일) / 추정 |
| 3rd-party 라이브러리 | {정해짐: … / 추천 요청 → 아래 표 / 새 의존성 금지} | 사용자 입력 |
| 스택 프로필 | 프로필 사용: {display_name} / **초안** (아래 절) | - |

### 스택 프로필 초안 (프로필이 없을 때만)
`references/stacks/_template.md` §1~§12 요약. 필드마다 `확인됨(파일) / 사용자 입력 / 조사 / 추정` 표기. 승인되면 `.claude/harness-stack.md`로 저장.

### 권장 라이브러리 (사용자가 "추천 요청"일 때만, 최대 5개)
| 라이브러리 | 용도 | 이유 | 채택 여부(사용자) |
| --- | --- | --- | --- |

### 하네스 7요소
| 요소 | 이번 하네스에서의 내용 |
| --- | --- |
| 목표 |  |
| 컨텍스트 | (폴더 구조, 네이밍, 기존 모듈, 스택 프로필) |
| 도구 | (Read/Edit / CLI / MCP) |
| 중간 산출물 |  |
| 검증 | (빌드 / 런타임 로그 / 테스트 / 사용자) |
| 권한과 승인 | (의존성 추가, 자산·스키마 변경 승인 지점) |
| 기록과 개선 |  |

### 사람의 작업 절차
1.
2.

### 실행 모드와 팀 패턴
- 실행 모드: 단일 흐름 | Subagent | Agent Team
- 패턴: Pipeline | Producer-Reviewer | Fan-out/Fan-in | Supervisor
- 선택 이유:

### Agent 역할표
| Agent | 맡는 일 | 분리 이유 | 입력 | 출력 | 하지 말아야 할 일 |
| --- | --- | --- | --- | --- | --- |

### Skill 목록
| Skill | 사용 Agent | 절차 요약 | 품질 기준 |
| --- | --- | --- | --- |

### Orchestrator 흐름
- 이름: `{dev-orchestrator 또는 프로필 §9 의 이름}`
- 위치: `.claude/skills/{이름}/SKILL.md`
- 사람 승인 지점:

### 산출물 계약
| 단계 | 위치 | 만드는 역할 | 다음에 읽는 역할 |
| --- | --- | --- | --- |
| 입력 정리 | `artifacts/00-input.md` | Orchestrator | 모든 역할 |
| 설계 | `artifacts/01-design.md` | architect | implementer |
| 구현 | `{코드 정규 위치}/...` | implementer | code-reviewer, tool-operator |
| 검증 | `artifacts/02-validation.md` | harness-validate hook (+ tool-operator) | Orchestrator |
| 리뷰 | `artifacts/03-review.md` | code-reviewer | Orchestrator |
| 사용자 피드백 | `artifacts/04-user-feedback.md` | 사용자(viewer submit) | Orchestrator |
| 개선 기록 | `artifacts/improvement-log.md` | Orchestrator | 다음 실행 Phase 0-A |
| 체인 로그 | `artifacts/chain-log.md` | Orchestrator(실행 끝에 improvement-log 축약본 누적) | 필요 시 과거 내역 참조 |
| 스택 프로필 | `.claude/harness-stack.md` | 스킬(Phase 7, 초안일 때) | 다음 실행 Phase 0-A |
| 게이트 설정 | `.claude/hooks/gates.json` | 스킬(Phase 7) | harness-validate hook |
| 결과 확인 뷰어 | `.claude/hooks/` (스킬 assets 에서 복사) | Stop hook | 사람 |

### 검증 (4단계 게이트)
| 단계 | type | 방법 | 통과 기준 |
| --- | --- | --- | --- |
| 1. 빌드/컴파일 | command / mcp / manual | {명령 또는 툴} |  |
| 2. 런타임 시작·로그 | command / mcp / manual | {명령 또는 툴} |  |
| 3. 자동 테스트 | command / mcp / manual | {명령 또는 툴} |  |
| 4. 사용자 확인 | - | hooks 뷰어 제출 → `artifacts/04-user-feedback.md` |  |

### gates.json 초안
```json
{ "version": 1, "stack": "{id}", "gates": [ {...}, {...}, {...} ] }
```

### Phase 8 뷰어 연결
- **hooks·viewer 를 새로 만들지 않는다.** 스킬의 `assets/`에서 복사한다. `gates.json`만 위 초안으로 작성한다.
- `assets/hooks/*` → `.claude/hooks/` (`harness-validate.*` + 런처 + 선택형 Agent 라우터 + `viewer/`)
- OS 에 맞는 settings 의 `hooks.Stop`을 병합 (`harness-validate.*` → `open-viewer.*`, validate 에 `timeout: 900`). 선택형 라우팅은 `hooks.PreToolUse`와 `harness.config.json`도 병합(Agent 이름을 프로필 매핑으로)
- Stop hook 이 Node(Express) 서버를 띄우고 viewer 를 브라우저로 연다 (Node.js 필요)
```

## Agent 템플릿

`references/agent-team-design.md`의 Agent 파일 템플릿을 따른다.

## Skill 템플릿

```md
---
name: {skill-name}
description: {트리거와 제외 조건이 분명한 한 문단}
---

# {Skill Name}

## 역할
이 Skill 이 맡는 반복 업무.

## 사용 조건
- 사용해야 하는 경우
- 사용하지 말아야 하는 경우

## 입력
- 먼저 읽을 파일 / 확인할 정보 (`.claude/harness-stack.md`, 참조 문서, 기존 코드)

## 절차
1. ...

## 출력
- 저장 위치 / 파일명 / 형식 (코드는 정규 위치, 문서는 artifacts/)

## 품질 기준
- 통과 기준 / 사람 승인 조건 / 실패 시 처리
```

### 컨벤션 가이드 Skill 의 라이브러리 범위 표 (Phase 5)

`{lang}-convention-guide`에는 허용 라이브러리를 **용도·허용 API 범위·금지 패턴**으로 명시한다. 참조 문서가 있으면 그 내용을 그대로, 없으면 0-C 질문 6 에서 승인된 목록으로 채운다.

```md
## 허용 라이브러리
| 라이브러리 | 용도 | 허용 범위 | 금지 |
| --- | --- | --- | --- |
| {예: DI 컨테이너} | 싱글톤 매니저 등록·주입 | 등록·주입 API 만 | 비즈니스 로직에서 컨테이너 직접 조회 |
| {예: 비동기 라이브러리} | I/O, 지연 | 기본 await/Delay | 스레드·다른 비동기 모델과 혼용 |

새 의존성 추가는 사람 승인 지점이다. 위 표에 없는 라이브러리는 쓰지 않는다.
```

## Orchestrator Skill 템플릿

```md
---
name: dev-orchestrator
description: 새 모듈·시스템 구축, 여러 모듈·레이어를 가로지르는 변경, 다수 파일 신설, 되돌리기 어려운 자산·스키마 작업처럼 설계와 단계별 승인이 필요한 큰 개발 작업에서 사용한다. 기존 구조 안의 1~2개 파일 국소 버그 수정·리팩토링·부분 기능 추가, 질문·문서·설정·하네스 수정에는 사용하지 않는다.
---

# Dev Orchestrator

## 역할
설계 → 구현 → 검증 → 리뷰 흐름을 묶고, 산출물을 이어받고, 빌드·테스트 검증과 사람 승인을 관리한다.

## 스택
`.claude/harness-stack.md`(또는 프로필 {id})를 먼저 읽는다. 코드 정규 위치, 빌드·테스트 명령, 승인 지점은 그 문서를 따른다.

## 진입 조건
- 새 독립 모듈 구축, 여러 모듈/레이어 변경, 다수 파일 신설, 되돌리기 어려운 자산·스키마 변경, 사용자가 전체 파이프라인을 명시적으로 요청한 경우에 진입한다.
- "버그 수정", "리팩토링", "기능 추가"라는 문구만으로 진입하지 않는다.
- 조사 결과 기존 구조 안의 1~2개 파일 국소 수정이면 전체 파이프라인을 만들지 않고 직접 처리로 되돌린다.

## 실행 모드 확인
1. 현재 요청을 진입 조건과 먼저 대조한다. 국소 작업이면 `artifacts/`를 광범위하게 탐색하지 않고 종료해 직접 처리한다.
2. 전체 오케스트레이션 대상일 때만 `artifacts/`를 확인해 초기 실행 / 부분 재실행 / 새 실행을 정한다.
3. "다시"는 필요한 단계만 재실행하고, "이전 설계 기반"은 기존 설계를 재사용한다.

## 진행
1. 요청·스택·제약을 `artifacts/00-input.md`에 저장
2. (Team 모드) `TeamCreate`로 필요한 역할만 구성
3. `TaskCreate`로 필요한 설계/구현/검증/리뷰만 등록
4. 새 구조나 모듈 경계 설계가 필요할 때만 architect 설계 → `artifacts/01-design.md`
5. implementer 구현 → `{코드 정규 위치}`
6. 검증 준비가 끝나면 tool-operator(없으면 Orchestrator)가 `artifacts/.viewer-state/validate-requested` 생성 → 다음 Stop 에서 `harness-validate.*`가 `gates.json`의 1~3단계 실행 → `artifacts/02-validation.md`
   1. 빌드/컴파일 (Gate 1)
   2. 런타임 시작·로그 (Gate 2)
   3. 자동 테스트 (Gate 3)
   4. 사용자 확인 (뷰어 제출 → `artifacts/04-user-feedback.md`)
   막히면 다음으로 넘어가지 않고 즉시 보고 → debugger → 수정 → 실패한 단계부터 재검증. `🔧` 단계는 수동 체크리스트로 사람이 확인.
7. 여러 모듈 영향 또는 회귀 위험이 클 때만 code-reviewer 리뷰(설계↔구현 매칭 포함) → `artifacts/03-review.md`
8. 사람 승인 지점: 새 모듈 배치 위치가 미확정인 경우, 새 의존성 추가, 되돌리기 어려운 자산·스키마 변경, 대규모 리팩토링, {프로필 §10}
9. 개선 기록 갱신, `TeamDelete`
10. Phase 8: hooks 가 `artifacts/` 결과·후속조치를 viewer 로 표시
11. 마무리: `artifacts/improvement-log.md`를 다음 실행 기준으로 덮어쓰고, `artifacts/chain-log.md`에는 improvement-log 축약본만 누적(덮어쓰지 않음)

## 실패 처리
- 빌드/런타임/테스트 실패 → 해당 단계에서 멈추고 보고 → debugger 분석 → 수정 → 같은 단계 재검증
- 입력 부족 → 질문 목록 작성, 멈춤
- 도구(MCP/CLI) 연결 실패 → 해당 게이트는 수동 체크리스트로 전환, 하네스를 거짓 통과시키지 않음
```

## CLAUDE.md 포인터 템플릿

```md
# {프로젝트명}

## 이 프로젝트의 하네스
이 프로젝트는 dev-harness 로 생성한 개발 하네스를 사용합니다. 스택: **{언어 / 프레임워크}** (`.claude/harness-stack.md`).

## 자연어 라우팅
요청을 아래 3단계로 먼저 분류합니다. 애매하면 더 가벼운 단계에서 시작하고, 조사 중 범위가 커진 것이 확인될 때만 상위 단계로 전환합니다.

1. **직접 처리**
   - 질문·설명·코드 리뷰·문서·설정·하네스 수정
   - 기존 구조 안에서 끝나는 단일 파일의 국소 수정
   - Agent Team, 설계 문서, `artifacts/` 파이프라인을 사용하지 않음
2. **경량 개발**
   - 기존 기능의 작은 버그 수정·리팩토링·부분 기능 추가
   - 대체로 1~2개 코드 파일에 한정되고 새 모듈·공개 인터페이스·자산/스키마 변경이 없는 작업
   - 현재 대화에서 바로 구현하고 영향 범위에 맞는 검사·빌드·관련 테스트만 수행
3. **전체 오케스트레이션**
   - 새 모듈·시스템, 여러 모듈/레이어 변경, 다수 파일 신설, 되돌리기 어려운 자산·스키마 작업, 설계 결정과 단계별 승인이 필요한 작업
   - 이 경우에만 `{dev-orchestrator}` Skill 사용

"버그 고쳐줘", "리팩토링해줘", "기능 추가해줘" 같은 표현만으로 전체 오케스트레이션을 선택하지 않습니다. 실제 변경 범위와 위험도를 기준으로 판단합니다.

## 프로젝트 규칙 (스택: {id})
- 코드 위치: `{정규 위치}`
- 테스트 위치·프레임워크: `{위치}` / {프레임워크}
- 빌드·테스트 명령: `{빌드}` / `{테스트}` (`.claude/hooks/gates.json`과 일치)
- 네이밍·컨벤션: `.claude/skills/{lang}-convention-guide`
- 허용 라이브러리: {목록}. 새 의존성 추가는 사람 승인 후
- 되돌리기 어려운 변경({자산/스키마/배포})은 사람 승인 후 tool-operator 가 수행

## 주요 위치
- Agent: `.claude/agents/`
- Skill: `.claude/skills/`
- 스택 프로필: `.claude/harness-stack.md`
- 검증 hooks·게이트 설정: `.claude/hooks/`, `.claude/hooks/gates.json`
- 설계·검토·기록: `artifacts/`

## 변경 이력
- (날짜) 초기 하네스 구성
```
