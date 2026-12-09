import json,sys
d=json.load(open(sys.argv[1]))
def get(o):
    st=o.get('state') or o.get('counterexample',{}).get('state') or o
    return st
for i,s in get(d):
    db=s['db']; q=lambda r:(''.join(k[1] for k,v in r['q']['cnt'].items() for _ in range(v)) or ('0' if r['q']['has'] else '-'))
    cells={c:{f:x['st']+(f"#{x['job']['op']}/{x['job']['att']}" if x['job']['op'] else '') for f,x in v.items() if x['st']!='none'} for c,v in s['cell'].items()}
    cells={c:v for c,v in cells.items() if v}
    fl={c:x['st'] for c,x in s['fill'].items() if x['st']!='none'}
    lv={c:q(s['rows'][c] if s['hasRows'][c] else s['view'][c]) for c in s['view']}
    ld={c:x for c,x in s['load'].items() if x!='idle'}
    net=[(r['job']['op'],r['job']['att']) for r in s['net']]
    print(i,f"DB qty={q(db)} op={db['op']} v{db['ver']} | view {lv} | cells {cells} fill {fl} load {ld} net {net} stale {[c for c,x in s['stale'].items() if x]} landed {s['landed']} got {s['got']}")
