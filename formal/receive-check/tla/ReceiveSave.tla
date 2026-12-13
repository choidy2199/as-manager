---------------------------- MODULE ReceiveSave ----------------------------
\* 입고체크 저장 규약: 품목 1행을 여러 화면(Clients)이 저장·재시도·되돌리기·일괄 채우기한다.
\* 요청은 늦게 도착하거나(시간초과 뒤 포함), 사라지거나, 두 번 도착할 수 있다.
EXTENDS Integers, FiniteSets, TLC
CONSTANTS Clients, Owner, MaxOps, MaxAtt, MaxEsc, MaxLoad, MaxClear, MaxNote, MaxFill, AllowDup,
          UseOp,      \* TRUE = UPDATE 조건에 receive_op 포함 (현재 코드)
          KeepBase,   \* TRUE = 재시도가 처음 기준 행을 유지 (수정안) / FALSE = 현재 코드(base: null)
          KeepSeen,   \* TRUE = 입력 시작 때 본 행을 끝까지 기준으로 유지 (최종 수정안) / FALSE = 저장 시점의 최신 행
          RowRead     \* TRUE = ESC 되돌리기가 같은 품목 순서에 맞춰 읽음 (수정안) / FALSE = 현재 코드(전체 다시 읽기)
D == DOMAIN Owner
F == {"q", "n"}
NullQ == [has |-> FALSE, cnt |-> [d \in D |-> 0]]
Row0 == [op |-> 0, q |-> NullQ, n |-> 0, qv |-> 0, nv |-> 0, ver |-> 0]   \* qv,nv,ver: 관찰용(ghost)
NoJob == [op |-> 0, f |-> "q", val |-> NullQ, prev |-> NullQ, hasBase |-> FALSE, base |-> Row0, att |-> 0, kind |-> "none", seen |-> 0, d |-> "none"]
Val(r, f) == IF f = "q" THEN r.q ELSE r.n
FVer(r, f) == IF f = "q" THEN r.qv ELSE r.nv
Other(f) == IF f = "q" THEN "n" ELSE "q"

VARIABLES db, net, resp, view, rows, hasRows, stale, load, snap, cell, fill, nextOp,
          escN, loadN, clearN, noteN, fillN, landed, acked, ackVer, blind, fillBad, lied, got, succ
vars == <<db, net, resp, view, rows, hasRows, stale, load, snap, cell, fill, nextOp,
          escN, loadN, clearN, noteN, fillN, landed, acked, ackVer, blind, fillBad, lied, got, succ>>
budget == <<escN, loadN, clearN, noteN, fillN>>
ghost == <<landed, acked, ackVer, blind, fillBad, lied, got, succ>>

Latest(c) == IF hasRows[c] THEN rows[c] ELSE view[c]
Pending(c) == (\E f \in F : cell[c][f].st \in {"queued", "sent", "check"}) \/ fill[c].st # "none"
Editable(c) == ~stale[c] /\ load[c] \notin {"freq", "fgot"} /\ fill[c].st = "none"

Init ==
  /\ db = Row0 /\ net = {} /\ resp = {} /\ nextOp = 1
  /\ view = [c \in Clients |-> Row0] /\ rows = [c \in Clients |-> Row0] /\ hasRows = [c \in Clients |-> FALSE]
  /\ stale = [c \in Clients |-> FALSE] /\ load = [c \in Clients |-> "idle"] /\ snap = [c \in Clients |-> Row0]
  /\ cell = [c \in Clients |-> [f \in F |-> [st |-> "none", job |-> NoJob]]]
  /\ fill = [c \in Clients |-> [st |-> "none", job |-> NoJob]]
  /\ escN = 0 /\ loadN = 0 /\ clearN = 0 /\ noteN = 0 /\ fillN = 0
  /\ landed = [o \in 1..MaxOps |-> 0] /\ acked = {} /\ ackVer = [c \in Clients |-> 0]
  /\ blind = FALSE /\ fillBad = FALSE /\ lied = FALSE /\ got = {} /\ succ = [c \in Clients |-> {}]

