#!/usr/bin/env python3
"""Trägt neue EXTRA-Übersetzungen (tr_*.py) in Regal/Localizable.xcstrings ein, ohne den Katalog neu zu erzeugen.
Schon vorhandene Schlüssel bleiben unverändert. Aufruf aus dem Projektordner: python3 tools/l10n/add_extra.py"""
import glob, itertools, json, re, runpy

PATH = 'Regal/Localizable.xcstrings'
PH = re.compile(r'\{(\d*)\}')

def specs_for(n):
    if n == 0: return [()]
    choices = ['@', 'lld', 'lf'] if n <= 2 else (['@', 'lld'] if n <= 4 else ['@'])
    return list(itertools.product(choices, repeat=n))

def fill(text, combo, positional):
    cnt = [0]
    def r(m):
        idx = int(m.group(1)) - 1 if m.group(1) else cnt[0]
        if not m.group(1): cnt[0] += 1
        return f"%{idx+1}${combo[idx]}" if positional else f"%{combo[idx]}"
    return PH.sub(r, text)

def esc(text):
    return re.sub(r'%(?![@dlf0-9$])', '%%', text)

cat = json.load(open(PATH))
extra = {}
for f in sorted(glob.glob('tools/l10n/tr_*.py')):
    extra.update(runpy.run_path(f).get('EXTRA', {}))
added = 0
for key, tr in extra.items():
    for combo in specs_for(len(PH.findall(key))):
        k = esc(fill(key, combo, False))
        if k in cat['strings']: continue
        cat['strings'][k] = {'localizations': {'en': {'stringUnit': {'state': 'translated', 'value': esc(fill(tr, combo, True))}}}}
        added += 1
json.dump(cat, open(PATH, 'w'), ensure_ascii=False, indent=2, sort_keys=False)
print(added, 'Einträge ergänzt,', len(cat['strings']), 'Schlüssel gesamt')
