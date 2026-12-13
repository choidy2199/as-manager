# 형식 검증
`receive-check/`: 입고체크 저장·재시도·일괄 채우기(ReceiveSave)와 DB 보호 트리거(ReceiveGuard).
실행: `cd receive-check/tla && ./gen.sh && ./gen_guard.sh && TLCSH=<proof-skills tlc.sh 경로> ./run.sh MCSave.tla fix_main`
`fix_*`·`guard*`는 통과해야 하고, `cur_*`(수정 전 코드)·`mut_*`·`gmut_*`(보호 제거)·`sane_*`·`gsane_*`(도달 점검)는 반드시 깨져야 한다.
결과 로그: `receive-check/evidence/`. 제한된 크기의 모델이므로 프로그램 전체의 안전 보장이 아니다.