\* src: src/app/page.js:5092-5096 onChange — 입력 시작. base = 그때 화면에서 본 행
EditStart(c, f) ==
  /\ Editable(c) /\ cell[c][f].st = "none" /\ nextOp <= MaxOps
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "edit", job |-> [NoJob EXCEPT !.f = f, !.hasBase = TRUE, !.base = Latest(c), !.seen = FVer(Latest(c), f)]]]
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, load, snap, fill, nextOp, budget, ghost>>
\* 저장에 쓰는 기준 행 (seen = 사용자가 실제로 본 값의 버전, 관찰용)
Base(c, f) == IF KeepSeen THEN cell[c][f].job.base ELSE Latest(c)
\* src: src/app/page.js:4856-4885 save() — 새 값 저장 (실패한 칸 위에 다른 값을 쓰는 경우 포함)
StartNew(c, f, val, kind, d) ==
  /\ Editable(c) /\ cell[c][f].st \in {"edit", "err"} /\ nextOp <= MaxOps
  /\ (cell[c][f].job.op = 0 => val # Val(Base(c, f), f))
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "queued", job |->
       [op |-> nextOp, f |-> f, val |-> val, prev |-> Val(Base(c, f), f), hasBase |-> TRUE, base |-> Base(c, f),
        att |-> 0, kind |-> kind, seen |-> cell[c][f].job.seen, d |-> d]]]
  /\ nextOp' = nextOp + 1
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, load, snap, fill, ghost>>
\* 사용자는 화면에 없는 입고분만 더한다
Plus(c, d) == /\ Owner[d] = c /\ cell[c]["q"].st \in {"edit", "err"} /\ Base(c, "q").q.cnt[d] = 0
              /\ StartNew(c, "q", [has |-> TRUE, cnt |-> [Base(c, "q").q.cnt EXCEPT ![d] = 1]], "plus", d)
              /\ UNCHANGED budget
Clear(c) == /\ clearN < MaxClear /\ cell[c]["q"].st \in {"edit", "err"} /\ Base(c, "q").q.has /\ StartNew(c, "q", NullQ, "clear", "none")
            /\ clearN' = clearN + 1 /\ UNCHANGED <<escN, loadN, noteN, fillN>>
Note(c) == /\ noteN < MaxNote /\ StartNew(c, "n", nextOp, "note", "none")
           /\ noteN' = noteN + 1 /\ UNCHANGED <<escN, loadN, clearN, fillN>>
\* src: src/app/page.js:4866-4872 save() — 형식 오류: 저장하지 않고 원문을 남긴다. FALSE면 예전 코드처럼 재시도 정보와 기준이 사라진다
FormatErr(c, f) ==
  /\ f = "q" /\ Editable(c) /\ cell[c][f].st \in {"edit", "err"}
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "err", job |-> IF KeepSeen THEN @.job ELSE [@.job EXCEPT !.op = 0]]]
  /\ cell' # cell
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, load, snap, fill, nextOp, budget, ghost>>

\* src: src/app/page.js:4880-4886
Retry(c, f) ==
  LET j == cell[c][f].job IN
  /\ Editable(c) /\ cell[c][f].st = "err" /\ j.op # 0 /\ j.att < MaxAtt
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "queued", job |-> [j EXCEPT !.prev = IF KeepBase THEN j.prev ELSE Val(Latest(c), f)]]]
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, load, snap, fill, nextOp, budget, ghost>>

