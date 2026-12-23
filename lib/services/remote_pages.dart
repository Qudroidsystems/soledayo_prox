// Web pages served by the laptop on the church Wi-Fi (see HubServer).
// Plain HTML + JavaScript so any phone, tablet, smart TV or OBS browser source can open them.

/// Shared script: connects to the laptop and keeps reconnecting.
const String connectJs = r'''
function connect(hello, onState, onAuth, onMsg) {
  let ws, timer, wantOpen = true;
  function open() {
    ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/ws');
    ws.onopen = () => { ws.send(JSON.stringify(Object.assign({type: 'hello'}, hello))); setStatus(true); };
    ws.onmessage = (e) => {
      const m = JSON.parse(e.data);
      if (m.type === 'state') onState(m);
      if (m.type === 'auth' && onAuth) { if (!onAuth(m)) wantOpen = false; }
      if (m.type !== 'state' && m.type !== 'auth' && onMsg) onMsg(m);
    };
    ws.onclose = () => { setStatus(false); if (wantOpen) { clearTimeout(timer); timer = setTimeout(open, 1500); } };
  }
  function setStatus(on) { const s = document.getElementById('status'); if (s) { s.textContent = on ? 'CONNECTED' : 'RECONNECTING…'; s.className = on ? 'st on' : 'st'; } }
  open();
  return { send: (o) => { if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); }, stop: () => { wantOpen = false; ws && ws.close(); } };
}
function argb(c) { c = (c === undefined ? 0xFFFFFFFF : c) >>> 0; return 'rgba(' + ((c >>> 16) & 255) + ',' + ((c >>> 8) & 255) + ',' + (c & 255) + ',' + (((c >>> 24) & 255) / 255) + ')'; }
function mediaUrl(rel) { return '/media/' + rel.split('/').map(encodeURIComponent).join('/'); }
function themeBg(l) { const t = l.theme || {}; if (l.black || l.clearBackground) return '#000'; if (t.bgKind === 'color') return argb(t.bgColor); if (t.bgKind === 'image' || t.bgKind === 'video') return '#000'; return BACKGROUNDS[t.bgPreset || 0] || BACKGROUNDS[0]; }
function fmtLeft(ms) { const neg = ms < 0; let t = Math.abs(ms) / 1000; t = neg ? Math.floor(t) : Math.ceil(t);
  const h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), x = t % 60;
  const body = h > 0 ? h + ':' + String(m).padStart(2, '0') + ':' + String(x).padStart(2, '0') : m + ':' + String(x).padStart(2, '0');
  return (neg ? '-' : '') + body; }
function timerLeft(l) { return l.timerRunning ? l.timerEndMs - Date.now() : l.timerRemainingMs; }
function timerColor(l, left) { return left <= l.timerDangerMs ? '#FF6B5E' : left <= l.timerWarnMs ? '#FFB020' : '#fff'; }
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
<title>SoleXpro · Remote</title>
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
  <div class="wm">Sole<b>X</b>pro</div>
  <div class="lbl" style="margin-top:20px">Phone remote</div>
  <label class="lbl" for="pin">PIN shown on the laptop</label>
  <input id="pin" inputmode="numeric" autocomplete="off" placeholder="4-digit PIN">
  <label class="lbl" for="who">Your name</label>
  <input id="who" placeholder="e.g. Bro. Tunde">
  <button id="go" style="background:#FFB020;border-color:#FFB020;color:#111">Connect</button>
  <div class="err" id="err"></div>
</div>
<div class="wrap" id="app" hidden>
  <div style="display:flex;align-items:center;gap:8px"><div class="wm" style="flex:1">Sole<b>X</b>pro</div><span class="st" id="status">…</span></div>
  <div class="card" style="border-color:#FF6B5E">
    <div style="display:flex;margin-bottom:6px"><span class="lbl" style="flex:1;color:#FF6B5E" id="liveTitle">Live</span><span class="lbl" id="liveGroup"></span></div>
    <div class="screen" id="liveScreen"></div>
  </div>
  <div class="g2"><button id="prev">◀ Previous</button><button id="next" style="background:#FFB020;border-color:#FFB020;color:#111">Next ▶</button></div>
  <span class="lbl">Jump to</span><div class="chips" id="jump"></div>
  <span class="lbl">Schedule</span><div id="items" style="display:flex;flex-direction:column;gap:6px"></div>
  <div class="g2" id="video" hidden><button id="play">Play / Pause</button><button id="restart">Restart</button></div>
  <div class="g3" style="margin-top:auto"><button id="clear">Clear</button><button id="logo">Logo</button><button id="black">Black</button></div>
</div>
<script>
$connectJs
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
\$('play').onclick = () => cmd('play'); \$('restart').onclick = () => cmd('restart');
\$('clear').onclick = () => cmd('clear'); \$('logo').onclick = () => cmd('logo'); \$('black').onclick = () => cmd('black');
function render(s) {
  last = s; const l = s.live || {};
  \$('video').hidden = !s.isVideo;
  \$('liveTitle').textContent = 'Live · ' + (l.itemTitle || '—');
  \$('liveGroup').textContent = l.group || '';
  \$('liveScreen').style.background = themeBg(l);
  \$('liveScreen').innerHTML = l.black ? '' : l.logo ? '<span class="wm">Sole<b>X</b>pro</span>' : l.clearText ? ''
    : l.media ? (l.mediaType === 'video' ? '▶ ' + esc(l.group) : '<img src="' + mediaUrl(l.media) + '" style="max-width:100%;max-height:100%">') : lines(l.text);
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
<title>SoleXpro · Stage</title>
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
  <div class="box"><span class="lbl" id="clockLbl">Clock</span><div class="clock" id="timer" hidden></div><span class="lbl" id="tnext"></span><div class="clock" id="clock"></div><span class="lbl" id="item" style="color:#E7EDF4"></span></div>
  <div class="box" style="grid-column:span 2;border-color:#4FC3F7"><span class="lbl" style="color:#4FC3F7" id="nextLbl">Next</span><div class="next" id="next"></div></div>
  <div class="msg" id="msg" hidden></div>
</div>
<span class="st" id="status"></span>
<script>
$connectJs
const \$ = (id) => document.getElementById(id);
let cur = {};
function tick() {
  const d = new Date(); const hm = d.getHours().toString().padStart(2, '0') + ':' + d.getMinutes().toString().padStart(2, '0');
  const l = cur, has = !!l.timerSource;
  \$('timer').hidden = !has; \$('clockLbl').textContent = has ? (l.timerLabel || 'Timer') : 'Clock';
  \$('tnext').textContent = has && l.timerNext ? 'Next: ' + l.timerNext : '';
  if (has) { const left = timerLeft(l); \$('timer').textContent = fmtLeft(left); \$('timer').style.color = timerColor(l, left); }
  \$('clock').textContent = hm; \$('clock').style.fontSize = has ? '4vh' : '9vh'; \$('clock').style.color = has ? '#93A1B2' : '#fff';
}
setInterval(tick, 250); tick();
connect({role: 'stage', name: 'Browser stage display'}, (s) => {
  const l = s.live || {}; cur = l; tick();
  \$('nowLbl').textContent = 'Now' + (l.group ? ' · ' + l.group : '');
  \$('now').innerHTML = l.clearText || l.black || l.logo ? '<span style="color:#555">(screen clear)</span><br>' + lines(l.text) : lines(l.text);
  \$('nextLbl').textContent = 'Next' + (l.nextGroup ? ' · ' + l.nextGroup : '');
  \$('next').innerHTML = lines(l.nextText);
  \$('item').textContent = l.itemTitle || '';
  \$('msg').hidden = !l.stageMessage; \$('msg').textContent = l.stageMessage || '';
});
</script></body></html>''';

