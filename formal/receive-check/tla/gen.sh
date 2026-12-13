#!/bin/bash
gen(){ cat > $1.cfg <<E
SPECIFICATION ${13:-Spec}
CONSTANTS
 Clients = {c1, c2}
 c1 = c1
 c2 = c2
 Owner <- ${14:-OwnerDef}
 MaxOps = $2
 MaxAtt = 2
 MaxEsc = $3
 MaxLoad = $8
 MaxClear = $9
 MaxNote = ${10}
 MaxFill = ${11}
 AllowDup = ${12}
 UseOp = $4
 KeepBase = $5
 KeepSeen = ${15:-$5}
 RowRead = $6
$(if [ "${13}" = FairSpec ]; then echo PROPERTIES; else echo INVARIANTS; fi)
$(for i in $7; do echo " $i"; done)
E
}
ALL="AtMostOnce NoBlindOverwrite FillOnlyEmpty AckedKept AckTruth FailTruth ReadOwnWrite"
#    이름       ops esc op keep row  규칙 load clear note fill dup
gen fix_main    3 1 TRUE TRUE TRUE "$ALL" 1 0 1 0 FALSE
gen fix_fill    3 1 TRUE TRUE TRUE "$ALL" 0 1 0 1 FALSE
gen fix_dup     3 0 TRUE TRUE TRUE "$ALL" 0 0 1 0 TRUE
gen fix_big     6 2 TRUE TRUE TRUE "$ALL" 2 1 2 1 TRUE
gen fix_live    2 1 TRUE TRUE TRUE "Finishes" 1 0 1 1 FALSE FairSpec
gen cur_kept    4 1 TRUE FALSE FALSE "AckedKept" 0 0 1 0 FALSE
gen cur_ryw     3 1 TRUE FALSE FALSE "ReadOwnWrite" 0 0 1 0 FALSE
gen mut_keep    4 1 TRUE FALSE TRUE "AtMostOnce NoBlindOverwrite AckedKept" 0 0 1 0 FALSE
gen mut_row     3 1 TRUE TRUE FALSE "ReadOwnWrite" 0 0 1 0 FALSE
gen mut_seen    4 1 TRUE TRUE TRUE "NoBlindOverwrite" 0 0 1 0 FALSE Spec OwnerDef FALSE
gen mut_op      3 1 FALSE TRUE TRUE "AtMostOnce NoBlindOverwrite FillOnlyEmpty" 1 1 0 1 FALSE
gen sane_stale  3 0 TRUE TRUE TRUE "SanityNoStale" 0 0 0 0 FALSE
gen sane_acked  4 0 TRUE TRUE TRUE "SanityNoAllAcked" 1 0 1 0 FALSE
gen sane_late   3 1 TRUE TRUE TRUE "SanityNoCancelledLanding" 0 0 0 0 FALSE