\* src: src/app/page.js:4885-4896
RECURSIVE Chase(_, _)
Chase(S, r) == IF \E p \in S : p.from = r.op THEN Chase(S, (CHOOSE p \in S : p.from = r.op).row) ELSE r
Run(c, f) ==
  LET j == cell[c][f].job  l == Latest(c)
      b0 == IF j.hasBase THEN j.base ELSE l
      b == IF KeepBase THEN Chase(succ[c], b0) ELSE b0 IN
  /\ cell[c][f].st = "queued" /\ cell[c][Other(f)].st \notin {"sent", "check"}
  /\ (RowRead => load[c] \notin {"ereq", "egot"})
  /\ IF stale[c] \/ ((KeepBase \/ ~j.hasBase) /\ Val(b, f) # j.prev)
     THEN /\ cell' = [cell EXCEPT ![c][f].st = "err"] /\ stale' = [stale EXCEPT ![c] = TRUE] /\ UNCHANGED net
     ELSE /\ cell' = [cell EXCEPT ![c][f] = [st |-> "sent", job |-> [j EXCEPT !.hasBase = TRUE, !.base = b, !.att = j.att + 1]]]
          /\ net' = net \cup {[c |-> c, job |-> [j EXCEPT !.hasBase = TRUE, !.base = b, !.att = j.att + 1], dup |-> AllowDup]}
          /\ UNCHANGED stale
  /\ UNCHANGED <<db, resp, view, rows, hasRows, load, snap, fill, nextOp, budget, ghost>>

\* src: src/app/page.js:1135-1141
Match(j) == /\ (UseOp => db.op = j.base.op)
            /\ (IF j.kind = "fill" THEN ~db.q.has ELSE Val(db, j.f) = Val(j.base, j.f))
Waiting(r) == IF r.job.kind = "fill" THEN fill[r.c].st = "sent" /\ fill[r.c].job.op = r.job.op
              ELSE cell[r.c][r.job.f].st = "sent" /\ cell[r.c][r.job.f].job.op = r.job.op /\ cell[r.c][r.job.f].job.att = r.job.att
Land(r) ==
  LET j == r.job  hit == Match(j)
      new == [op |-> j.op, q |-> IF j.f = "q" THEN j.val ELSE db.q, n |-> IF j.f = "n" THEN j.val ELSE db.n,
              qv |-> IF j.f = "q" THEN j.op ELSE db.qv, nv |-> IF j.f = "n" THEN j.op ELSE db.nv, ver |-> db.ver + 1] IN
  /\ r \in net
  /\ net' = (net \ {r}) \cup (IF r.dup THEN {[r EXCEPT !.dup = FALSE]} ELSE {})
  /\ db' = IF hit THEN new ELSE db
  /\ resp' = resp \cup (IF Waiting(r) THEN {[c |-> r.c, op |-> j.op, att |-> j.att, ok |-> hit, row |-> IF hit THEN new ELSE Row0]} ELSE {})
  /\ landed' = IF hit THEN [landed EXCEPT ![j.op] = @ + 1] ELSE landed
  /\ blind' = (blind \/ (hit /\ FVer(db, j.f) # j.seen))
  /\ fillBad' = (fillBad \/ (hit /\ j.kind = "fill" /\ db.q.has))
  /\ UNCHANGED <<view, rows, hasRows, stale, load, snap, cell, fill, nextOp, budget, acked, ackVer, lied, got, succ>>
\* 저장 성공 표시. 수정안: 같은 품목 다른 칸의 재시도 기준도 함께 옮긴다
Ok(c, f, row) ==
  LET j == cell[c][f].job IN
  /\ rows' = [rows EXCEPT ![c] = row] /\ hasRows' = [hasRows EXCEPT ![c] = TRUE] /\ view' = [view EXCEPT ![c] = row]
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "none", job |-> NoJob]]
  /\ succ' = [succ EXCEPT ![c] = IF KeepBase THEN @ \cup {[from |-> j.base.op, row |-> row]} ELSE @]
  /\ acked' = acked \cup {j.op} /\ ackVer' = [ackVer EXCEPT ![c] = IF row.ver > @ THEN row.ver ELSE @]
  /\ got' = got \cup (IF j.kind = "plus" THEN {j.d} ELSE {})
  /\ UNCHANGED <<stale, lied>>

\* src: src/app/page.js:1140-1142
Deliver(c, f, p) ==
  /\ p \in resp /\ cell[c][f].st = "sent" /\ p.c = c /\ p.op = cell[c][f].job.op /\ p.att = cell[c][f].job.att
  /\ resp' = resp \ {p}
  /\ IF p.ok THEN Ok(c, f, p.row)
     ELSE /\ cell' = [cell EXCEPT ![c][f].st = "check"] /\ UNCHANGED <<view, rows, hasRows, stale, acked, ackVer, lied, got, succ>>
  /\ UNCHANGED <<db, net, load, snap, fill, nextOp, budget, landed, blind, fillBad>>
