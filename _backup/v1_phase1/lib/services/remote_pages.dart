// Web pages served by the laptop on the church Wi-Fi (see HubServer).
// Plain HTML + JavaScript so any phone, tablet, smart TV or OBS browser source can open them.

/// Shared script: connects to the laptop and keeps reconnecting.
const String _connectJs = r'''
function connect(hello, onState, onAuth) {
  let ws, timer, wantOpen = true;
  function open() {
    ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/ws');
    ws.onopen = () => { ws.send(JSON.stringify(Object.assign({type: 'hello'}, hello))); setStatus(true); };
    ws.onmessage = (e) => {
      const m = JSON.parse(e.data);
      if (m.type === 'state') onState(m);
      if (m.type === 'auth' && onAuth) { if (!onAuth(m)) wantOpen = false; }
    };
    ws.onclose = () => { setStatus(false); if (wantOpen) { clearTimeout(timer); timer = setTimeout(open, 1500); } };
  }
  function setStatus(on) { const s = document.getElementById('status'); if (s) { s.textContent = on ? 'CONNECTED' : 'RECONNECTING…'; s.className = on ? 'st on' : 'st'; } }
  open();
  return { send: (o) => { if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); }, stop: () => { wantOpen = false; ws && ws.close(); } };
}
function esc(s) { return String(s || '').replace(/[&<>"]/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c])); }
function lines(s) { return esc(s).replace(/\n/g, '<br>'); }
const BACKGROUNDS = [
  'linear-gradient(135deg,#1B2A4A,#2B2550,#3A2350)', 'linear-gradient(180deg,#0F1A24,#16303A,#0F1A24)',
  'linear-gradient(45deg,#3B1F2B,#7A3B2E,#B8692E)', 'linear-gradient(135deg,#0E1F17,#1C3A2A,#0E1F17)',
  'linear-gradient(135deg,#2A0B12,#5A1426,#2A0B12)', 'linear-gradient(135deg,#1C2128,#2C333D,#1C2128)', '#000'];
''';