/// The main output in a browser (smart TV or an OBS browser source): background, pictures, videos and themed words.
const String outputPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SoleXpro · Output</title>
<style>
html,body{margin:0;height:100%;background:#000;overflow:hidden;font-family:Poppins,-apple-system,system-ui,sans-serif}
.layer{position:fixed;inset:0;width:100%;height:100%}
#bg{transition:background .5s}#bgimg,#bgvid{object-fit:cover}#fimg,#fvid{object-fit:contain}
#dim{background:#000;opacity:0;transition:opacity .4s}
#t{position:fixed;inset:8vh 7vw 11vh;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;transition:opacity .35s}
#tx{white-space:pre-line;line-height:1.38;border-radius:1.6vh}
#f{position:fixed;left:3vw;right:3vw;bottom:2.4vh;font-size:2.6vh;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.wm{font-weight:300;letter-spacing:.18em;font-size:7vh;color:#fff}.wm b{color:#FFB020;font-weight:700;letter-spacing:0}
#status{display:none}
</style></head><body>
<div id="bg" class="layer"></div>
<img id="bgimg" class="layer" hidden alt="">
<video id="bgvid" class="layer" muted loop autoplay playsinline hidden></video>
<div id="dim" class="layer"></div>
<img id="fimg" class="layer" hidden alt="">
<video id="fvid" class="layer" playsinline hidden></video>
<div id="t"><div id="tx"></div></div><div id="f"></div><span id="status"></span>
<script>
$connectJs
const \$ = (id) => document.getElementById(id);
function setMedia(img, vid, rel, type, opts) {
  if (!rel) { img.hidden = true; vid.hidden = true; vid.pause(); img.removeAttribute('src'); vid.dataset.src = ''; return; }
  const url = mediaUrl(rel);
  if (type === 'video') {
    img.hidden = true; vid.hidden = false;
    if (vid.dataset.src !== url) { vid.dataset.src = url; vid.src = url; }
    if (opts) {
      const start = (opts.start || 0) / 1000;
      const len = opts.len ? opts.len / 1000 : (vid.duration ? vid.duration - start : 0);
      vid.loop = !!opts.loop && !opts.start && !opts.end;
      vid.volume = Math.max(0, Math.min(1, (opts.volume === undefined ? 100 : opts.volume) / 100));
      let into = opts.playing ? (Date.now() - opts.anchor) / 1000 : opts.pos / 1000;
      if (opts.loop && len > 0) into = into % len;
      if (len > 0 && into > len) into = len;
      const t = start + into;
      if (Math.abs(vid.currentTime - t) > 0.7) { try { vid.currentTime = Math.max(0, t); } catch (e) {} }
      if (opts.playing) vid.play().catch(() => { vid.muted = true; vid.play().catch(() => {}); }); else vid.pause();
    } else { vid.play().catch(() => {}); }
  } else { vid.hidden = true; vid.pause(); img.hidden = false; if (img.dataset.src !== url) { img.dataset.src = url; img.src = url; } }
}
let last = null;
function draw(s) {
  const l = s.live || {}; last = s; const t = l.theme || {};
  \$('bg').style.background = themeBg(l);
  const bgRel = l.black || l.clearBackground ? '' : (l.bgMedia || ((t.bgKind === 'image' || t.bgKind === 'video') ? t.bgMedia : ''));
  const bgType = l.bgMedia ? l.bgMediaType : (t.bgKind === 'video' ? 'video' : 'image');
  setMedia(\$('bgimg'), \$('bgvid'), bgRel, bgType, null);
  const showWords = !l.black && !l.logo && !l.clearText && (l.text || '').trim() !== '';
  \$('dim').style.opacity = bgRel && showWords ? (t.dim || 0) : 0;
  const fg = !l.black && !l.logo && !l.clearText ? l.media : '';
  setMedia(\$('fimg'), \$('fvid'), fg, l.mediaType, {playing: l.videoPlaying, anchor: l.videoAnchorMs, pos: l.videoPosMs, loop: l.videoLoop,
    volume: l.videoVolume, start: l.videoStartMs, end: l.videoEndMs, len: l.videoLengthMs});
  const box = \$('t'), tx = \$('tx'), f = \$('f');
  if (l.logo && !l.black) { box.style.opacity = 1; box.style.alignItems = 'center'; box.style.justifyContent = 'center'; tx.style.background = 'none'; tx.innerHTML = '<div class="wm">Sole<b>X</b>pro</div>'; f.textContent = ''; return; }
  box.style.opacity = showWords ? 1 : 0;
  const align = t.align || 'center', lower = align === 'lowerThird';
  box.style.alignItems = align === 'left' ? 'flex-start' : 'center';
  box.style.justifyContent = (align === 'top') ? 'flex-start' : (align === 'bottom' || lower) ? 'flex-end' : 'center';
  tx.style.textAlign = align === 'left' ? 'left' : 'center';
  const size = (lower ? 5.4 : (l.kind === 'scripture' ? 6 : 7)) * (t.size || 1) * 0.92;
  tx.style.fontSize = size + 'vh';
  tx.style.fontWeight = t.bold === false ? 500 : 700;
  tx.style.fontFamily = "'" + (t.font || 'Poppins') + "', Poppins, -apple-system, system-ui, sans-serif";
  tx.style.color = argb(t.color);
  tx.style.textTransform = t.uppercase ? 'uppercase' : 'none';
  tx.style.textShadow = t.shadow === false ? 'none' : '0 .4vh 1.4vh rgba(0,0,0,.55)';
  tx.style.background = (t.band || lower) ? 'rgba(0,0,0,' + (t.band ? .62 : 0) + ')' : 'none';
  tx.style.padding = (t.band || lower) ? '2.4vh 2.6vw' : '0';
  tx.textContent = l.text || '';
  const showFooter = showWords && t.footer !== false && !lower && l.footer;
  f.textContent = showFooter ? l.footer : '';
  f.style.color = l.kind === 'scripture' ? '#FFC14D' : 'rgba(255,255,255,.7)';
  f.style.fontFamily = tx.style.fontFamily;
}
connect({role: 'viewer', name: 'Browser output'}, draw);
setInterval(() => { if (last) draw(last); }, 3000); // keep videos in step
</script></body></html>''';

/// Livestream lower third with a see-through background: add it to OBS / vMix as a browser source
/// (1920×1080) on top of the camera. Shows the words of the live slide in a band near the bottom.
const String lowerThirdPageHtml = '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SoleXpro · Lower third</title>
<style>
html,body{margin:0;height:100%;background:transparent;overflow:hidden;font-family:Poppins,-apple-system,system-ui,sans-serif}
#wrap{position:fixed;left:5vw;right:5vw;bottom:6vh;display:flex;flex-direction:column;align-items:flex-start;gap:1vh;transition:opacity .35s,transform .35s;opacity:0;transform:translateY(2vh)}
#wrap.on{opacity:1;transform:none}
#tag{background:#FFB020;color:#111;font-weight:700;font-size:2.4vh;letter-spacing:.08em;text-transform:uppercase;padding:.6vh 1.2vw;border-radius:.6vh}
#band{align-self:stretch;background:rgba(10,14,19,.84);color:#fff;border-radius:1vh;padding:2vh 2.2vw;font-size:3.9vh;line-height:1.4;font-weight:600;white-space:pre-line}
#timer{position:fixed;right:3vw;top:4vh;background:rgba(10,14,19,.8);color:#fff;font:700 4vh ui-monospace,Menlo,monospace;padding:.8vh 1.2vw;border-radius:1vh;display:none}
#status{display:none}
</style></head><body>
<div id="wrap"><div id="tag"></div><div id="band"></div></div><div id="timer"></div><span id="status"></span>
<script>
$connectJs
const \$ = (id) => document.getElementById(id);
const showTimer = new URLSearchParams(location.search).has('timer');
let cur = {};
setInterval(() => { const l = cur; if (!showTimer || !l.timerSource) { \$('timer').style.display = 'none'; return; }
  const left = timerLeft(l); \$('timer').style.display = 'block'; \$('timer').textContent = fmtLeft(left); \$('timer').style.color = timerColor(l, left); }, 250);
let lastState = null, lastCap = {};
const LOOKS = {gold: ['rgba(10,14,19,.84)', '#fff', '#FFB020', '#111'], brand: ['linear-gradient(90deg,rgba(91,103,232,.9),rgba(138,150,255,.9))', '#fff', 'linear-gradient(90deg,#F0610F,#FF8A3D)', '#fff'],
  light: ['linear-gradient(90deg,rgba(255,255,255,.95),rgba(238,241,255,.95))', '#141A2E', 'linear-gradient(90deg,#4B57D6,#8A96FF)', '#fff'], sunset: ['linear-gradient(90deg,rgba(42,11,58,.9),rgba(90,20,38,.9))', '#fff', 'linear-gradient(90deg,#FF8A3D,#FFB15C)', '#111']};
function drawLower(s) {
  lastState = s; if (s.cap) lastCap = s.cap;
  const l = s.live || {}; cur = l;
  const st = s.stream || {};
  const look = LOOKS[st.look] || LOOKS.gold, size = st.size || 1;
  \$('band').style.background = look[0]; \$('band').style.color = look[1]; \$('tag').style.background = look[2]; \$('tag').style.color = look[3];
  \$('band').style.fontSize = (3.9 * size) + 'vh'; \$('tag').style.fontSize = (2.4 * size) + 'vh';
  \$('wrap').style.alignItems = st.align === 'center' ? 'center' : 'flex-start'; \$('band').style.textAlign = st.align === 'center' ? 'center' : 'left';
  // Parallel Bible versions: only the main one fits on a livestream band.
  let words = (l.text || '').replace(/\\u2060/g, '').split('\\n⸻\\n')[0].trim();
  if ((l.kind === 'song' && st.songs === false) || (l.kind === 'scripture' && st.scripture === false)) words = '';
  let on = words && !l.black && !l.logo && !l.clearText;
  if (!on && st.captions && !l.black && (lastCap.text || '').trim()) {
    \$('wrap').className = 'on'; \$('band').textContent = lastCap.text; \$('tag').style.display = 'none'; return;
  }
  \$('wrap').className = on ? 'on' : '';
  if (!on) return;
  // Two long lines at most on a livestream: join the slide's lines in pairs.
  const lines = words.split('\\n'); const pairs = [];
  for (let i = 0; i < lines.length; i += 2) pairs.push(lines.slice(i, i + 2).join(' '));
  \$('band').textContent = pairs.join('\\n');
  \$('tag').textContent = l.kind === 'scripture' ? (l.footer || l.group || '') : (l.itemTitle || '');
  \$('tag').style.display = \$('tag').textContent ? 'block' : 'none';
}
connect({role: 'viewer', name: 'Livestream lower third'}, drawLower, null, (m) => { if (m.type === 'cap') { lastCap = m; if (lastState) drawLower(lastState); } });
</script></body></html>''';
