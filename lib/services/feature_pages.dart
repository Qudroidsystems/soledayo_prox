// Web pages for the newer features, served by the laptop's hub (see HubServer.pages):
// /captions (livestream captions), /follow (phones following along), /band (musicians).
// Plain HTML + JavaScript so any phone, tablet, smart TV or OBS browser source can open them.

import 'remote_pages.dart';

/// Shared look for the colourful pages: the SoleXpro indigo brand and orange accent.
const String _brandCss = '''
:root{--brand:#8A96FF;--brand2:#5B67E8;--accent:#FF8A3D;--accent2:#F0610F;--gold:#FFB15C;--bg:#0B1020;--panel:#141A2E;--edge:#263050;--text:#EAF0FF;--muted:#98A3C7;--green:#3DDC84}
@keyframes rise{from{opacity:0;transform:translateY(10px)}to{opacity:1;transform:none}}
@keyframes glow{0%,100%{box-shadow:0 0 0 0 rgba(255,138,61,.0)}50%{box-shadow:0 0 0 6px rgba(255,138,61,.18)}}
@keyframes shimmer{from{background-position:0 0}to{background-position:200% 0}}
''';

/// Livestream / screen captions: what the preacher says, big and clear, on a see-through or coloured page.
/// ?lang=Yoruba shows that translation; ?bg=black|green|transparent (default transparent); ?top puts them at the top.
const String captionsPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SoleXpro · Captions</title>
<style>
$_brandCss
html,body{margin:0;height:100%;overflow:hidden;font-family:Poppins,-apple-system,system-ui,sans-serif}
#box{position:fixed;left:8vw;right:8vw;bottom:7vh;text-align:center;transition:opacity .4s}
body.top #box{bottom:auto;top:6vh}
#cap{display:inline;font-size:4.6vh;line-height:1.55;font-weight:600;color:#fff;background:rgba(8,10,20,.78);padding:.5vh 1.2vw;border-radius:.8vh;
  -webkit-box-decoration-break:clone;box-decoration-break:clone}
#cap .new{animation:rise .35s ease-out both;color:#FFE2C8}
#lang{display:inline-block;margin-bottom:1.2vh;font-size:2vh;font-weight:700;letter-spacing:.12em;text-transform:uppercase;color:#111;
  background:linear-gradient(90deg,var(--brand),var(--accent));padding:.4vh 1vw;border-radius:99px}