/// Phone remote: PIN, then next / previous, jump to a verse or chorus, schedule, clear / logo / black.
const String remotePageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<title>SOLEDAYO ProX · Remote</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#0A0E13;color:#E7EDF4;font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif;-webkit-tap-highlight-color:transparent}
.wrap{max-width:520px;margin:0 auto;padding:16px;display:flex;flex-direction:column;gap:12px;min-height:100vh}
.wm{font-weight:300;letter-spacing:.18em;font-size:14px}.wm b{color:#FFB020;font-weight:700;letter-spacing:0}
.lbl{text-transform:uppercase;letter-spacing:.12em;font-size:11px;font-weight:600;color:#93A1B2}
.st{font:600 10px ui-monospace,monospace;color:#FFB020;border:1px solid #FFB020;border-radius:6px;padding:4px 8px}.st.on{color:#3DDC84;border-color:#3DDC84}
button{font:600 15px -apple-system,system-ui,sans-serif;text-transform:uppercase;letter-spacing:.08em;color:#E7EDF4;background:#18212C;border:1px solid #2A3644;border-radius:10px;min-height:52px;cursor:pointer}
button:active{transform:scale(.97)}button.on{border-color:#FF6B5E;color:#FF6B5E}
input{width:100%;min-height:52px;background:#18212C;color:#E7EDF4;border:1px solid #2A3644;border-radius:10px;padding:0 14px;font-size:18px}
.card{background:#111821;border:1px solid #2A3644;border-radius:12px;padding:10px}
.screen{aspect-ratio:16/9;border-radius:8px;display:flex;align-items:center;justify-content:center;text-align:center;padding:10px;font-weight:600;font-size:12px;line-height:1.45;color:#fff;overflow:hidden}
.g2{display:grid;grid-template-columns:1fr 1fr;gap:8px}.g3{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
.chips{display:flex;flex-wrap:wrap;gap:6px}.chips button{min-height:44px;min-width:56px;font-size:13px;padding:0 10px}
.item{text-align:left;text-transform:none;letter-spacing:0;font-weight:500;font-size:14px;min-height:44px;padding:0 12px;width:100%}
.item.live{border-color:#FF6B5E;color:#FF6B5E;font-weight:700}
.err{color:#FF6B5E;font-size:14px;min-height:20px}
</style></head><body>
<div class="wrap" id="login">
  <div class="wm">SOLEDAYO PRO<b>X</b></div>
  <div class="lbl" style="margin-top:20px">Phone remote</div>
  <label class="lbl" for="pin">PIN shown on the laptop</label>
  <input id="pin" inputmode="numeric" autocomplete="off" placeholder="4-digit PIN">
  <label class="lbl" for="who">Your name</label>
  <input id="who" placeholder="e.g. Bro. Tunde">
  <button id="go" style="background:#FFB020;border-color:#FFB020;color:#111">Connect</button>
  <div class="err" id="err"></div>
</div>
<div class="wrap" id="app" hidden>
  <div style="display:flex;align-items:center;gap:8px"><div class="wm" style="flex:1">SOLEDAYO PRO<b>X</b></div><span class="st" id="status">…</span></div>
  <div class="card" style="border-color:#FF6B5E">
    <div style="display:flex;margin-bottom:6px"><span class="lbl" style="flex:1;color:#FF6B5E" id="liveTitle">Live</span><span class="lbl" id="liveGroup"></span></div>
    <div class="screen" id="liveScreen"></div>
  </div>
  <div class="g2"><button id="prev">◀ Previous</button><button id="next" style="background:#FFB020;border-color:#FFB020;color:#111">Next ▶</button></div>
  <span class="lbl">Jump to</span><div class="chips" id="jump"></div>
  <span class="lbl">Schedule</span><div id="items" style="display:flex;flex-direction:column;gap:6px"></div>
  <div class="g3" style="margin-top:auto"><button id="clear">Clear</button><button id="logo">Logo</button><button id="black">Black</button></div>
</div>
<script>
$_connectJs
const \$ = (id) => document.getElementById(id);
\$('pin').value = localStorage.getItem('prox_pin') || '';
\$('who').value = localStorage.getItem('prox_name') || '';
let link = null, last = null;
\$('go').onclick = () => {
  const pin = \$('pin').value.trim(), name = \$('who').value.trim() || 'Phone';
  localStorage.setItem('prox_pin', pin); localStorage.setItem('prox_name', name);
  \$('err').textContent = 'Connecting…';
  if (link) link.stop();
  link = connect({role: 'remote', pin: pin, name: name}, render, (m) => {
    if (!m.ok) { \$('err').textContent = 'Wrong PIN — check the laptop.'; return false; }
    \$('login').hidden = true; \$('app').hidden = false; return true;
  });
};
const cmd = (c, extra) => link && link.send(Object.assign({type: 'cmd', cmd: c}, extra || {}));
\$('prev').onclick = () => cmd('prev'); \$('next').onclick = () => cmd('next');
\$('clear').onclick = () => cmd('clear'); \$('logo').onclick = () => cmd('logo'); \$('black').onclick = () => cmd('black');
function render(s) {
  last = s; const l = s.live || {};
  \$('liveTitle').textContent = 'Live · ' + (l.itemTitle || '—');
  \$('liveGroup').textContent = l.group || '';
  \$('liveScreen').style.background = l.black ? '#000' : BACKGROUNDS[l.background] || BACKGROUNDS[0];
  \$('liveScreen').innerHTML = l.black ? '' : l.logo ? '<span class="wm">SOLEDAYO PRO<b>X</b></span>' : l.clearText ? '' : lines(l.text);
  \$('clear').className = l.clearText ? 'on' : ''; \$('logo').className = l.logo ? 'on' : ''; \$('black').className = l.black ? 'on' : '';
  \$('jump').innerHTML = (s.slides || []).map((x, i) => '<button data-i="' + i + '" class="' + (i === s.liveSlide ? 'on' : '') + '">' + esc(x.code) + '</button>').join('');
  \$('jump').querySelectorAll('button').forEach(b => b.onclick = () => cmd('goto', {index: +b.dataset.i}));
  \$('items').innerHTML = (s.items || []).map((x, i) => '<button class="item' + (i === s.liveItem ? ' live' : '') + '" data-i="' + i + '">' + esc(x.title) + '</button>').join('');
  \$('items').querySelectorAll('button').forEach(b => b.onclick = () => cmd('item', {index: +b.dataset.i}));
}
if (\$('pin').value) \$('go').click();
</script></body></html>''';

/// Stage display for a TV at the pulpit or for the band: this slide, the next one, the clock and messages.
const String stagePageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SOLEDAYO ProX · Stage</title>
<style>
html,body{margin:0;height:100%;background:#000;color:#fff;font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif;overflow:hidden}
.g{height:100vh;box-sizing:border-box;padding:2vh 2vw;display:grid;grid-template-columns:2fr 1fr;grid-template-rows:1fr auto auto;gap:1.6vh 1.4vw}
.box{border:2px solid #333;border-radius:12px;padding:1.6vh 1.4vw;display:flex;flex-direction:column;gap:1vh;min-height:0;overflow:hidden}
.lbl{text-transform:uppercase;letter-spacing:.14em;font-size:1.6vh;font-weight:700;color:#93A1B2}
.now{font-size:4.4vh;line-height:1.35;font-weight:600}.next{font-size:3vh;line-height:1.35;color:#B8C4D0}
.clock{font:700 9vh ui-monospace,Menlo,monospace}.msg{grid-column:span 2;background:#FFB020;color:#000;border-radius:12px;padding:1.4vh 1.4vw;font-size:3.4vh;font-weight:700}
.st{position:fixed;right:1vw;bottom:1vh;font:600 1.3vh ui-monospace,monospace;color:#555}
</style></head><body>
<div class="g">
  <div class="box" style="border-color:#FF6B5E"><span class="lbl" style="color:#FF6B5E" id="nowLbl">Now</span><div class="now" id="now"></div></div>
  <div class="box"><span class="lbl">Clock</span><div class="clock" id="clock"></div><span class="lbl" id="item" style="color:#E7EDF4"></span></div>
  <div class="box" style="grid-column:span 2;border-color:#4FC3F7"><span class="lbl" style="color:#4FC3F7" id="nextLbl">Next</span><div class="next" id="next"></div></div>
  <div class="msg" id="msg" hidden></div>
</div>
<span class="st" id="status"></span>
<script>
$_connectJs
const \$ = (id) => document.getElementById(id);
function tick() { const d = new Date(); \$('clock').textContent = d.getHours().toString().padStart(2, '0') + ':' + d.getMinutes().toString().padStart(2, '0'); }
setInterval(tick, 1000); tick();
connect({role: 'stage', name: 'Browser stage display'}, (s) => {
  const l = s.live || {};
  \$('nowLbl').textContent = 'Now' + (l.group ? ' · ' + l.group : '');
  \$('now').innerHTML = l.clearText || l.black || l.logo ? '<span style="color:#555">(screen clear)</span><br>' + lines(l.text) : lines(l.text);
  \$('nextLbl').textContent = 'Next' + (l.nextGroup ? ' · ' + l.nextGroup : '');
  \$('next').innerHTML = lines(l.nextText);
  \$('item').textContent = l.itemTitle || '';
  \$('msg').hidden = !l.stageMessage; \$('msg').textContent = l.stageMessage || '';
});
</script></body></html>''';

/// The main output in a browser (smart TV or an OBS browser source).
const String outputPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SOLEDAYO ProX · Output</title>
<style>
html,body{margin:0;height:100%;background:#000;overflow:hidden;font-family:Poppins,-apple-system,system-ui,sans-serif}
#bg{position:fixed;inset:0;transition:background .5s}
#t{position:fixed;inset:8vh 7vw;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;color:#fff;font-weight:700;font-size:6vh;line-height:1.45;text-shadow:0 .4vh 1.4vh rgba(0,0,0,.55);transition:opacity .35s}
#t.scripture{align-items:flex-start;text-align:left;font-weight:500;font-size:5.4vh}
#f{position:fixed;left:3vw;bottom:2.4vh;color:rgba(255,255,255,.7);font-size:2.2vh;font-weight:500}
.wm{font-weight:300;letter-spacing:.18em;font-size:7vh;color:#fff}.wm b{color:#FFB020;font-weight:700;letter-spacing:0}
#status{display:none}
</style></head><body>
<div id="bg"></div><div id="t"></div><div id="f"></div><span id="status"></span>
<script>
$_connectJs
const \$ = (id) => document.getElementById(id);
connect({role: 'viewer', name: 'Browser output'}, (s) => {
  const l = s.live || {};
  \$('bg').style.background = l.black || l.clearBackground ? '#000' : (BACKGROUNDS[l.background] || BACKGROUNDS[0]);
  const t = \$('t');
  t.className = l.kind === 'scripture' ? 'scripture' : '';
  if (l.black) { t.innerHTML = ''; \$('f').textContent = ''; return; }
  if (l.logo) { t.innerHTML = '<div class="wm">SOLEDAYO PRO<b>X</b></div>'; \$('f').textContent = ''; return; }
  t.style.opacity = l.clearText ? 0 : 1;
  t.innerHTML = lines(l.text);
  \$('f').textContent = l.showFooter && !l.clearText ? (l.footer || '') : '';
});
</script></body></html>''';
