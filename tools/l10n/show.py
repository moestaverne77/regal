import json,re,sys
S='/tmp/claude-0/s/909826848324/scratchpad/'
lits=json.load(open(S+'lits.json')); keep=json.load(open(S+'keep.json'))
A=re.compile(r'(Text|Button|Label|Section|Toggle|Picker|TextField|SecureField|Menu|LabeledContent|ContentUnavailableView|ProgressView|Stepper|DisclosureGroup|ShareLink|Link|TableColumn|GroupBox|NavigationLink|DatePicker|Slider)\($|\.(help|navigationTitle|navigationSubtitle|alert|confirmationDialog|accessibilityLabel|accessibilityValue|accessibilityHint)\($')
want=sys.argv[1:]
for i in keep:
    l=lits[i]
    if not any(w in l['file'] for w in want): continue
    t=l['text'].replace('\n','⏎')
    if len(t)>110: t=t[:110]+'…'
    auto='A' if A.search(l['ctx']) else 'B'
    c=l['ctx'][-28:] if auto=='B' else ''
    print(f"{i}|{l['line']}|{auto}|{c}|{t}")
