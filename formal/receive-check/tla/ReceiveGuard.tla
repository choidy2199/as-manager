--------------------------- MODULE ReceiveGuard ---------------------------
\* guard.sql: 발주 1건(O) + 품목 2행에 대한 PostgreSQL READ COMMITTED 트랜잭션의 행 잠금·트리거 순서
\* 각 트랜잭션은 한 문장(PostgREST 요청 1건 = 트랜잭션 1건). 한 단계 = 잠금 획득 1회 또는 판정 1회
EXTENDS Integers, FiniteSets, Sequences, TLC
CONSTANTS Txns, Kinds,     \* 처음 상태에서 트랜잭션마다 종류를 모두 골라 본다
          OrderLock,       \* TRUE = 트리거가 발주 행을 FOR UPDATE로 잠근다 (현재 SQL)
          FreshSnapshot,   \* TRUE = 잠금 뒤 새 스냅숏으로 입고 여부를 읽는다(VOLATILE, 현재 SQL) / FALSE = 문장 시작 시점
          GuardUpdate      \* TRUE = 품목·수량 변경도 막는다 (현재 SQL)
Items == {1, 2}
New == 3
Rows == {0, 1, 2, 3}       \* 0 = 발주 행
None == "none"
VARIABLES db, lock, pc, todo, snapR, mine, res, clean, Kind
vars == <<db, lock, pc, todo, snapR, mine, res, clean, Kind>>
\* db: status, exists(발주), items(존재하는 행), rec(입고 기록이 있는 행), spec(품목 구성 버전)
Init == /\ db = [status |-> "confirmed", ex |-> TRUE, items |-> Items, rec |-> {}, spec |-> [i \in {1,2,3} |-> 0]]
        /\ lock = [r \in Rows |-> None] /\ pc = [t \in Txns |-> "idle"] /\ todo = [t \in Txns |-> <<>>]
        /\ snapR = [t \in Txns |-> {}] /\ mine = [t \in Txns |-> [del |-> {}, ins |-> FALSE, set |-> {}, clr |-> {}, chg |-> {}]]
        /\ res = [t \in Txns |-> "none"] /\ clean = TRUE
        /\ Kind \in [Txns -> Kinds]
