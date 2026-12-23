"""Builds SoleXpro's Strong's assets from CrossWire's KJV (via @metaxia npm package) and the
Open Scriptures Strong's dictionaries. Output (gzip JSON) goes to assets/bible/strongs/."""
import gzip, json, os, re, sys
src, dic, out = sys.argv[1], sys.argv[2], sys.argv[3]
order = ['Gen','Exod','Lev','Num','Deut','Josh','Judg','Ruth','1Sam','2Sam','1Kgs','2Kgs','1Chr','2Chr','Ezra','Neh','Esth','Job','Ps','Prov',
 'Eccl','Song','Isa','Jer','Lam','Ezek','Dan','Hos','Joel','Amos','Obad','Jonah','Mic','Nah','Hab','Zeph','Hag','Zech','Mal','Matt',
 'Mark','Luke','John','Acts','Rom','1Cor','2Cor','Gal','Eph','Phil','Col','1Thess','2Thess','1Tim','2Tim','Titus','Phlm','Heb','Jas','1Pet',
 '2Pet','1John','2John','3John','Jude','Rev']
assert len(order) == 66
def norm(n):
    m = re.match(r'^([GH])0*(\d+)[a-z]?$', n)
    return f'{m.group(1)}{m.group(2)}' if m else None
books = []
for b in order:
    chapters = []
    d = os.path.join(src, b)
    for c in sorted((int(x) for x in os.listdir(d) if x.isdigit()), key=int):
        vd = os.path.join(d, str(c))
        nums = sorted(int(f[:-5]) for f in os.listdir(vd) if f.endswith('.json'))
        verses = [''] * (max(nums) if nums else 0)
        for v in nums:
            j = json.load(open(os.path.join(vd, f'{v}.json')))
            # Group neighbouring words that share the same Strong's numbers: "In the beginning<H7225>".
            groups = []
            for w in j.get('words', []):
                # The package's 'strongs' list leaves out some short numbers (G25, G26…): read the lemma too.
                raw = list(w.get('strongs') or []) + re.findall(r'strong:([GH]\d+[a-z]?)', w.get('lemma') or '')
                tags = tuple(dict.fromkeys(t for t in (norm(s) for s in raw) if t))
                if groups and groups[-1][1] == tags and tags:
                    groups[-1][0].append(w['text'])
                else:
                    groups.append(([w['text']], tags))
            parts = []
            for words, tags in groups:
                text = ' '.join(words)
                if tags:
                    m = re.match(r'^(.*?)([.,;:!?\)\]’”\'"]*)$', text, re.S)
                    text = f"{m.group(1)}<{' '.join(tags)}>{m.group(2)}"
                parts.append(text)
            verses[v - 1] = ' '.join(parts) if parts else j.get('text', '')
        chapters.append(verses)
    books.append(chapters)
with gzip.open(os.path.join(out, 'kjv_strongs.json.gz'), 'wt', encoding='utf-8') as f:
    json.dump({'name': 'King James Version with Strong\'s numbers', 'source': 'CrossWire Bible Society KJV module', 'books': books}, f, ensure_ascii=False, separators=(',', ':'))
def load_js(p):
    t = open(p, encoding='utf-8').read()
    return json.loads(t[t.index('{', t.index('Dictionary =') if 'Dictionary =' in t else t.index('*/')):t.rindex('}') + 1])
entries = {}
for p in ('greek.js', 'hebrew.js'):
    for k, e in load_js(os.path.join(dic, p)).items():
        n = norm(k)
        if not n: continue
        clean = lambda s: re.sub(r'\s+', ' ', (s or '')).strip()
        entries[n] = [e.get('lemma', ''), e.get('translit') or e.get('xlit', ''), e.get('pron', ''), clean(e.get('strongs_def')), clean(e.get('kjv_def')), clean(e.get('derivation'))]
with gzip.open(os.path.join(out, 'strongs_dictionary.json.gz'), 'wt', encoding='utf-8') as f:
    json.dump(entries, f, ensure_ascii=False, separators=(',', ':'))
print(len(entries), 'entries')