#status{display:none}
</style></head><body>
<div id="box"><div id="lang" hidden></div><div><span id="cap"></span></div></div><span id="status"></span>
<script>
$connectJs
const q = new URLSearchParams(location.search);
const lang = q.get('lang') || '';
const bg = q.get('bg') || 'transparent';
document.body.style.background = bg === 'green' ? '#00B140' : bg === 'black' ? '#000' : 'transparent';
if (q.has('top')) document.body.className = 'top';
if (lang) { const l = document.getElementById('lang'); l.textContent = lang; l.hidden = false; }
let last = '';
function show(c) {
  let text;
  if (lang) {
    const done = (c.lines || []).filter(l => l.tr && l.tr[lang]);
    text = done.slice(-2).map(l => l.tr[lang]).join(' ');
  } else {
    text = c.text || '';
    if (!text) { const ls = c.lines || []; text = [ls.length ? ls[ls.length - 1].text : '', c.partial || ''].join(' ').trim(); }
  }
  if (text.length > 150) { text = text.slice(-150); const sp = text.indexOf(' '); if (sp > 0 && sp < 30) text = text.slice(sp + 1); }
  const el = document.getElementById('cap');
  if (text === last) return;
  // The words that are new since last time fade in.
  const same = last && text.startsWith(last) ? last.length : 0;
  el.innerHTML = esc(text.slice(0, same)) + '<span class="new">' + esc(text.slice(same)) + '</span>';
  document.getElementById('box').style.opacity = text ? 1 : 0;
  last = text;
}
connect({role: 'viewer', name: 'Captions page'}, (s) => { if (s.cap) show(s.cap); }, null, (m) => { if (m.type === 'cap') show(m); });
</script></body></html>''';

/// Follow along: members scan the QR code and see the live verse or lyrics, every scripture of the service,
/// the sermon as captions (in their language), and keep notes on their phone. No PIN: it only reads.
const String followPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes"><meta name="theme-color" content="#0B1020">
<title>Follow along · SoleXpro</title>
<style>
$_brandCss
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif;-webkit-tap-highlight-color:transparent;font-size:calc(16px * var(--fs,1))}
body.light{--bg:#F4F6FF;--panel:#FFFFFF;--edge:#DCE2F5;--text:#141A2E;--muted:#5D6787}
header{position:sticky;top:0;z-index:5;padding:14px 16px 10px;background:linear-gradient(120deg,rgba(91,103,232,.95),rgba(138,150,255,.9) 55%,rgba(255,138,61,.9));
  background-size:200% 100%;animation:shimmer 12s linear infinite alternate;color:#fff;box-shadow:0 6px 24px rgba(0,0,0,.25)}
.row{display:flex;align-items:center;gap:8px}
.wm{font-weight:300;letter-spacing:.16em;font-size:13px}.wm b{font-weight:800;letter-spacing:0;color:#FFE2C8}
#svc{font-weight:700;font-size:18px;margin-top:4px}
.st{font:700 10px ui-monospace,monospace;border:1px solid rgba(255,255,255,.7);border-radius:99px;padding:3px 8px;opacity:.85}.st.on{background:#fff;color:#2B2F7A}
.tbtn{background:rgba(255,255,255,.18);border:0;color:#fff;border-radius:99px;min-width:34px;height:30px;font-weight:700;font-size:13px}
nav{display:flex;gap:6px;margin-top:10px}
nav button{flex:1;border:0;border-radius:10px;height:36px;font-weight:700;font-size:13px;color:#fff;background:rgba(255,255,255,.16);transition:background .2s,transform .2s}
nav button.on{background:#fff;color:#2B2F7A;transform:translateY(-1px)}
main{max-width:640px;margin:0 auto;padding:14px 14px 80px}
.card{background:var(--panel);border:1px solid var(--edge);border-radius:16px;padding:16px;margin-bottom:12px;animation:rise .35s ease-out both}
.tag{display:inline-block;font-size:12px;font-weight:800;letter-spacing:.08em;text-transform:uppercase;padding:4px 10px;border-radius:99px;color:#fff;
  background:linear-gradient(90deg,var(--brand2),var(--brand))}
.tag.song{background:linear-gradient(90deg,var(--accent2),var(--accent))}
.now{font-size:1.35em;line-height:1.6;font-weight:600;white-space:pre-line;margin-top:12px}
.muted{color:var(--muted);font-size:.85em}
.save{float:right;border:1px solid var(--edge);background:transparent;color:var(--text);border-radius:99px;padding:6px 12px;font-weight:700;font-size:12px}
.save.done{background:var(--green);color:#062;border-color:var(--green)}
.ref{font-weight:800;color:var(--brand)}
body.light .ref{color:var(--brand2)}
.verse{white-space:pre-line;line-height:1.55;margin-top:6px}
.cap{line-height:1.6;margin:0 0 10px;animation:rise .3s ease-out both}
.cap .tr{color:var(--accent);display:block;font-size:.95em}
.live-dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:var(--accent);margin-right:6px;animation:glow 1.6s infinite}
select,textarea{width:100%;background:var(--panel);color:var(--text);border:1px solid var(--edge);border-radius:12px;padding:10px;font:inherit}
textarea{min-height:42vh;line-height:1.5;resize:vertical}
.btns{display:flex;gap:8px;margin-top:10px;flex-wrap:wrap}
.btn{flex:1;min-width:110px;border:0;border-radius:12px;height:44px;font-weight:700;color:#fff;background:linear-gradient(90deg,var(--brand2),var(--brand))}
.btn.alt{background:linear-gradient(90deg,var(--accent2),var(--accent))}
.empty{text-align:center;color:var(--muted);padding:40px 10px}
input{width:100%;background:var(--panel);color:var(--text);border:1px solid var(--edge);border-radius:12px;padding:10px;font:inherit;margin-top:8px}
.seg{display:flex;gap:6px}.seg button{flex:1;border:1px solid var(--edge);background:transparent;color:var(--text);border-radius:10px;height:38px;font-weight:700}.seg button.on{background:var(--brand);color:#fff;border-color:var(--brand)}.seg button[hidden]{display:none}
.opt{display:block;width:100%;text-align:left;border:1px solid var(--edge);background:transparent;color:var(--text);border-radius:12px;padding:12px;margin-top:8px;font:inherit;font-weight:600;position:relative;overflow:hidden}
.opt .fill{position:absolute;left:0;top:0;bottom:0;background:linear-gradient(90deg,var(--brand2),var(--brand));opacity:.28;transition:width .5s}
.opt span{position:relative}.opt .pc{float:right;color:var(--muted)}.opt.mine{border-color:var(--brand);box-shadow:0 0 0 1px var(--brand) inset}
#toast{position:fixed;left:50%;bottom:24px;transform:translate(-50%,20px);opacity:0;background:#111;color:#fff;padding:10px 16px;border-radius:99px;font-size:14px;transition:all .3s}
#toast.on{opacity:1;transform:translate(-50%,0)}
</style></head><body>
<header>
  <div class="row"><div class="wm" style="flex:1">Sole<b>X</b>pro · follow along</div>
    <button class="tbtn" id="smaller">A−</button><button class="tbtn" id="bigger">A+</button><button class="tbtn" id="theme">◐</button>
    <span class="st" id="status">…</span></div>
  <div id="svc">Service</div>
  <nav><button data-t="now" class="on">Now</button><button data-t="bible">Scriptures</button><button data-t="sermon">Sermon</button><button data-t="notes">Notes</button><button data-t="ask" id="askTab" hidden>Ask</button></nav>
</header>
<main>
  <section id="t-now"><div id="pollBox"></div><div class="card" id="nowCard"><span class="tag" id="nowTag">Waiting</span><button class="save" id="saveNow" hidden>☆ Save</button>
    <div class="now" id="nowText">When the service starts, the verse or song on the screen shows here.</div></div>
    <div class="muted" id="nextLine"></div></section>
  <section id="t-bible" hidden><div id="bibleList"></div></section>
  <section id="t-sermon" hidden>
    <div class="card"><div class="row"><span class="muted" style="flex:1"><span class="live-dot"></span>Live captions of the sermon</span></div>
      <select id="lang" style="margin-top:10px"><option value="">As spoken</option></select></div>
    <div id="caps"></div></section>
  <section id="t-ask" hidden>
    <div class="card"><div class="seg" id="askKinds"><button data-k="question" class="on" id="kQ">Question</button><button data-k="prayer" id="kP">Prayer request</button></div>
      <div class="muted" id="askHint" style="margin:10px 0 8px"></div>
      <textarea id="askText" style="min-height:22vh" maxlength="500" placeholder="Type here…"></textarea>
      <input id="askName" maxlength="40" placeholder="Your name (optional)">
      <div class="btns"><button class="btn" id="askSend">Send</button></div></div></section>
  <section id="t-notes" hidden>
    <div class="card"><div class="muted" style="margin-bottom:8px">Your notes stay on this phone.</div>
      <textarea id="notes" placeholder="Type your sermon notes here…"></textarea>
      <div id="saved"></div>
      <div class="btns"><button class="btn" id="copy">Copy all</button><button class="btn alt" id="share">Share</button><button class="btn" id="dl">Download</button></div></div></section>
</main>
<div id="toast"></div><span hidden id="dummy"></span>
<script>
$connectJs
const \$ = (id) => document.getElementById(id);
const store = { get: (k, d) => { try { const v = localStorage.getItem('sx_' + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } },
  set: (k, v) => { try { localStorage.setItem('sx_' + k, JSON.stringify(v)); } catch (e) {} } };
const day = new Date().toISOString().slice(0, 10);
let fs = store.get('fs', 1); document.body.style.setProperty('--fs', fs);
if (store.get('light', false)) document.body.classList.add('light');
\$('bigger').onclick = () => { fs = Math.min(1.8, fs + 0.1); document.body.style.setProperty('--fs', fs); store.set('fs', fs); };
\$('smaller').onclick = () => { fs = Math.max(0.8, fs - 0.1); document.body.style.setProperty('--fs', fs); store.set('fs', fs); };
\$('theme').onclick = () => { document.body.classList.toggle('light'); store.set('light', document.body.classList.contains('light')); };
function toast(t) { const e = \$('toast'); e.textContent = t; e.className = 'on'; clearTimeout(e._t); e._t = setTimeout(() => e.className = '', 1800); }
document.querySelectorAll('nav button').forEach(b => b.onclick = () => {
  document.querySelectorAll('nav button').forEach(x => x.classList.toggle('on', x === b));
  ['now', 'bible', 'sermon', 'notes', 'ask'].forEach(t => \$('t-' + t).hidden = t !== b.dataset.t);
  if (b.dataset.t === 'bible') loadBible();
});
// ---- notes and saved verses ----
let saved = store.get('saved_' + day, []);
\$('notes').value = store.get('notes_' + day, '');
\$('notes').oninput = () => store.set('notes_' + day, \$('notes').value);
function drawSaved() {
  \$('saved').innerHTML = saved.length ? '<div class="muted" style="margin:12px 0 4px">Saved verses</div>' + saved.map(s => '<div style="margin-bottom:8px"><span class="ref">' + esc(s.ref) + '</span><div class="verse">' + esc(s.text) + '</div></div>').join('') : '';
}
drawSaved();
function saveVerse(ref, text) { if (saved.some(s => s.ref === ref)) { toast('Already saved'); return; } saved.push({ref, text}); store.set('saved_' + day, saved); drawSaved(); toast('Saved ' + ref); }
function allText() { return (\$('svc').textContent + ' · ' + day) + '\\n\\n' + \$('notes').value + (saved.length ? '\\n\\nScriptures\\n' + saved.map(s => s.ref + '\\n' + s.text).join('\\n\\n') : ''); }
\$('copy').onclick = () => { navigator.clipboard ? navigator.clipboard.writeText(allText()).then(() => toast('Copied')) : toast('Copy not allowed here'); };
\$('share').onclick = () => { if (navigator.share) navigator.share({title: 'Sermon notes', text: allText()}).catch(() => {}); else \$('copy').onclick(); };
\$('dl').onclick = () => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([allText()], {type: 'text/plain'})); a.download = 'sermon-notes-' + day + '.txt'; a.click(); };
// ---- scriptures of the service ----
let bibleCount = -1;
function loadBible() {
  fetch('/api/follow').then(r => r.json()).then(d => {
    const list = d.scriptures || [];
    bibleCount = list.length;
    \$('bibleList').innerHTML = list.length ? list.slice().reverse().map((s, i) => '<div class="card" style="animation-delay:' + (i * 40) + 'ms"><button class="save" data-i="' + i + '">☆ Save</button><span class="ref">' + esc(s.ref) + '</span><div class="verse">' + esc(s.text) + '</div></div>').join('')
      : '<div class="empty">Scriptures read in the service will show here.</div>';
    const rev = list.slice().reverse();
    \$('bibleList').querySelectorAll('.save').forEach(b => b.onclick = () => { const s = rev[+b.dataset.i]; saveVerse(s.ref, s.text); b.classList.add('done'); b.textContent = '★ Saved'; });
  }).catch(() => {});
}
// ---- what is on the screen ----
let nowRef = '', nowWords = '';
\$('saveNow').onclick = () => saveVerse(nowRef, nowWords);
function draw(s) {
  \$('svc').textContent = s.service || 'Service';
  const l = s.live || {};
  const words = (l.text || '').replace(/\\u2060/g, '').split('\\n⸻\\n')[0].trim();
  const scripture = l.kind === 'scripture';
  const tag = scripture ? (l.footer || l.group || 'Scripture') : (l.itemTitle || (l.kind === 'song' ? 'Song' : ''));
  if (words && !l.black && words !== nowWords) {
    nowWords = words; nowRef = scripture ? (l.group || l.footer) : '';
    const card = \$('nowCard'); card.style.animation = 'none'; card.offsetHeight; card.style.animation = '';
    \$('nowText').textContent = words;
    \$('nowTag').textContent = tag || 'Now';
    \$('nowTag').className = 'tag' + (l.kind === 'song' ? ' song' : '');
    \$('saveNow').hidden = !scripture;
  }
  \$('nextLine').textContent = l.nextText ? 'Next: ' + l.nextText.split('\\n')[0] : '';
  if (s.follow && s.follow.scriptures !== bibleCount && !\$('t-bible').hidden) loadBible();
  if (s.cap) onCap(s.cap);
  drawAudience(s.audience || {});
}
// ---- questions, prayer requests and polls ----
let voter = store.get('voter', ''); if (!voter) { voter = Math.random().toString(36).slice(2) + Date.now().toString(36); store.set('voter', voter); }
let askKind = 'question', audience = {};
function drawAudience(a) {
  audience = a;
  const open = !!(a.questions || a.prayer);
  \$('askTab').hidden = !open;
  if (!open && !\$('t-ask').hidden) document.querySelector('nav button[data-t="now"]').click();
  \$('kQ').hidden = !a.questions; \$('kP').hidden = !a.prayer;
  if (askKind === 'question' && !a.questions && a.prayer) setKind('prayer');
  if (askKind === 'prayer' && !a.prayer && a.questions) setKind('question');
  \$('kQ').textContent = a.prompt && a.prompt !== 'Ask a question' ? a.prompt : 'Question';
  drawPoll(a.poll);
}
function setKind(k) {
  askKind = k;
  \$('kQ').classList.toggle('on', k === 'question'); \$('kP').classList.toggle('on', k === 'prayer');
  \$('askHint').textContent = k === 'prayer' ? 'Your prayer request goes to the prayer team only. It is never shown on the screens.' : 'The media team reads every question first.';
}
setKind('question');
\$('kQ').onclick = () => setKind('question'); \$('kP').onclick = () => setKind('prayer');
\$('askName').value = store.get('name', '');
\$('askSend').onclick = () => {
  const text = \$('askText').value.trim(); if (text.length < 2) { toast('Write something first'); return; }
  store.set('name', \$('askName').value.trim());
  \$('askSend').disabled = true;
  fetch('/api/follow/note', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({kind: askKind, text, name: \$('askName').value.trim()})})
    .then(r => r.json()).then(d => { if (d.ok) { \$('askText').value = ''; toast(askKind === 'prayer' ? 'Sent to the prayer team' : 'Question sent. Thank you!'); } else toast(d.error || 'Not sent'); })
    .catch(() => toast('Not sent: check the Wi-Fi')).finally(() => \$('askSend').disabled = false);
};
function drawPoll(p) {
  const box = \$('pollBox');
  if (!p) { box.innerHTML = ''; return; }
  const mine = store.get('vote_' + p.id, -1);
  const showCounts = mine >= 0 || !p.open;
  const total = p.total || 0;
  box.innerHTML = '<div class="card"><span class="tag song">' + (p.open ? 'Live poll' : 'Poll closed') + '</span><div style="font-weight:700;font-size:1.15em;margin-top:10px">' + esc(p.q) + '</div>' +
    p.options.map((o, i) => { const c = (p.counts || [])[i] || 0, pc = total ? Math.round(c * 100 / total) : 0;
      return '<button class="opt' + (i === mine ? ' mine' : '') + '" data-i="' + i + '"' + (p.open ? '' : ' disabled') + '>' + (showCounts ? '<div class="fill" style="width:' + pc + '%"></div>' : '') +
        '<span>' + esc(o) + '</span>' + (showCounts ? '<span class="pc">' + pc + '%</span>' : '') + '</button>'; }).join('') +
    '<div class="muted" style="margin-top:8px">' + (showCounts ? total + ' vote' + (total === 1 ? '' : 's') : 'Tap your answer') + (p.open && mine >= 0 ? ' · tap another to change' : '') + '</div></div>';
  box.querySelectorAll('.opt').forEach(b => b.onclick = () => {
    const i = +b.dataset.i;
    fetch('/api/follow/vote', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({poll: p.id, option: i, voter})})
      .then(r => r.json()).then(d => { if (d.ok) { store.set('vote_' + p.id, i); drawPoll(Object.assign({}, p, {counts: d.counts, total: d.total})); } else toast(d.error || 'Not counted'); })
      .catch(() => toast('Not counted: check the Wi-Fi'));
  });
}
// ---- sermon captions ----
const caps = new Map();
let langs = [];
\$('lang').value = store.get('lang', '');
\$('lang').onchange = () => { store.set('lang', \$('lang').value); drawCaps(); };
function onCap(c) {
  (c.lines || []).forEach(l => caps.set(l.id, l));
  if (JSON.stringify(c.langs || []) !== JSON.stringify(langs)) {
    langs = c.langs || []; const cur = store.get('lang', '');
    \$('lang').innerHTML = '<option value="">As spoken</option>' + langs.map(x => '<option>' + esc(x) + '</option>').join('');
    \$('lang').value = langs.includes(cur) ? cur : '';
  }
  partial = c.partial || '';
  drawCaps();
}
let partial = '', drawn = 0;
function drawCaps() {
  const lang = \$('lang').value;
  const list = [...caps.values()].sort((a, b) => a.id - b.id).slice(-80);
  let html = list.map(l => '<p class="cap">' + (lang && l.tr && l.tr[lang] ? '<span class="tr">' + esc(l.tr[lang]) + '</span>' : esc(l.text) + (lang ? ' <span class="muted">(translating…)</span>' : '')) + '</p>').reverse().join('');
  if (partial && !lang) html = '<p class="cap muted">' + esc(partial) + '…</p>' + html;
  \$('caps').innerHTML = html || '<div class="empty">The sermon shows here as it is preached.</div>';
}
fetch('/api/captions').then(r => r.json()).then(d => { (d.lines || []).forEach(l => caps.set(l.id, l)); drawCaps(); }).catch(() => {});
connect({role: 'viewer', name: 'Phone following along'}, draw, null, (m) => { if (m.type === 'cap') onCap(m); });
</script></body></html>''';

