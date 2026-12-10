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
