#!/usr/bin/env python3
"""Zieht alle Zeichenketten-Literale aus den Swift-Dateien (für die Übersetzung)."""
import glob, re, sys, json

def tokenize(src):
    out = []  # (start_idx, end_idx, text_with_{}, [exprs], multiline)
    i, n = 0, len(src)
    def read_string(i, multiline, raw_hashes):
        # i points right after opening quote(s)
        text, exprs = "", []
        while i < n:
            c = src[i]
            if multiline and src.startswith('"""' + '#'*raw_hashes, i):
                return i + 3 + raw_hashes, text, exprs
            if not multiline and c == '"' and src.startswith('"' + '#'*raw_hashes, i):
                return i + 1 + raw_hashes, text, exprs
            if c == '\\' and src.startswith('\\' + '#'*raw_hashes, i):
                j = i + 1 + raw_hashes
                if j < n and src[j] == '(':
                    depth, k = 1, j + 1
                    while k < n and depth:
                        if src[k] == '(':
                            depth += 1
                        elif src[k] == ')':
                            depth -= 1
                        elif src[k] == '"':
                            # nested literal
                            nm = src.startswith('"""', k)
                            k2, t2, e2 = read_string(k + (3 if nm else 1), nm, 0)
                            out.append((k, k2, t2, e2, nm))
                            k = k2
                            continue
                        k += 1
                    exprs.append(src[j+1:k-1])
                    text += "{}"
                    i = k
                    continue
                else:
                    text += src[i:j+1]
                    i = j + 1
                    continue
            text += c
            i += 1
        return i, text, exprs
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            i = src.find('\n', i)
            if i < 0: break
            continue
        if src.startswith('/*', i):
            i = src.find('*/', i) + 2
            continue
        hashes = 0
        j = i
        if c == '#':
            while j < n and src[j] == '#': j += 1
            hashes = j - i
            if j < n and src[j] == '"': i2 = j
            else:
                i += 1
                continue
        elif c == '"':
            i2 = i
        else:
            i += 1
            continue
        ml = src.startswith('"""', i2)
        end, text, exprs = read_string(i2 + (3 if ml else 1), ml, hashes)
        out.append((i, end, text, exprs, ml, hashes))
        i = end
    return out

if __name__ == "__main__":
    res = []
    for f in sorted(glob.glob('Regal/**/*.swift', recursive=True)) + sorted(glob.glob('RegalScanner/**/*.swift', recursive=True)):
        src = open(f).read()
        for tok in tokenize(src):
            start, end, text, exprs, ml = tok[:5]
            hashes = tok[5] if len(tok) > 5 else 0
            line = src.count('\n', 0, start) + 1
            ls = src.rfind('\n', 0, start) + 1
            ctx = src[ls:start][-40:].lstrip()
            res.append(dict(file=f, line=line, text=text, exprs=exprs, ml=ml, raw=hashes, ctx=ctx, start=start, end=end))
    json.dump(res, open(sys.argv[1], 'w'), ensure_ascii=False)
    print(len(res))
