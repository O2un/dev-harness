# 개선 기록

## 2026-06-17 POST /users 1차 작업

### 무엇이 아쉬웠나
1. 3단계 자동 테스트에서 빈 이름 케이스가 500 으로 떨어져 1차 실패.
2. 4단계 사용자 검증에서 중복 이메일이 500 으로 응답 (판정: 수정 필요).

### 원인
1. 설계 문서에 "trim 후 재검사"가 명시돼 있었으나 구현에서 누락. 리뷰 전 설계↔구현 매칭 체크가 없었다.
2. 중복 이메일 처리는 00-input 의 "확인 필요"에 보류로 남긴 채 구현 범위에서 빠졌고, prisma unique 예외 매핑이 없었다.

### 반영
1. (즉시) `userService.create`에 trim 후 빈 이름 거부 추가 완료.
2. (다음 작업) prisma unique 예외 → `AppError(409, "DUPLICATE_EMAIL")` 매핑 추가.
   - 대상 파일: `src/services/userService.ts`, `tests/users.test.ts`
   - 관련 Skill: `ts-convention-guide`에 "DB 제약 예외는 서비스에서 도메인 에러로 변환" 규칙 추가

### 다음 테스트
- 중복 이메일 요청 시 409 응답 테스트가 Gate 3 에 포함되는지 확인.
- 회귀: 빈 이름 400 이 유지되는지 3단계 자동 테스트로 확인.

### 하네스 자체 개선 메모
- code-reviewer 작업 방식에 "설계 항목 체크리스트 매칭"을 게이트 통과 전에 수행하도록 추가. (반영 대상: `.claude/agents/code-reviewer.md`)
- `gates.json` gate 2 의 `passRegex`가 "listening on"만 보고 있어 포트 충돌(EADDRINUSE)을 놓칠 수 있음 → `failRegex`에 `EADDRINUSE` 추가. (반영 대상: `.claude/hooks/gates.json`)
