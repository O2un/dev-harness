# 00. 입력 정리

작성: Orchestrator
일시: 2026-06-17 14:00

## 요청
기존 Express 기반 REST API 에 사용자 생성 엔드포인트 `POST /users`를 추가해 달라. 이름·이메일을 받아 검증하고 생성된 리소스를 201 로 반환해야 한다.

## 기술 스택 (Phase 0-C)
| 항목 | 값 | 출처·신뢰도 |
| --- | --- | --- |
| 프로젝트 유형 | 백엔드·API | 사용자 입력 |
| 언어 / 프레임워크 / 버전 | TypeScript 5 / Express 4 / Node 20 | 확인됨(package.json) |
| 작업 성격 | 기능 추가 | 사용자 입력 |
| 도구 연동 | CLI 만 (`npm run build`, `npm run dev`, `npm test`) | 확인됨(package.json scripts, CI) |
| 테스트 프레임워크 | vitest + supertest | 확인됨(devDependencies) |
| 3rd-party 라이브러리 | 정해짐: zod(검증), prisma(DB). 새 의존성 금지 | 사용자 입력 |
| 참조 문서 | `docs/CONVENTIONS.md` | 사용자 입력 → 읽음 |
| 스택 프로필 | 없음 → **초안** 작성 (`.claude/harness-stack.md`, source: derived) | - |

## 제약
- 기존 폴더 구조: `src/routes/`, `src/services/`, `src/lib/`, `tests/`
- 에러 응답 형식은 `docs/CONVENTIONS.md`의 `{ error: { code, message } }` 유지
- DB 스키마 변경 없음 (users 테이블 이미 존재)

## 사람 승인 지점
- 새 의존성 추가 (금지됨 — 필요 시 보고)
- 스키마·마이그레이션 변경 (이번엔 없음)

## 7요소 초안
| 요소 | 내용 |
| --- | --- |
| 목표 | 동작하는 `src/routes/users.ts` + `src/services/userService.ts` + 테스트 |
| 컨텍스트 | Express 라우터 패턴, zod 검증, prisma 접근은 services 레이어에서만 |
| 도구 | Read/Edit + CLI(npm) |
| 중간 산출물 | `artifacts/01-design.md` (요청 흐름, 책임 분리, 에러 매핑) |
| 검증 | 4단계 게이트 (npm run build → npm run dev 샘플링 → vitest → 사용자 확인) |
| 권한과 승인 | 새 의존성·스키마 변경 전 승인 |
| 기록과 개선 | `artifacts/improvement-log.md`에 결정·실패 사유 기록 |

## 확인 필요
- 이메일 중복 시 409 로 할지 400 으로 할지 → 이번엔 400, 후속에서 409 검토
