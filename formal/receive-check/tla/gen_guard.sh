#!/bin/bash
g(){ cat > $1.cfg <<E
SPECIFICATION Spec
CONSTANTS
 Txns = {$2}
 Kinds = {"recv", "recv2", "clear", "chg", "delitems", "ins", "draft", "confirm", "delorder"}
 None = "none"
 OrderLock = $3
 FreshSnapshot = $4
 GuardUpdate = $5
$(for i in $6; do echo "INVARIANT $i"; done)
$(for i in $7; do echo "PROPERTY $i"; done)
E
sed -i '' '/None = /d' $1.cfg; }
S="ReceiptConfirmed ReceiptRowsExist CompositionSafe SavedStays"
g guard3 '"t1", "t2", "t3"' TRUE TRUE TRUE "$S" "Finishes"
g guard4 '"t1", "t2", "t3", "t4"' TRUE TRUE TRUE "$S" ""
g gmut_lock '"t1", "t2", "t3"' FALSE TRUE TRUE "$S" ""
g gmut_snap '"t1", "t2", "t3"' TRUE FALSE TRUE "$S" ""
g gmut_upd '"t1", "t2", "t3"' TRUE TRUE FALSE "$S" ""
for i in NoDeadlock NoRefuse NoDraft NoEmpty; do g gsane_$i '"t1", "t2", "t3"' TRUE TRUE TRUE "Sanity$i" ""; done
