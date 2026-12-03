# 02. 검증 (4단계 게이트)

작성: harness-validate hook (gates.json: node-ts-api)
일시: 2026-06-17 14:48

## 게이트 진행 요약
| 단계 | 결과 | 시간 |
| --- | --- | --- |
| 1. 빌드 (npm run build) | ✅ 통과 | 14:48 |
| 2. dev 서버 시작·로그 | ✅ 통과 | 14:48 |
| 3. vitest | ❌ 실패 → 수정 → ✅ 재통과 | 14:38 / 14:48 |
| 4. 사용자 확인 | ⏳ 대기 (hooks 뷰어에서 제출 예정) | - |

## 자동 검증 결과
- 1단계 빌드 (npm run build): ✅ 통과 — exit 0 : npm run build
- 2단계 dev 서버 시작·로그: ✅ 통과 — 12s 실행 샘플링 통과: npm run dev (passRegex "listening on" 매치, 에러 로그 없음)
- 3단계 vitest: ✅ 통과 — exit 0 : npm test -- --run

---

## 3단계 이력
### 1차 시도 (14:38) — 실패
```
FAIL tests/users.test.ts > POST /users > rejects empty name
AssertionError: expected 500 to be 400
```
원인 (debugger 분석): `userService.create`가 빈 이름을 검사하지 않아 prisma 제약 위반 예외가 그대로 500 으로 변환됨. 설계 문서의 "trim 후 재검사"가 구현에서 누락.

### 수정 (14:45)
- 변경: `src/services/userService.ts`
  ```ts
  const name = input.name.trim();
  if (!name) throw new AppError(400, "EMPTY_NAME", "name must not be empty");
  ```
- 1단계·2단계 재검증: 통과.

### 2차 시도 (14:48) — 통과
3 tests passed.

## 4단계: 사용자 확인
- 자동 단계가 모두 통과했으므로 hooks 뷰어가 결과 HTML 을 열고 사용자 입력을 대기 중.
- 사용자가 직접 요청을 보내 확인한 뒤 뷰어에서 submit 하면 `artifacts/04-user-feedback.md`로 저장됨.
