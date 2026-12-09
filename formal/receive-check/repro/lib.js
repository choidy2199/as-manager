// 격리 앱(18797, 가짜 API 18795)의 부품 화면에서 먼저 실행하는 공통 도구
window.FV = (() => {
  const API = 'http://127.0.0.1:18795';
  const sql = async (q) => (await (await fetch(API + '/__sql', { method: 'POST', body: q })).json()).out;
  const ctl = (q) => fetch(API + '/__ctl?' + q);
  const sleep = (ms) => new Promise(r => setTimeout(r, ms));
  const inp = (id, f = 'received_qty') => document.querySelector(`tr[data-item="${id}"] .rcv-in[data-f="${f}"]`);
  const type = (id, v, f) => { const el = inp(id, f); el.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(el, v); el.dispatchEvent(new Event('input', { bubbles: true })); };
  // 창에 포커스가 없으면 blur 이벤트가 안 나가므로 그때만 직접 보낸다
  const leave = (id, f) => { const el = inp(id, f); let seen = false; const h = () => { seen = true; }; el.addEventListener('focusout', h); el.blur(); el.removeEventListener('focusout', h); if (!seen) el.dispatchEvent(new FocusEvent('focusout', { bubbles: true })); };
  const esc = (id, f) => { const el = inp(id, f); el.focus(); el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true })); };
  const A = '30000002-0000-0000-0000-000000000001', B = '30000002-0000-0000-0000-000000000003';
  const state = async () => ['DB ' + await sql(`select coalesce(received_qty::text,'-')||'/'||coalesce(receive_note,'-') from parts_order_items where id='${A}'`), 'A ' + inp(A)?.value + (inp(A)?.className.includes('rcv-err') ? '(실패)' : ''), 'A비고 ' + inp(A, 'receive_note')?.value + (inp(A, 'receive_note')?.className.includes('rcv-err') ? '(실패)' : ''), 'B ' + inp(B)?.value, inp(A)?.disabled ? '잠김(다른 화면 변경 안내)' : '입력 가능'].join(' | ');
  const open = async () => {
    await ctl('fail=0&lost=0&delay=0&match=');
    await sql(`update parts_order_items set received_qty=45, receive_note=null, receive_op=gen_random_uuid() where id='${A}'; update parts_order_items set received_qty=null, receive_op=gen_random_uuid() where id='${B}'`);
    const btn = (t, root = document) => [...root.querySelectorAll('button')].find(x => x.innerText.includes(t));
    document.querySelector('.rcv-x')?.click(); await sleep(600);
    btn('저장 없이 닫기')?.click(); await sleep(400);
    if (![...document.querySelectorAll('tr')].some(t => t.innerText.includes('20261008-001'))) { btn('부품발주')?.click(); await sleep(1000); btn('이력')?.click(); await sleep(1200); }
    btn('입고', [...document.querySelectorAll('tr')].find(t => t.innerText.includes('20261008-001'))).click(); await sleep(1200);
  };
  return { sql, ctl, sleep, inp, type, leave, esc, A, B, state, open };
})();
