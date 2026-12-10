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
#toast{position:fixed;left:50%;bottom:24px;transform:translate(-50%,20px);opacity:0;background:#111;color:#fff;padding:10px 16px;border-radius:99px;font-size:14px;transition:all .3s}
#toast.on{opacity:1;transform:translate(-50%,0)}
</style></head><body>
<header>
  <div class="row"><div class="wm" style="flex:1">Sole<b>X</b>pro · follow along</div>
    <button class="tbtn" id="smaller">A−</button><button class="tbtn" id="bigger">A+</button><button class="tbtn" id="theme">◐</button>
    <span class="st" id="status">…</span></div>
  <div id="svc">Service</div>
  <nav><button data-t="now" class="on">Now</button><button data-t="bible">Scriptures</button><button data-t="sermon">Sermon</button><button data-t="notes">Notes</button></nav>
</header>
<main>
  <section id="t-now"><div class="card" id="nowCard"><span class="tag" id="nowTag">Waiting</span><button class="save" id="saveNow" hidden>☆ Save</button>
    <div class="now" id="nowText">When the service starts, the verse or song on the screen shows here.</div></div>
    <div class="muted" id="nextLine"></div></section>
  <section id="t-bible" hidden><div id="bibleList"></div></section>
  <section id="t-sermon" hidden>
    <div class="card"><div class="row"><span class="muted" style="flex:1"><span class="live-dot"></span>Live captions of the sermon</span></div>
      <select id="lang" style="margin-top:10px"><option value="">As spoken</option></select></div>
    <div id="caps"></div></section>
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
  ['now', 'bible', 'sermon', 'notes'].forEach(t => \$('t-' + t).hidden = t !== b.dataset.t);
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