Seqs(S) == {q \in [1..Cardinality(S) -> S] : \A a, b \in 1..Cardinality(S) : a # b => q[a] # q[b]}
\* 문장 시작: 대상 행을 스냅숏에서 고른다 (행 순서는 실행 계획에 따라 어느 쪽이든)
Begin(t) ==
  /\ pc[t] = "idle" /\ snapR' = [snapR EXCEPT ![t] = db.rec]
  /\ \/ /\ Kind[t] \in {"recv", "clear", "chg"} /\ \E i \in {1} : todo' = [todo EXCEPT ![t] = IF i \in db.items THEN <<i>> ELSE <<>>]
        /\ pc' = [pc EXCEPT ![t] = "row"]
     \/ /\ Kind[t] = "recv2" /\ todo' = [todo EXCEPT ![t] = IF 2 \in db.items THEN <<2>> ELSE <<>>] /\ pc' = [pc EXCEPT ![t] = "row"]
     \/ /\ Kind[t] = "delitems" /\ \E q \in Seqs(db.items) : todo' = [todo EXCEPT ![t] = q] /\ pc' = [pc EXCEPT ![t] = "row"]
     \/ /\ Kind[t] = "ins" /\ todo' = [todo EXCEPT ![t] = <<New>>] /\ pc' = [pc EXCEPT ![t] = "insord"]
     \/ /\ Kind[t] \in {"draft", "delorder", "confirm"} /\ todo' = [todo EXCEPT ![t] = <<>>] /\ pc' = [pc EXCEPT ![t] = "ord"]
  /\ UNCHANGED <<db, lock, mine, res, clean>>
Free(r, t) == lock[r] \in {None, t}
Done(t, r) == /\ pc' = [pc EXCEPT ![t] = "done"] /\ res' = [res EXCEPT ![t] = r] /\ lock' = [x \in Rows |-> IF lock[x] = t THEN None ELSE lock[x]]
Abort(t, r) == Done(t, r) /\ UNCHANGED <<db, todo, snapR, mine, clean>>
Rec(t) == ((IF FreshSnapshot THEN db.rec ELSE snapR[t]) \ mine[t].del)
\* src: guard.sql BEFORE ROW 트리거 진입 전 행 잠금(GetTupleForTrigger). 기다린 뒤 사라진 행은 건너뛴다(EvalPlanQual)
LockRow(t) ==
  /\ pc[t] = "row" /\ todo[t] # <<>> /\ Free(Head(todo[t]), t)
  /\ IF Head(todo[t]) \in db.items
     THEN /\ lock' = [lock EXCEPT ![Head(todo[t])] = t] /\ pc' = [pc EXCEPT ![t] = "trig"] /\ UNCHANGED todo
     ELSE /\ todo' = [todo EXCEPT ![t] = Tail(@)] /\ UNCHANGED <<lock, pc>>
  /\ UNCHANGED <<db, snapR, mine, res, clean>>
\* src: guard.sql guard_parts_order_items (PERFORM ... FOR UPDATE)
TrigLock(t) ==
  /\ pc[t] = "trig" /\ (OrderLock => Free(0, t))
  /\ lock' = IF OrderLock /\ db.ex THEN [lock EXCEPT ![0] = t] ELSE lock
  /\ pc' = [pc EXCEPT ![t] = "judge"] /\ UNCHANGED <<db, todo, snapR, mine, res, clean>>
Judge(t) ==
  LET i == Head(todo[t])  k == Kind[t] IN
  /\ pc[t] = "judge"
  /\ IF \/ k = "delitems" /\ Rec(t) # {}
        \/ k = "delorder" /\ Rec(t) # {}
        \/ k = "chg" /\ GuardUpdate /\ Rec(t) # {}
        \/ k \in {"recv", "recv2", "clear"} /\ (db.status # "confirmed" \/ ~db.ex)
     THEN Abort(t, "refused")
     ELSE /\ mine' = [mine EXCEPT ![t] = [@ EXCEPT !.del = IF k \in {"delitems", "delorder"} THEN @ \cup {i} ELSE @,
               !.set = IF k \in {"recv", "recv2"} THEN @ \cup {i} ELSE @, !.clr = IF k = "clear" THEN @ \cup {i} ELSE @, !.chg = IF k = "chg" THEN @ \cup {i} ELSE @]]
          /\ todo' = [todo EXCEPT ![t] = Tail(@)] /\ pc' = [pc EXCEPT ![t] = "row"] /\ UNCHANGED <<db, lock, snapR, res, clean>>
