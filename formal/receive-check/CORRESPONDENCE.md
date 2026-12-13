# 입고체크 저장·보호: 모델과 코드 대응표

기준: 브랜치 `feature/patch67-receive-check`, `src/app/page.js` SHA-1 `88cbf4424479`(미커밋), `guard.reviewed.sql` SHA-1 `5276454cd5c7`(운영 미적용)

## ReceiveSave.tla — 품목 1행을 두 화면이 저장

| 모델 | 코드 (`src/app/page.js`) | 생략한 것 |
|---|---|---|
| `db.op/q/n` | `receive_op` / `received_qty` / `receive_note` | 수량은 "어느 입고분이 몇 번 더해졌나"로 표현. `qv,nv,ver`는 관찰용 |
| `EditStart`, `cell.job.base` | 5092-5096 onChange, 4761 `seenRow` | |
| `StartNew`, `Plus`, `Clear`, `Note` | 4856-4885 `save()` | 사용자는 화면에 없는 입고분만 더한다고 가정 |
| `FormatErr` | 4866-4872 | 원문 글자는 생략 |
| `Retry` | 4880-4886 `reuse` | 품목당 같은 저장 2회까지 |
| `Run`, `Chase` | 4888-4896 `run`, `nextRowRef` | |
| `Land` | 1135-1141 조건부 UPDATE | 한 문장 = 한 단계. 늦게·두 번·영영 안 도착 모두 포함 |
| `Deliver`, `Timeout`, `Check`, `CheckFail` | 1140-1150, 346-353 | 확인 조회와 화면 반영을 한 단계로 합침 |
| `Esc`, `EscGo`, `LoadRead`, `EscApply` | 4921-4953, 1153-1160 | 화면당 동시에 한 번 |
| `FullLoad`, `FullApply` | 4784-4802, 1110-1126 | 동시 조회 2개는 모델에 없음 → 순번 검사(F4)는 화면 시험으로만 확인 |
| `Fill*` | 4978-5005, 1162-1199 | 품목 1개짜리. 6개씩 묶음과 50개씩 재조회는 생략 |

## ReceiveGuard.tla — 발주 1건·품목 2행의 DB 잠금

| 모델 | SQL | 생략한 것 |
|---|---|---|
| `LockRow` | UPDATE/DELETE의 BEFORE ROW 트리거 직전 행 잠금과 기다린 뒤 재확인 | 인덱스·HOT 등 내부 동작 |
| `TrigLock`, `Judge` | `guard_parts_order_items` FOR UPDATE → 판정 | 값 제약(0~999,999)은 SQL 시험에서 확인 |
| `InsLock`, `InsJudge`, `InsPut` | INSERT 분기 + 외래키 확인 | |
| `OrdLock`, `OrdJudge`, `OrdPut` | `guard_parts_orders_status`, 발주 삭제 CASCADE | |
| `Deadlock` | 교착 감지 후 한쪽 취소 | 1초·3초 제한 시간은 시간 없이 표현 |

## 가정
- A1 DB 격리 수준은 READ COMMITTED (운영 조회로 확인). 요청 1건 = 트랜잭션 1건(PostgREST).
- A2 저장 번호(UUID)는 겹치지 않는다. 입고 컬럼은 이 화면만 바꾼다(관리자가 SQL로 직접 고치지 않는다).
- A3 최종 빌드만 쓴다. 예전 화면은 입고 컬럼을 쓰지 않는다.
- A4 두 발주 사이 품목 이동, 품목 3행 이상, 화면 3개 이상은 모델 범위 밖 (이동은 SQL 시험으로 확인).
- A5 두 화면이 같은 작성중 발주를 동시에 저장하는 기존 문제(삭제 후 추가가 두 요청)는 이 기능 밖이며 검사하지 않았다.
