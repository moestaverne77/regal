#!/usr/bin/env python3
"""Erzeugt die String-Kataloge (Localizable.xcstrings) und umhüllt Nicht-SwiftUI-Zeichenketten mit String(localized:)."""
import glob, itertools, json, re, runpy, sys, os

S = '/tmp/claude-0/s/909826848324/scratchpad/'
lits = json.load(open(S + 'lits.json'))
T, SKIP, EXTRA = {}, set(), {}
for f in sorted(glob.glob('tools/l10n/tr_*.py')):
    m = runpy.run_path(f)
    T.update(m.get('T', {}))
    SKIP |= set(m.get('SKIP', set()))
    EXTRA.update(m.get('EXTRA', {}))

A = re.compile(r'(Text|Button|Label|Section|Toggle|Picker|TextField|SecureField|Menu|LabeledContent|ContentUnavailableView|ProgressView|Stepper|DisclosureGroup|ShareLink|Link|TableColumn|GroupBox|NavigationLink|DatePicker|Slider)\($|\.(help|navigationTitle|navigationSubtitle|alert|confirmationDialog|accessibilityLabel|accessibilityValue|accessibilityHint)\($')

ESC = re.compile(r'\\(u\{[0-9a-fA-F]+\}|.)', re.S)
def unescape(s):
    def r(m):
        c = m.group(1)
        if c.startswith('u{'): return chr(int(c[2:-1], 16))
        return {'n': '\n', 't': '\t', 'r': '\r', '0': '\0', '"': '"', "'": "'", '\\': '\\'}.get(c, '\\' + c)
    return ESC.sub(r, s)

def process(text, ml):
    if ml:
        lines = text.split('\n')
        if lines and lines[0] == '': lines = lines[1:]
        indent = ''
        if lines and lines[-1].strip() == '':
            indent = lines[-1]
            lines = lines[:-1]
        lines = [l[len(indent):] if l.startswith(indent) else l.lstrip() for l in lines]
        text = '\n'.join(lines)
        text = text.replace('\\\n', '')
    return unescape(text)

def specs_for(n):
    if n == 0: return [()]
    choices = ['@', 'lld', 'lf'] if n <= 2 else (['@', 'lld'] if n <= 4 else ['@'])
    return list(itertools.product(choices, repeat=n))

PH = re.compile(r'\{(\d*)\}')
def fill(text, combo, positional):
    """Ersetzt {} / {n} durch Formatangaben."""
    cnt = [0]
    def r(m):
        if m.group(1): idx = int(m.group(1)) - 1
        else:
            idx = cnt[0]; cnt[0] += 1
        spec = combo[idx]
        return f"%{idx+1}${spec}" if positional else f"%{spec}"
    return PH.sub(r, text)

def esc_percent(text):
    # %% für echte Prozentzeichen (nicht vor Platzhaltern)
    return re.sub(r'%(?![@dlf0-9$])', '%%', text)

def entries():
    """(key_de_processed, translation, source_file)"""
    out = []
    for idx, tr in T.items():
        if tr is None: continue
        l = lits[idx]
        key = process(l['text'], l['ml'])
        out.append((key, tr, l['file'], idx))
    for key, tr in EXTRA.items():
        out.append((key, tr, 'Regal/EXTRA', None))
    return out

def catalog(target):
    strings = {}
    problems = []
    for key, tr, f, idx in entries():
        scanner = f.startswith('RegalScanner')
        if (target == 'scanner') != scanner and f != 'Regal/EXTRA': continue
        if target == 'scanner' and f == 'Regal/EXTRA': continue
        n = len(PH.findall(key))
        explicit_de = None
        if isinstance(tr, dict) and 'de' in tr:
            explicit_de = {'stringUnit': {'state': 'translated', 'value': tr['de']}}
            tr = tr['en']
        trs = tr if isinstance(tr, dict) else None
        base = tr if not trs else trs['other']
        n_tr = len(set(m for m in PH.findall(base))) if any(PH.findall(base)) and all(PH.findall(base)) else len(PH.findall(base))
        if len(PH.findall(base)) != n and not all(PH.findall(base)):
            problems.append(f"Platzhalter {idx}: {key!r} -> {base!r}")
        if '%' in key.replace('{}', ''):
            problems.append(f"Prozentzeichen {idx}: {key!r}")
        for combo in specs_for(n):
            k = esc_percent(fill(key, combo, False))
            if trs:
                if n == 1 and combo[0] == 'lld':
                    val = {'variations': {'plural': {
                        'one': {'stringUnit': {'state': 'translated', 'value': esc_percent(fill(trs['one'], combo, True))}},
                        'other': {'stringUnit': {'state': 'translated', 'value': esc_percent(fill(trs['other'], combo, True))}}}}}
                else:
                    val = {'stringUnit': {'state': 'translated', 'value': esc_percent(fill(trs['other'], combo, True))}}
            else:
                val = {'stringUnit': {'state': 'translated', 'value': esc_percent(fill(base, combo, True))}}
            if k in strings and strings[k]['localizations']['en'] != val:
                if 'variations' in strings[k]['localizations']['en']:
                    continue                      # Plural-Variante gewinnt
                if 'variations' not in val:
                    problems.append(f"Konflikt {idx}: {k!r}")
                    continue
            strings[k] = {'localizations': {'en': val}}
            if explicit_de: strings[k]['localizations']['de'] = explicit_de
    return {'sourceLanguage': 'de', 'strings': dict(sorted(strings.items())), 'version': '1.0'}, problems

def contained(i):
    l = lits[i]
    for j in CONT.get(l['file'], []):
        o = lits[j]
        if o['start'] < l['start'] and l['end'] <= o['end']: return True
    return False

CONT = {}
for j, l in enumerate(lits): CONT.setdefault(l['file'], []).append(j)

def wrap_plan():
    plan = {}
    skipped_nested = []
    for idx in T:
        if idx in SKIP or T[idx] is None: continue
        l = lits[idx]
        if A.search(l['ctx']): continue
        if contained(idx):
            skipped_nested.append(idx); continue
        plan.setdefault(l['file'], []).append(idx)
    return plan, skipped_nested

if __name__ == '__main__':
    mode = sys.argv[1]
    if mode == 'catalog':
        for target, path in (('app', 'Regal/Localizable.xcstrings'), ('scanner', 'RegalScanner/Localizable.xcstrings')):
            cat, problems = catalog(target)
            json.dump(cat, open(path, 'w'), ensure_ascii=False, indent=2, sort_keys=False)
            print(path, len(cat['strings']), 'Schlüssel')
            for p in problems: print('  !', p)
    elif mode == 'wrap':
        plan, nested = wrap_plan()
        print('verschachtelt übersprungen:', nested)
        total = 0
        for f, idxs in plan.items():
            src = open(f).read()
            for idx in sorted(idxs, key=lambda i: -lits[i]['start']):
                l = lits[idx]
                s, e = l['start'], l['end']
                src = src[:s] + 'String(localized: ' + src[s:e] + ')' + src[e:]
                total += 1
            open(f, 'w').write(src)
        print('umhüllt:', total)
    elif mode == 'plan':
        plan, nested = wrap_plan()
        print('verschachtelt übersprungen:', nested)
        print(sum(len(v) for v in plan.values()), 'Umhüllungen in', len(plan), 'Dateien')
