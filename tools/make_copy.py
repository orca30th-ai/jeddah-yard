#!/usr/bin/env python3
"""Makes (or updates) the page of one rented copy from the main index.html.

  python3 tools/make_copy.py demo https://xxxx.supabase.co sb_publishable_xxxx "Azones Demo"
  python3 tools/make_copy.py demo            # after an update of index.html: keeps the copy's own config.js

Nothing in the main system is changed. What belongs to the first company (its form with the logo, names, first car,
default lists) is taken out of the copy. The build stops if one of these places is not found, so that nothing slips through.
Only the PUBLIC key goes into config.js - never a secret or service_role key.
"""
import sys, re, json, base64, shutil, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
if len(sys.argv) not in (2, 5): sys.exit(__doc__)
name = sys.argv[1]
if not re.fullmatch(r'[a-z][a-z0-9-]{1,30}', name) or name in ('supabase', 'tools', 'whatsapp-extension'): sys.exit('bad name')
out = root / name; out.mkdir(exist_ok=True)
if len(sys.argv) == 5:
    url, key, title = sys.argv[2:]
    if not re.fullmatch(r'https://[a-z0-9]+\.supabase\.co', url) or not key.startswith('sb_publishable_'): sys.exit('bad url or key (public key only)')
    if url in (root / 'config.js').read_text(): sys.exit('this is the database of the main system')
    (out / 'config.js').write_text("window.YARD_CFG = " + json.dumps({'url': url, 'key': key, 'copy': name, 'title': title}, ensure_ascii=False, indent=2) + ";\n", encoding='utf8')
cfg = json.loads((out / 'config.js').read_text(encoding='utf8').split('=', 1)[1].strip().rstrip(';'))

t = (root / 'index.html').read_text(encoding='utf8')
def rep(a, b, n=1):
    global t
    c = t.count(a)
    if c != n: sys.exit(f'found {c} times instead of {n}: {a[:80]}')
    t = t.replace(a, b)
def cut(a, b, new):
    global t
    i = t.index(a); j = t.index(b, i); t = t[:i] + new + t[j:]

# 1) this copy keeps its own data on the device, apart from every other copy opened in the same browser
rep('<head>\n', '<head>\n<script>/* copy: ' + name + ' */(function(){var p="' + name + ':",S=Storage.prototype,g=S.getItem,s=S.setItem,r=S.removeItem;S.getItem=function(k){return g.call(this,p+k)};S.setItem=function(k,v){return s.call(this,p+k,v)};S.removeItem=function(k){return r.call(this,p+k)}})()</script>\n')
# 2) names and lists of the first company
rep('/* port-inventory users: Nims (Mohammed Al-Sadiq) by default; the admin can change the list from Users */', '/* port-inventory users: chosen by the admin */')
rep("PORT_DEFAULT=['nims']", 'PORT_DEFAULT=[]')
rep("const REQU=['saddam','abuwafa','waleed'];", 'const REQU=[];')
rep("const NOTEU=['waleed'];", 'const NOTEU=[];')
rep("sameU(cu,'AMIR')&&", 'false&&', 2)
rep("/* AMIR's phone:", '/* (not used in copies):')
cut('function seedReq(){', '\nfunction fixFrom(){', 'function seedReq(){}')
cut('function fixFrom(){', '\nfunction preDay(', 'function fixFrom(){}')
rep('/* entries recorded with the Arabic spelling become BURAYMAN */\n', '')
rep("||'BURAYMAN'", "||'PORT'", 3)
cut("  const pl=[['1041'", '\n', "  const pl=[['1111','Driver 1','Carrier A'],['2222','Driver 2','Carrier A'],['3333','Driver 3','Carrier B'],['4444','Driver 4','Carrier B'],['5555','Driver 5','Carrier C'],['6666','Driver 6','Carrier C']];")
cut("  const dest=['Riyadh'", 'zones=', "  const dest=['Riyadh','Dammam','Jeddah','Qassim','Tabuk','Abha'],")
rep("sectionsX", '', 0)
t = t.replace('منصرفات Jeddah Yard', 'منصرفات الساحة').replace('A Jeddah vehicle-yard WMS', 'A vehicle-yard WMS').replace('"Jeddah Yard": "ساحة جدة"', '"Yard": "الساحة"')
rep("yard:'Jeddah Yard'", "yard:'Yard'")
rep('[`Jeddah Yard · ', '[`${LS.yard} · '); rep('return `Jeddah Yard — ', 'return `${LS.yard} — '); rep("filename:'Jeddah Yard transfer '", "filename:'Yard transfer '")
# 3) our own delivery note (tools/form.js) instead of the form of the first company
cut("const RCPT_BG='data:image/jpeg;base64,", '\n', "const RCPT_BG='';")
cut('async function rcptRender(d){', '\nfunction rcView(', (root / 'tools/form.js').read_text(encoding='utf8').strip())
t = t.replace('Vehicle Receipt / Delivery', 'Delivery note').replace('Vehicle Receipt', 'Delivery note')
rep('نموذج استلام مركبات', 'سند تسليم')
rep('form (CSL)', 'form'); rep(" CSL's own drivers do not need one.", ' Drivers of the company itself do not need one.')
rep("const rcptExempt=c=>/(^|[^A-Za-z])CSL([^A-Za-z]|$)/i.test(c||'');", "const rcptExempt=c=>{const n=normT(coCfg().n).toLowerCase();return !!n&&normT(c||'').toLowerCase().includes(n)};")
rep('The driver is not from CSL — a photo', 'The driver is not from the company — a photo'); rep('السائق ليس من CSL — يجب', 'السائق ليس من الشركة — يجب')
rep('<title>Azones</title>', '<title>' + cfg['title'].replace('<', '') + '</title>'); rep('name="apple-mobile-web-app-title" content="Azones"', 'name="apple-mobile-web-app-title" content="' + cfg['title'].replace('"', '') + '"')
left = [w for w in ('CSL', 'BURAYMAN', 'بريمان', 'Nims', 'saddam', 'abuwafa', 'waleed', 'Jeddah Yard', 'TR457567', 'jobfjbkjkvkyublnriny') if w in t]
if left: sys.exit('still in the copy: ' + ', '.join(left))
(out / 'index.html').write_text(t, encoding='utf8')

m = json.loads((root / 'manifest.webmanifest').read_text(encoding='utf8')); m['id'] = '/' + name + '/'; m['name'] = m['short_name'] = cfg['title']
(out / 'manifest.webmanifest').write_text(json.dumps(m, ensure_ascii=False, indent=2), encoding='utf8')
s = (root / 'sw.js').read_text(encoding='utf8'); assert "const C = 'yard-shell-v7';" in s and 'k.filter(x => x !== C)' in s
(out / 'sw.js').write_text(s.replace("const C = 'yard-shell-v7';", f"const C = 'copy-{name}-v1';").replace('k.filter(x => x !== C)', f"k.filter(x => x !== C && x.startsWith('copy-{name}-'))"), encoding='utf8')
for f in ('icon-192.png', 'icon-512.png', 'icon-maskable-512.png', 'logo.svg', 'bg-car.webp', 'bg-warehouse.webp', 'privacy.html', 'azone-whatsapp-extension.zip'): shutil.copy(root / f, out / f)
print('ready:', out)