\* src: src/app/page.js:346-353
Timeout(c, f) ==
  /\ cell[c][f].st = "sent" /\ cell' = [cell EXCEPT ![c][f].st = "check"]
  /\ resp' = {p \in resp : ~(p.c = c /\ p.op = cell[c][f].job.op /\ p.att = cell[c][f].job.att)}
  /\ UNCHANGED <<db, net, view, rows, hasRows, stale, load, snap, fill, nextOp, budget, ghost>>
\* src: src/app/page.js:1143-1150
Check(c, f) ==
  LET j == cell[c][f].job IN
  /\ cell[c][f].st = "check"
  /\ IF db.op = j.op THEN Ok(c, f, db)
     ELSE IF db.op = j.base.op /\ Val(db, f) = Val(j.base, f)
     THEN /\ cell' = [cell EXCEPT ![c][f] = [st |-> "err", job |-> [j EXCEPT !.hasBase = KeepBase]]]
          /\ lied' = (lied \/ landed[j.op] > 0)
          /\ UNCHANGED <<view, rows, hasRows, stale, acked, ackVer, got, succ>>
     ELSE /\ cell' = [cell EXCEPT ![c][f].st = "err"] /\ stale' = [stale EXCEPT ![c] = TRUE]
          /\ UNCHANGED <<view, rows, hasRows, acked, ackVer, lied, got, succ>>
  /\ UNCHANGED <<db, net, resp, load, snap, fill, nextOp, budget, landed, blind, fillBad>>
CheckFail(c, f) ==
  /\ cell[c][f].st = "check" /\ cell' = [cell EXCEPT ![c][f].st = "err"]
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, load, snap, fill, nextOp, budget, ghost>>

\* src: src/app/page.js:4921-4953
Esc(c, f) ==
  /\ cell[c][f].st \in {"err", "edit"} /\ load[c] = "idle" /\ escN < MaxEsc
  /\ cell' = [cell EXCEPT ![c][f] = [st |-> "none", job |-> NoJob]]
  /\ load' = [load EXCEPT ![c] = "ewait"] /\ escN' = escN + 1
  /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, snap, fill, nextOp, loadN, clearN, noteN, fillN, ghost>>
EscGo(c) == /\ load[c] = "ewait" /\ (IF RowRead THEN \A f \in F : cell[c][f].st \notin {"sent", "check"} ELSE ~Pending(c)) /\ load' = [load EXCEPT ![c] = "ereq"]
            /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, snap, cell, fill, nextOp, budget, ghost>>
LoadRead(c) == /\ load[c] \in {"ereq", "freq"} /\ snap' = [snap EXCEPT ![c] = db]
               /\ load' = [load EXCEPT ![c] = IF @ = "ereq" THEN "egot" ELSE "fgot"]
               /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, cell, fill, nextOp, budget, ghost>>
\* 수정안(RowRead): 같은 품목의 저장 순서 안에서 읽으므로, 읽는 동안 이 품목 저장이 끼어들지 않는다
EscApply(c) ==
  /\ load[c] = "egot" /\ load' = [load EXCEPT ![c] = "idle"]
  /\ view' = [view EXCEPT ![c] = snap[c]]
  /\ rows' = IF RowRead THEN [rows EXCEPT ![c] = snap[c]] ELSE rows
  /\ hasRows' = [hasRows EXCEPT ![c] = RowRead]
  /\ UNCHANGED <<db, net, resp, stale, snap, cell, fill, nextOp, budget, ghost>>
EscFail(c) == /\ load[c] = "ereq" /\ load' = [load EXCEPT ![c] = "idle"] /\ hasRows' = [hasRows EXCEPT ![c] = IF RowRead THEN @ ELSE FALSE]
              /\ UNCHANGED <<db, net, resp, view, rows, stale, snap, cell, fill, nextOp, budget, ghost>>
\* src: src/app/page.js:4784-4802
FullLoad(c) == /\ (RowRead => ~Pending(c)) /\ stale[c] /\ load[c] = "idle" /\ loadN < MaxLoad /\ loadN' = loadN + 1 /\ load' = [load EXCEPT ![c] = "freq"]
               /\ UNCHANGED <<db, net, resp, view, rows, hasRows, stale, snap, cell, fill, nextOp, escN, clearN, noteN, fillN, ghost>>
