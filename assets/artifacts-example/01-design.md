# 01. 설계

작성: architect
일시: 2026-06-17 14:08
입력: `artifacts/00-input.md`, `docs/CONVENTIONS.md`

## 책임 분리
| 구성 | 책임 |
| --- | --- |
| `routes/users.ts` | HTTP 입출력, zod 로 요청 바디 검증, 서비스 호출, 상태 코드 매핑 |
| `services/userService.ts` | 비즈니스 규칙(이름 비어 있으면 거부, 이메일 정규화), prisma 접근 |
| `lib/errors.ts` (기존) | `AppError` → `{ error: { code, message } }` 변환 |

## 요청 흐름
```
POST /users  → zod schema parse (실패 → 400 VALIDATION_ERROR)
            → userService.create({ name, email })
                → name.trim() 비어 있으면 AppError(400, "EMPTY_NAME")
                → email 소문자 정규화
                → prisma.user.create
            → 201 { id, name, email, createdAt }
```

## 인터페이스 (요약)
```ts
// routes/users.ts
router.post("/users", validate(createUserSchema), async (req, res, next) => { ... });

// services/userService.ts
export async function createUser(input: CreateUserInput): Promise<User>;
```

## 결정과 근거
- 검증은 라우터(zod)와 서비스(비즈니스 규칙) 두 곳으로 나눈다. 형식은 라우터, 의미는 서비스.
- prisma 는 services 레이어에서만 호출한다(`docs/CONVENTIONS.md` 규칙).
- **빈 이름은 서비스에서 반드시 거부**한다(zod `min(1)`은 공백 문자열을 통과시키므로 trim 후 재검사).

## 테스트 계획 (Gate 3)
- `tests/users.test.ts`: 정상 201, 빈 이름 400, 잘못된 이메일 400

## 다음 단계
implementer → `src/routes/users.ts`, `src/services/userService.ts`, `tests/users.test.ts`