\* 커밋: 관찰용 clean = 입고 기록이 있는 발주의 구성·상태가 바뀌지 않았다
Commit(t) ==
  LET k == Kind[t]  m == mine[t] IN
  /\ pc[t] = "row" /\ todo[t] = <<>>
  /\ clean' = (clean /\ ((m.del # {} \/ m.chg # {}) => db.rec = {}))
  /\ db' = [db EXCEPT !.items = @ \ m.del, !.rec = ((@ \cup m.set) \ m.clr) \ m.del, !.spec = [i \in {1,2,3} |-> IF i \in m.chg THEN 1 ELSE db.spec[i]],
                      !.ex = IF k = "delorder" THEN FALSE ELSE @]
  /\ Done(t, IF m.del = {} /\ m.set = {} /\ m.clr = {} /\ m.chg = {} /\ k # "delorder" THEN "zero" ELSE "ok") /\ UNCHANGED <<todo, snapR, mine>>
\* 품목 추가: 트리거가 발주 행을 잠그고 판정 (외래키는 FOR KEY SHARE, 발주가 없으면 실패)
InsLock(t) == /\ pc[t] = "insord" /\ (OrderLock => Free(0, t)) /\ pc' = [pc EXCEPT ![t] = "insjudge"]
              /\ lock' = (IF OrderLock /\ db.ex THEN [lock EXCEPT ![0] = t] ELSE lock) /\ UNCHANGED <<db, todo, snapR, mine, res, clean>>
InsJudge(t) == /\ pc[t] = "insjudge" /\ (IF Rec(t) # {} THEN Abort(t, "refused") ELSE pc' = [pc EXCEPT ![t] = "insput"] /\ UNCHANGED <<db, lock, todo, snapR, mine, res, clean>>)
InsPut(t) == /\ pc[t] = "insput" /\ Free(0, t)
             /\ IF ~db.ex THEN Abort(t, "fk") ELSE /\ clean' = (clean /\ db.rec = {}) /\ db' = [db EXCEPT !.items = @ \cup {New}] /\ Done(t, "ok") /\ UNCHANGED <<todo, snapR, mine>>
\* src: guard.sql guard_parts_orders_status / 발주 삭제(ON DELETE CASCADE: 발주 잠금 뒤 품목 잠금)
OrdLock(t) == /\ pc[t] = "ord" /\ Free(0, t)
              /\ IF ~db.ex THEN Abort(t, "zero") ELSE /\ lock' = [lock EXCEPT ![0] = t] /\ pc' = [pc EXCEPT ![t] = "ordjudge"] /\ UNCHANGED <<db, todo, snapR, mine, res, clean>>
OrdJudge(t) ==
  /\ pc[t] = "ordjudge"
  /\ CASE Kind[t] = "draft" ->
            IF db.status = "confirmed" /\ Rec(t) # {} THEN Abort(t, "refused")
            ELSE pc' = [pc EXCEPT ![t] = "ordput"] /\ UNCHANGED <<db, lock, todo, snapR, mine, res, clean>>
       [] Kind[t] = "confirm" -> pc' = [pc EXCEPT ![t] = "ordput"] /\ UNCHANGED <<db, lock, todo, snapR, mine, res, clean>>
       [] OTHER -> \E q \in Seqs(db.items) : todo' = [todo EXCEPT ![t] = q] /\ pc' = [pc EXCEPT ![t] = "row"] /\ UNCHANGED <<db, lock, snapR, mine, res, clean>>
OrdPut(t) == /\ pc[t] = "ordput" /\ clean' = (clean /\ (Kind[t] = "draft" => db.rec = {}))
             /\ db' = [db EXCEPT !.status = IF Kind[t] = "draft" THEN "draft" ELSE "confirmed"] /\ Done(t, "ok") /\ UNCHANGED <<todo, snapR, mine>>
\* 교착 감지(1초 뒤 한쪽 취소): 서로 기다리는 고리에 있는 트랜잭션 하나를 취소
Waits(t) == IF pc[t] = "row" /\ todo[t] # <<>> THEN lock[Head(todo[t])]
            ELSE IF pc[t] \in {"trig", "insord"} /\ OrderLock THEN lock[0] ELSE IF pc[t] \in {"ord", "insput"} THEN lock[0] ELSE None
RECURSIVE Reach(_, _, _)
Reach(t, goal, n) == LET w == Waits(t) IN w # None /\ w # t /\ (w = goal \/ (n > 0 /\ Reach(w, goal, n - 1)))
Deadlock(t) == /\ pc[t] # "done" /\ Reach(t, t, Cardinality(Txns)) /\ Abort(t, "deadlock")
AllDone == (\A t \in Txns : pc[t] = "done") /\ UNCHANGED vars
Step0(t) == Begin(t) \/ LockRow(t) \/ TrigLock(t) \/ Judge(t) \/ Commit(t) \/ InsLock(t) \/ InsJudge(t) \/ InsPut(t) \/ OrdLock(t) \/ OrdJudge(t) \/ OrdPut(t) \/ Deadlock(t)
Step(t) == Step0(t) /\ UNCHANGED Kind
Next == (\E t \in Txns : Step(t)) \/ AllDone
Spec == Init /\ [][Next]_vars /\ \A t \in Txns : WF_vars(Step(t))
----------------------------------------------------------------------------
\* 고정 규칙
ReceiptConfirmed == db.rec # {} => db.status = "confirmed" /\ db.ex      \* 입고 기록이 있으면 확정 상태이고 발주가 있다
ReceiptRowsExist == db.rec \subseteq db.items                              \* 입고 기록이 있는 행은 남아 있다
CompositionSafe == clean                                                   \* 입고 기록이 있는 동안 구성·상태를 바꾼 커밋이 없다
Finishes == <>(\A t \in Txns : pc[t] = "done")                             \* 교착 포함, 모두 끝난다
SavedStays == \A t \in Txns : (Kind[t] \in {"recv", "recv2"} /\ res[t] = "ok" /\ ~\E u \in Txns : Kind[u] = "clear") =>
                 (IF Kind[t] = "recv" THEN 1 ELSE 2) \in db.rec             \* 저장 성공한 입고는 사라지지 않는다
SanityNoDeadlock == \A t \in Txns : res[t] # "deadlock"
SanityNoRefuse == \A t \in Txns : res[t] # "refused"
SanityNoDraft == db.status # "draft"
SanityNoEmpty == db.items # {}
=============================================================================