FullApply(c) ==
  /\ load[c] = "fgot" /\ load' = [load EXCEPT ![c] = "idle"] /\ succ' = [succ EXCEPT ![c] = {}] /\ stale' = [stale EXCEPT ![c] = FALSE]
  /\ view' = [view EXCEPT ![c] = snap[c]] /\ hasRows' = [hasRows EXCEPT ![c] = FALSE]
  /\ cell' = [cell EXCEPT ![c] = [f \in F |-> IF @[f].st \in {"err", "edit"} THEN [st |-> "none", job |-> NoJob] ELSE @[f]]]
  /\ UNCHANGED <<db, net, resp, rows, snap, fill, nextOp, budget, landed, acked, ackVer, blind, fillBad, lied, got>>

\* src: src/app/page.js:4978-5005 (일괄 채우기) + 1162-1199
Fill(c) ==
  /\ Editable(c) /\ (RowRead => load[c] = "idle") /\ fillN < MaxFill /\ nextOp <= MaxOps /\ ~Latest(c).q.has /\ \A f \in F : cell[c][f].st = "none"
  /\ LET j == [NoJob EXCEPT !.op = nextOp, !.val = [NullQ EXCEPT !.has = TRUE], !.hasBase = TRUE, !.base = Latest(c), !.att = 1, !.kind = "fill", !.seen = Latest(c).qv] IN
     /\ fill' = [fill EXCEPT ![c] = [st |-> "sent", job |-> j]]
     /\ net' = net \cup {[c |-> c, job |-> j, dup |-> AllowDup]}
  /\ nextOp' = nextOp + 1 /\ fillN' = fillN + 1
  /\ UNCHANGED <<db, resp, view, rows, hasRows, stale, load, snap, cell, escN, loadN, clearN, noteN, ghost>>
FillSaw(c, row) ==
  /\ rows' = [rows EXCEPT ![c] = row] /\ hasRows' = [hasRows EXCEPT ![c] = TRUE] /\ view' = [view EXCEPT ![c] = row]
  /\ fill' = [fill EXCEPT ![c] = [st |-> "none", job |-> NoJob]]
  /\ IF row.op = fill[c].job.op
     THEN acked' = acked \cup {row.op} /\ ackVer' = [ackVer EXCEPT ![c] = IF row.ver > @ THEN row.ver ELSE @] /\ UNCHANGED stale
     ELSE /\ stale' = [stale EXCEPT ![c] = @ \/ ~(~row.q.has /\ row.op = fill[c].job.base.op)] /\ UNCHANGED <<acked, ackVer>>
FillDeliver(c, p) ==
  /\ p \in resp /\ fill[c].st = "sent" /\ p.c = c /\ p.op = fill[c].job.op /\ resp' = resp \ {p}
  /\ IF p.ok THEN FillSaw(c, p.row)
     ELSE fill' = [fill EXCEPT ![c].st = "check"] /\ UNCHANGED <<view, rows, hasRows, stale, acked, ackVer>>
  /\ UNCHANGED <<db, net, load, snap, cell, nextOp, budget, landed, blind, fillBad, lied, got, succ>>
FillTimeout(c) == /\ fill[c].st = "sent" /\ fill' = [fill EXCEPT ![c].st = "check"]
                  /\ resp' = {p \in resp : ~(p.c = c /\ p.op = fill[c].job.op)}
                  /\ UNCHANGED <<db, net, view, rows, hasRows, stale, load, snap, cell, nextOp, budget, ghost>>
FillCheck(c) == /\ fill[c].st = "check" /\ FillSaw(c, db)
                /\ UNCHANGED <<db, net, resp, load, snap, cell, nextOp, budget, landed, blind, fillBad, lied, got, succ>>
FillCheckFail(c) == /\ fill[c].st = "check" /\ fill' = [fill EXCEPT ![c] = [st |-> "none", job |-> NoJob]] /\ stale' = [stale EXCEPT ![c] = TRUE]
                    /\ UNCHANGED <<db, net, resp, view, rows, hasRows, load, snap, cell, nextOp, budget, ghost>>