/// Musician stage view: key, tempo, the part being sung with chords over the words, the next part and the
/// song's road map. Transpose and capo on the page (kept on that device); "Words only" for singers.
const String bandPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#0B1020">
<title>Band · SoleXpro</title>
<style>
$_brandCss
*{box-sizing:border-box}
html,body{margin:0;height:100%;background:var(--bg);color:var(--text);font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif;overflow:hidden}
body{display:flex;flex-direction:column;font-size:calc(1vh * var(--fs,1))}
.top{display:flex;align-items:center;gap:1.2vw;padding:1.4vh 2vw;background:linear-gradient(90deg,rgba(91,103,232,.35),rgba(255,138,61,.18));border-bottom:1px solid var(--edge)}
.title{font-weight:800;font-size:3.4em;flex:1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pill{border-radius:99px;padding:.5vh 1vw;font-weight:800;font-size:2.4em;white-space:nowrap}
.key{background:linear-gradient(90deg,var(--accent2),var(--accent));color:#fff;box-shadow:0 0 0 0 rgba(255,138,61,.5)}
.bpm{background:#1E2745;color:var(--gold)}
.clock{font:700 2.6em ui-monospace,Menlo,monospace;color:var(--muted)}
.map{display:flex;gap:.6vw;padding:1vh 2vw;flex-wrap:wrap}
.map span{min-width:3.4vw;text-align:center;padding:.5vh .6vw;border-radius:.8vh;background:#1A2240;color:var(--muted);font-weight:800;font-size:2.2em;transition:all .25s}
.map span.on{background:linear-gradient(90deg,var(--brand2),var(--brand));color:#fff;transform:scale(1.12);box-shadow:0 4px 18px rgba(91,103,232,.5)}
.map span.done{opacity:.45}
main{flex:1;display:grid;grid-template-columns:2fr 1fr;gap:1.6vw;padding:1vh 2vw 1.6vh;min-height:0}
.now,.next{border-radius:1.6vh;padding:1.8vh 1.6vw;overflow:hidden;min-height:0}
.now{background:var(--panel);border:2px solid var(--brand2);animation:rise .3s ease-out both}
.next{background:#10162A;border:1px dashed var(--edge)}
.lbl{font-weight:800;letter-spacing:.12em;text-transform:uppercase;font-size:2em;margin-bottom:1vh}
.now .lbl{color:var(--brand)}.next .lbl{color:var(--accent)}
.line{font-size:4.4em;font-weight:600;line-height:1;margin:0 0 2.2vh;display:flex;flex-wrap:wrap;align-items:flex-end}
.next .line{font-size:2.8em;color:var(--muted);margin-bottom:1.6vh}
.seg{display:inline-flex;flex-direction:column;white-space:pre}
.seg b{color:var(--gold);font-size:.78em;font-weight:800;height:1.1em;line-height:1.1em}
.nochords .seg b{display:none}
.msg{margin:0 2vw 1.2vh;padding:1.2vh 1.4vw;border-radius:1.2vh;background:linear-gradient(90deg,#B3261E,#EF4466);color:#fff;font-weight:800;font-size:3em;animation:glow 1.4s infinite}
.bar{display:flex;gap:.6vw;align-items:center}
.bar button{background:#1E2745;color:var(--text);border:1px solid var(--edge);border-radius:.8vh;font-weight:800;font-size:1.8em;padding:.5vh .8vw}
.bar button.on{background:var(--brand2);border-color:var(--brand)}
#status{font:700 1.4em ui-monospace,monospace;color:var(--muted)}#status.on{color:var(--green)}
.empty{color:var(--muted);font-size:3em;padding:4vh 0}
@media (max-aspect-ratio:1/1){main{grid-template-columns:1fr}.next{max-height:30vh}}
</style></head><body>
<div class="top">
  <div class="title" id="title">Waiting for the operator…</div>
  <span class="pill key" id="key" hidden></span><span class="pill bpm" id="bpm" hidden></span>
  <div class="bar"><button id="down">♭</button><button id="up">♯</button><button id="capo">Capo 0</button><button id="words">Chords</button><button id="nns" title="Nashville numbers">1·4·5</button><button id="charts" title="The whole service's chords, to print">Charts</button><button id="smaller">A−</button><button id="bigger">A+</button></div>
  <span class="clock" id="clock"></span><span id="status">…</span>
</div>
<div class="msg" id="msg" hidden></div>
<div class="map" id="map"></div>
<main><div class="now" id="now"><div class="lbl" id="nowLbl">Now</div><div id="nowBody" class="empty">Nothing live yet</div></div>
<div class="next"><div class="lbl" id="nextLbl">Next</div><div id="nextBody"></div></div></main>
<script>
$connectJs
const \$ = (id) => document.getElementById(id);
const store = { get: (k, d) => { try { const v = localStorage.getItem('band_' + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } }, set: (k, v) => { try { localStorage.setItem('band_' + k, JSON.stringify(v)); } catch (e) {} } };
let shift = store.get('shift', 0), capo = store.get('capo', 0), chords = store.get('chords', true), fs = store.get('fs', 1), nns = store.get('nns', false);
// Today's key, set by the operator for everyone: the song's chords move by svc, and nkey is today's key.
let svc = 0, nkey = '';
const DEG = ['1','b2','2','b3','3','4','#4','5','b6','6','b7','7'];
function nn(ch, key) {
  const km = /^([A-G](?:#|b)?)(m)?/.exec(key || ''); if (!km || IDX[km[1]] === undefined) return ch;
  const root = km[2] ? (IDX[km[1]] + 3) % 12 : IDX[km[1]];
  const num = (n) => IDX[n] === undefined ? n : DEG[((IDX[n] - root) % 12 + 12) % 12];
  const m = /^([A-G](?:#|b)?)(.*?)(?:\\/([A-G](?:#|b)?))?\$/.exec(ch); if (!m) return ch;
  return num(m[1]) + m[2] + (m[3] ? '/' + num(m[3]) : '');
}
const SH = ['C','C#','D','D#','E','F','F#','G','G#','A','A#','B'], FL = ['C','Db','D','Eb','E','F','Gb','G','Ab','A','Bb','B'];
const IDX = {C:0,'B#':0,'C#':1,Db:1,D:2,'D#':3,Eb:3,E:4,Fb:4,F:5,'E#':5,'F#':6,Gb:6,G:7,'G#':8,Ab:8,A:9,'A#':10,Bb:10,B:11,Cb:11};
function tr(ch, by) { if (!by) return ch;
  return ch.replace(/([A-G](?:#|b)?)/g, (n) => { const i = IDX[n]; if (i === undefined) return n; const j = ((i + by) % 12 + 12) % 12; return (n.includes('b') ? FL : SH)[j]; }); }
function render(line) {
  const parts = []; const re = /\\[([^\\]]*)\\]/g; let last = 0, chord = '', m;
  while ((m = re.exec(line))) { if (m.index > last || chord) parts.push([chord, line.slice(last, m.index)]); chord = m[1]; last = re.lastIndex; }
  parts.push([chord, line.slice(last)]);
  const by = svc + shift - capo;
  const show = (c) => nns ? nn(tr(c, svc), nkey) : tr(c, by);
  return '<div class="line">' + parts.filter(p => p[0] || p[1]).map(p => '<span class="seg"><b>' + esc(show(p[0])) + '</b><span>' + esc(p[1] || (p[0] ? ' ' : '')) + '</span></span>').join('') + '</div>';
}
function controls() {
  \$('capo').textContent = 'Capo ' + capo; \$('words').textContent = chords ? 'Chords' : 'Words only'; \$('words').className = chords ? 'on' : '';
  document.body.classList.toggle('nochords', !chords); document.body.style.setProperty('--fs', fs);
  \$('down').className = shift < 0 ? 'on' : ''; \$('up').className = shift > 0 ? 'on' : ''; \$('nns').className = nns ? 'on' : '';
  store.set('shift', shift); store.set('capo', capo); store.set('chords', chords); store.set('fs', fs); store.set('nns', nns);
  if (last) draw(last);
}
\$('down').onclick = () => { shift--; controls(); }; \$('up').onclick = () => { shift++; controls(); };
\$('capo').onclick = () => { capo = (capo + 1) % 8; controls(); };
\$('nns').onclick = () => { nns = !nns; controls(); }; \$('charts').onclick = () => window.open('/band/charts' + location.search, '_blank'); \$('words').onclick = () => { chords = !chords; controls(); };
\$('bigger').onclick = () => { fs = Math.min(1.8, fs + 0.1); controls(); }; \$('smaller').onclick = () => { fs = Math.max(0.6, fs - 0.1); controls(); };
setInterval(() => { const d = new Date(); \$('clock').textContent = d.getHours() + ':' + String(d.getMinutes()).padStart(2, '0'); }, 1000);
let last = null, lastNow = '';
function draw(s) {
  last = s;
  const b = s.band || {}, l = s.live || {};
  const song = b.song;
  \$('title').textContent = (song ? song.title : b.title) || 'Waiting for the operator…';
  svc = song && song.shift ? song.shift : 0;
  nkey = song ? (song.today || song.key || '') : '';
  const key = nkey ? tr(nkey, shift) : '';
  \$('key').hidden = !key; \$('key').textContent = 'Key ' + key + (capo ? ' · play ' + tr(nkey, shift - capo) : '');
  \$('bpm').hidden = !(song && song.bpm); \$('bpm').textContent = song && song.bpm ? song.bpm + ' bpm' : '';
  // Road map: the parts in order, this one lit.
  const seen = []; let cur = -1;
  (s.slides || []).forEach((x, i) => { const c = (x.code || '').split('·')[0]; if (!seen.length || seen[seen.length - 1].g !== x.group) seen.push({c, g: x.group, from: i}); if (i === s.liveSlide) cur = seen.length - 1; });
  \$('map').innerHTML = (b.kind === 'song' ? seen : []).map((x, i) => '<span class="' + (i === cur ? 'on' : i < cur ? 'done' : '') + '">' + esc(x.c) + '</span>').join('');
  const now = b.now;
  if (now) {
    \$('nowLbl').textContent = now.label || 'Now';
    const lines = now.lines.concat(b.then ? b.then.lines : []);
    const html = lines.map(render).join('');
    if (html !== lastNow) { const n = \$('now'); n.style.animation = 'none'; n.offsetHeight; n.style.animation = ''; lastNow = html; }
    \$('nowBody').className = ''; \$('nowBody').innerHTML = html;
  } else { \$('nowBody').className = 'empty'; \$('nowBody').textContent = 'Nothing live yet'; \$('nowLbl').textContent = 'Now'; }
  const nx = b.next;
  \$('nextLbl').textContent = nx ? 'Next · ' + (nx.label || '') : 'Next';
  \$('nextBody').innerHTML = nx ? nx.lines.slice(0, 4).map(render).join('') : '<div class="empty" style="font-size:2.2em">End of the song</div>';
  \$('msg').hidden = !l.stageMessage; \$('msg').textContent = l.stageMessage || '';
}
controls();
connect({role: 'viewer', name: 'Band view'}, draw);
</script></body></html>''';

/// MIDI pads, keyboards and foot controllers, and game controllers: open in Chrome or Edge (they can read
/// MIDI and gamepads), press Learn beside an action, then press the pad. Mappings stay in that browser.
const String controllersPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Controllers · SoleXpro</title>
<style>
$_brandCss
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font-family:-apple-system,system-ui,Segoe UI,Roboto,sans-serif}
header{padding:18px 22px;background:linear-gradient(110deg,#0EA5A4,#5B67E8 60%,#FF8A3D);color:#fff}
h1{margin:0;font-size:22px}header p{margin:6px 0 0;opacity:.9;font-size:14px}
main{max-width:860px;margin:0 auto;padding:18px}
.card{background:var(--panel);border:1px solid var(--edge);border-radius:14px;padding:14px 16px;margin-bottom:14px;animation:rise .3s ease-out both}
.lbl{font-size:11px;font-weight:800;letter-spacing:.12em;text-transform:uppercase;color:var(--muted);margin-bottom:8px}
.dev{display:inline-flex;align-items:center;gap:6px;margin:0 8px 6px 0;padding:6px 10px;border-radius:99px;background:#1A2240;font-size:13px}
.dot{width:8px;height:8px;border-radius:50%;background:var(--green)}
.row{display:flex;align-items:center;gap:10px;padding:8px 0;border-top:1px solid var(--edge)}
.row:first-of-type{border-top:0}
.name{flex:1;font-weight:600}
.map{font:600 12px ui-monospace,Menlo,monospace;color:var(--gold);min-width:150px}
button{border:0;border-radius:9px;padding:8px 12px;font-weight:700;color:#fff;background:#26305A;cursor:pointer}
button.learn{background:linear-gradient(90deg,var(--brand2),var(--brand))}
button.on{background:linear-gradient(90deg,var(--accent2),var(--accent));animation:glow 1.2s infinite}
input{background:#0E1428;color:var(--text);border:1px solid var(--edge);border-radius:9px;padding:8px 10px;font-size:14px;width:120px}
.flash{animation:rise .25s ease-out}
#log{font:12px ui-monospace,Menlo,monospace;color:var(--muted);white-space:pre-line;max-height:120px;overflow:auto}
.warn{color:var(--gold)}
</style></head><body>
<header><h1>MIDI pads and game controllers</h1><p>Press Learn beside an action, then press the pad, key, pedal or controller button.</p></header>
<main>
<div class="card"><div class="lbl">Connected</div><div id="devs"><span class="warn">Looking for MIDI devices…</span></div>
  <div style="margin-top:8px;font-size:13px;color:var(--muted)">PIN (only needed on another computer): <input id="pin" inputmode="numeric" placeholder="PIN"></div></div>
<div class="card"><div class="lbl">Actions</div><div id="acts"></div></div>
<div class="card"><div class="lbl">Last pressed</div><div id="log">Nothing yet</div></div>
</main>
<script>
const esc = (s) => String(s || '').replace(/[&<>"]/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]));
let map = {}; try { map = JSON.parse(localStorage.getItem('sx_ctl') || '{}'); } catch (e) {}
const pinEl = document.getElementById('pin'); pinEl.value = localStorage.getItem('sx_ctl_pin') || '';
pinEl.oninput = () => localStorage.setItem('sx_ctl_pin', pinEl.value);
let actions = [], learning = '';
function save() { localStorage.setItem('sx_ctl', JSON.stringify(map)); }
function sigsFor(id) { return Object.keys(map).filter(k => map[k] === id); }
function nice(sig) { const p = sig.split(':'); return p[0] === 'n' ? 'Note ' + p[2] + ' ch' + p[1] : p[0] === 'c' ? 'CC ' + p[2] + ' ch' + p[1] : p[0] === 'p' ? 'Program ' + p[2] : 'Pad button ' + p[1]; }
function draw() {
  document.getElementById('acts').innerHTML = actions.map(a => '<div class="row"><span class="name">' + esc(a.label) + '</span><span class="map">' + (sigsFor(a.id).map(nice).join(', ') || '—') +
    '</span><button class="learn' + (learning === a.id ? ' on' : '') + '" data-l="' + a.id + '">' + (learning === a.id ? 'Press a pad…' : 'Learn') + '</button><button data-c="' + a.id + '">Clear</button></div>').join('');
  document.querySelectorAll('[data-l]').forEach(b => b.onclick = () => { learning = learning === b.dataset.l ? '' : b.dataset.l; draw(); });
  document.querySelectorAll('[data-c]').forEach(b => b.onclick = () => { sigsFor(b.dataset.c).forEach(k => delete map[k]); save(); draw(); });
}
function log(t) { const l = document.getElementById('log'); l.textContent = new Date().toLocaleTimeString() + '  ' + t + '\\n' + (l.textContent === 'Nothing yet' ? '' : l.textContent); }
function hit(sig) {
  if (learning) { Object.keys(map).forEach(k => { if (k === sig) delete map[k]; }); map[sig] = learning; learning = ''; save(); draw(); log(nice(sig) + ' learned'); return; }
  const id = map[sig]; if (!id) { log(nice(sig) + ' (not set)'); return; }
  fetch('/api/cmd/' + id + (pinEl.value ? '?pin=' + encodeURIComponent(pinEl.value) : ''), {method: 'POST', headers: {'x-source': 'MIDI'}})
    .then(r => r.json()).then(d => log(nice(sig) + ' → ' + id + (d.ok ? '' : ' (' + (d.error || 'refused') + ')'))).catch(() => log('Laptop not reachable'));
}
fetch('/api/actions').then(r => r.json()).then(a => { actions = a; draw(); });
// ---- MIDI ----
if (navigator.requestMIDIAccess) {
  navigator.requestMIDIAccess().then(acc => {
    function list() {
      const ins = [...acc.inputs.values()];
      document.getElementById('devs').innerHTML = ins.length ? ins.map(i => '<span class="dev"><span class="dot"></span>' + esc(i.name) + '</span>').join('') : '<span class="warn">No MIDI device found. Plug one in.</span>';
      ins.forEach(i => i.onmidimessage = (e) => {
        const [st, d1, d2] = e.data; const type = st & 0xF0, ch = (st & 0x0F) + 1;
        if (type === 0x90 && d2 > 0) hit('n:' + ch + ':' + d1);
        else if (type === 0xB0 && d2 > 0) hit('c:' + ch + ':' + d1);
        else if (type === 0xC0) hit('p:' + ch + ':' + d1);
      });
    }
    acc.onstatechange = list; list();
  }).catch(() => document.getElementById('devs').innerHTML = '<span class="warn">MIDI was not allowed. Allow it in the address bar.</span>');
} else document.getElementById('devs').innerHTML = '<span class="warn">This browser has no MIDI. Use Chrome or Edge.</span>';
// ---- game controllers ----
const down = {};
function poll() {
  for (const g of (navigator.getGamepads ? navigator.getGamepads() : [])) {
    if (!g) continue;
    g.buttons.forEach((b, i) => { const k = g.index + ':' + i; if (b.pressed && !down[k]) hit('g:' + i); down[k] = b.pressed; });
  }
  requestAnimationFrame(poll);
}
window.addEventListener('gamepadconnected', (e) => { document.getElementById('devs').insertAdjacentHTML('beforeend', '<span class="dev"><span class="dot"></span>' + esc(e.gamepad.id) + '</span>'); });
poll();
</script></body></html>''';