Stutter == UNCHANGED vars   \* 사람이 더 입력하지 않으면 멈춰 있어도 정상
System(c) == \E f \in F : Run(c, f) \/ Timeout(c, f) \/ Check(c, f) \/ CheckFail(c, f)
Next ==
  \/ \E c \in Clients :
       \/ \E d \in D : Plus(c, d)
       \/ Clear(c) \/ Note(c) \/ Fill(c) \/ EscGo(c) \/ (\E f \in F : EditStart(c, f) \/ FormatErr(c, f)) \/ LoadRead(c) \/ EscApply(c) \/ EscFail(c) \/ FullLoad(c) \/ FullApply(c)
       \/ FillTimeout(c) \/ FillCheck(c) \/ FillCheckFail(c)
       \/ \E f \in F : Retry(c, f) \/ Run(c, f) \/ Timeout(c, f) \/ Check(c, f) \/ CheckFail(c, f) \/ Esc(c, f)
       \/ \E f \in F, p \in resp : Deliver(c, f, p)
       \/ \E p \in resp : FillDeliver(c, p)
  \/ \E r \in net : Land(r)
  \/ Stutter
Fair == \A c \in Clients :
  /\ \A f \in F : WF_vars(Run(c, f)) /\ WF_vars(Timeout(c, f)) /\ WF_vars(CheckFail(c, f))
  /\ WF_vars(FillTimeout(c)) /\ WF_vars(FillCheckFail(c)) /\ WF_vars(EscGo(c)) /\ WF_vars(EscFail(c)) /\ WF_vars(LoadRead(c)) /\ WF_vars(EscApply(c)) /\ WF_vars(FullApply(c))
Spec == Init /\ [][Next]_vars
FairSpec == Spec /\ Fair

------------------------------ MODULE Frozen -------------------------------
\* 요구사항에서 정한 규칙 (모델을 통과시키려고 약하게 바꾸지 않는다)
AtMostOnce == /\ \A d \in D : db.q.cnt[d] <= 1          \* 같은 입고분을 두 번 더하지 않는다
              /\ \A o \in 1..MaxOps : landed[o] <= 1     \* 같은 저장은 최대 한 번 반영
NoBlindOverwrite == ~blind      \* 사용자가 보지 못한 최신 값을 덮어쓰지 않는다
FillOnlyEmpty == ~fillBad       \* 일괄 채우기는 빈칸만
AckedKept == clearN = 0 => \A d \in got : db.q.cnt[d] = 1   \* '저장 완료'로 본 입고분은 누가 비우지 않는 한 남아 있다
AckTruth == \A o \in acked : landed[o] >= 1   \* '저장 완료'면 실제로 저장됐다
FailTruth == ~lied              \* '저장 안 됨' 판정 순간에는 실제로 저장돼 있지 않았다
ReadOwnWrite == \A c \in Clients : Latest(c).ver >= ackVer[c]  \* 저장 완료로 본 값이 화면에서 옛 값으로 돌아가지 않는다
Finishes == \A c \in Clients : (\A f \in F : cell[c][f].st \in {"queued","sent","check"} ~> cell[c][f].st \notin {"queued","sent","check"})
                               /\ (fill[c].st # "none" ~> fill[c].st = "none")
                               /\ (load[c] # "idle" ~> load[c] = "idle")
                               /\ (Pending(c) ~> ~Pending(c))
=============================================================================
P == INSTANCE Frozen
AtMostOnce == P!AtMostOnce
NoBlindOverwrite == P!NoBlindOverwrite
FillOnlyEmpty == P!FillOnlyEmpty
AckedKept == P!AckedKept
AckTruth == P!AckTruth
FailTruth == P!FailTruth
ReadOwnWrite == P!ReadOwnWrite
Finishes == P!Finishes
\* 일부러 깨져야 하는 점검용 (흥미로운 상태에 실제로 도달하는지)
SanityNoLateLanding == \A r \in net : landed[r.job.op] = 0 /\ \E c \in Clients : \/ fill[c].job.op = r.job.op \/ \E f \in F : cell[c][f].job.op = r.job.op /\ cell[c][f].job.att = r.job.att
SanityNoStale == \A c \in Clients : ~stale[c]
SanityNoAllAcked == Cardinality(acked) < 3
SanityNoCancelledLanding == \A o \in 1..MaxOps : (landed[o] = 1 /\ o \notin acked) => \E c \in Clients : (\E f \in F : cell[c][f].job.op = o) \/ fill[c].job.op = o \/ stale[c]
=============================================================================
