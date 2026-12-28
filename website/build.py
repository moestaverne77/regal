#!/usr/bin/env python3
"""Erzeugt die statische Apps-Seite nach dist/ (zum Hochladen per FTP).
Aufruf:  python3 website/build.py            -> website/dist
         python3 website/build.py --base /apps   (Standard; Ordner auf dem Server)
Inhalte stehen oben in APPS; Status (bald/online) und Links dort ändern, neu bauen, hochladen."""
import html, json, os, shutil, sys

BASE = "/apps"
if "--base" in sys.argv: BASE = sys.argv[sys.argv.index("--base") + 1].rstrip("/")
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "dist")

SITE = "Apps von Moestaverne"
PAYPAL = "https://paypal.me/moestaverne"
HOME = "https://www.moestaverne.eu/"
IMPRESSUM = "https://www.moestaverne.eu/impressum/"   # <- echte Impressum-URL eintragen
YEAR = "2026"

APPS = [
 dict(slug="regal", name="Regal", accent=("#2563eb", "#7c3aed"), glyph="books.vertical",
  slogan="Dein virtuelles Regal für alles, was du sammelst.",
  short="Bücher, LPs, CDs, DVDs, Spiele und Brettspiele als schönes 3D-Regal. Per Strichcode erfassen, bewerten, verleihen und verkaufen.",
  intro="Regal ist dein virtuelles Regal für Bücher, Schallplatten, CDs, DVDs, Blu-rays, Videospiele, Brettspiele, Sammelkarten und mehr. Du erfasst Artikel per Strichcode, Titelsuche oder von Hand, siehst sie als Regal mit Buchrücken, Cover-Ansicht, Liste oder drehbarem 3D-Objekt und behältst im Blick, was verliehen, gesucht oder zu verkaufen ist. Regal läuft ohne Konto und ohne Tracking, deine Sammlung bleibt bei dir und gleicht sich auf Wunsch über iCloud ab.",
  platforms="Mac (macOS 26 oder neuer), iPhone und iPad", price="Kostenlos", version="1.2.13",
  features=[("Schnell erfassen","Strichcode per Kamera (oder das iPhone als Scanner für den Mac), Titelsuche oder von Hand. Sammelkarten lassen sich auf dem iPhone per Kamera erkennen."),
            ("Ein Regal, viele Ansichten","Regal mit Buchrücken, Cover-Raster, Liste, Tabelle und 3D-Regal. Große Ansicht mit drehbarem Objekt, auch für DVD- und Blu-ray-Hüllen."),
            ("Daten aus vielen Quellen","Cover und Angaben ohne Anmeldung, mit kostenlosen Zugängen zusätzlich Spiele, Filme, LEGO, Comics und Preise. Ein Einrichtungsassistent führt Schritt für Schritt."),
            ("Verleihen, wünschen, verkaufen","Verleih mit Erinnerung, Wunschliste mit Zielpreis, Marktwert und Verkaufshilfe, Inserate bei eBay und Discogs."),
            ("Auswerten und sichern","Statistik mit Wert im Zeitverlauf, Export als Tabelle, PDF und Webseite, verschlüsseltes Backup zwischen Mac und iPhone."),
            ("Deine Daten bleiben bei dir","Kein Konto, kein Tracking. Abgleich zwischen den Geräten optional über iCloud. Deutsch und Englisch.")],
  shots=[("shelf-grid","Das Regal im Cover-Raster"),("shelf-3d","3D-Regal mit Schallplatten"),("book-viewer","Große 3D-Ansicht mit Angaben"),
         ("table-filters","Tabelle mit Spaltensuche und Sortierung"),("sell-search","Verkaufssuche mit Preisvergleich"),("statistics","Statistik mit Wert im Zeitverlauf")],
  icon="regal/icon.png",
  buttons=[dict(label="Für iPhone und iPad", sub="im App Store", url="https://apps.apple.com/de/app/id6843759386", kind="primary"),
           dict(label="Für den Mac laden", sub="kostenlos, direkt von GitHub", url="https://github.com/moestaverne77/regal/releases/latest", kind="primary"),
           dict(label="Mac App Store", sub="wird bald veröffentlicht", url=None, kind="soon")],
  links=[("Quelltext und Releases","https://github.com/moestaverne77/regal"),("Datenschutz","https://github.com/moestaverne77/regal/blob/main/PRIVACY.md")]),
 dict(slug="spaceglance", name="SpaceGlance", accent=("#0ea5e9", "#16a34a"), glyph="square.grid.3x3",
  slogan="Sieh auf einen Blick, was Speicherplatz belegt.",
  short="SpaceGlance zeigt, was auf deinem Mac Platz braucht, hilft beim Aufräumen, findet Dubletten und entfernt Apps vollständig. Kostenlos, Quellcode einsehbar.",
  intro="SpaceGlance liest ein Laufwerk oder einen Ordner ein und zeigt, was wie viel Platz belegt: als Kacheln, in Spalten und nach Dateiarten. Das Fenster „Aufräumen“ sammelt typische Platzfresser, das Fenster „Dubletten“ findet doppelte Dateien, und beim Löschen einer App findet SpaceGlance auch die zugehörigen Dateien. Für ein vollständiges Ergebnis braucht die App den Festplattenvollzugriff. Sie liest dafür Namen und Größen der Dateien, nur die Dublettensuche vergleicht auch Inhalte. Nichts davon verlässt deinen Mac. Ins Netz geht SpaceGlance nur, um auf GitHub nach Updates zu suchen und sie nach deiner Bestätigung zu laden; die Suche beim Start lässt sich abschalten. Zugriff auf deine Fotos erfragt macOS erst, wenn du ein Foto löschen willst. Auf Deutsch und Englisch, kostenlos, mit einsehbarem Quellcode (MIT-Lizenz mit Commons Clause), signiert und von Apple notarisiert.",
  platforms="Mac (macOS 27 oder neuer)", price="Kostenlos, Quellcode einsehbar", version="1.5.0",
  features=[("Kachelansicht und Ordnerliste","Jede Datei als Fläche in ihrer Größe, daneben alle Ordner nach Größe sortiert. Ein Doppelklick vergrößert."),
            ("Spaltenansicht","Ordner nebeneinander wie im Finder, das Größte immer oben. So kommst du Schritt für Schritt zu den Platzfressern."),
            ("Dateiarten","Ein Klick zeigt nur die Dateien dieser Art, vergrößert auf die ganze Fläche, auch einzelne Dateien in der Fotomediathek."),
            ("Speicherbalken","Zeigt, wie voll das Volume ist und welche Dateiarten es füllen. Ein Klick auf „Nicht eingelesen“ erklärt, was fehlt."),
            ("Aufräumen","Time-Machine-Schnappschüsse, Installationsdateien, Xcode-Daten, Caches, Protokolle, Gerätebackups und Papierkorb. Nichts ist vorausgewählt."),
            ("Dubletten finden","Dateien ab 1 MB mit genau gleichem Inhalt, auch wenn sie anders heißen. Von jeder Gruppe bleibt mindestens eine erhalten."),
            ("Fotos","Einzelne Fotos in der Fotos-App zeigen oder löschen und sehen, wie viel unter „Zuletzt gelöscht“ noch Platz belegt."),
            ("Apps vollständig entfernen","Zeigt Einstellungen, Caches und Container einer App. Vorausgewählt ist nur, was eindeutig dazugehört."),
            ("Mehrere Fenster","Verschiedene Ordner oder Laufwerke gleichzeitig ansehen, jedes in einem eigenen Fenster."),
            ("Direkt handeln","Laufwerk oder Ordner hineinziehen, Vorschau mit der Leertaste, im Finder zeigen."),
            ("Sicher löschen","Dateien kommen in den Papierkorb. Der Inhalt von Apps und Fotomediathek ist geschützt."),
            ("Updates in der App","Neue Versionen werden nach deiner Bestätigung installiert, Signatur und Notarisierung vorher geprüft.")],
  shots=[("overview","Kachelansicht, Ordnerliste, Dateiarten und Speicherbalken"),("columns","Spaltenansicht, in jeder Spalte das Größte oben"),("cleanup","Aufräumen: Xcode-Zwischendaten und Caches"),("duplicates","Dubletten: Gruppen gleicher Dateien"),("remove-app","Zugehörige Dateien beim Entfernen einer App")],
  icon="spaceglance/icon.png",
  buttons=[dict(label="Download für den Mac", sub="kostenlos, von GitHub", url="https://github.com/moestaverne77/SpaceGlance/releases/latest", kind="primary")],
  links=[("Anleitung","https://github.com/moestaverne77/SpaceGlance/blob/main/docs/Hilfe.md"),("Versionsverlauf","https://github.com/moestaverne77/SpaceGlance/blob/main/CHANGELOG.md"),("Quelltext und Releases","https://github.com/moestaverne77/SpaceGlance")]),
 dict(slug="nucleon", name="Nucleon", accent=("#ea580c", "#db2777"), glyph="text.cursor",
  slogan="Ein Editor für den Mac.",
  short="Nucleon ist ein Texteditor für den Mac.",
  intro="Nucleon ist ein Editor für den Mac mit Mehrfachauswahl und mehreren Cursorn. Diese Beschreibung wird vor der Veröffentlichung ergänzt.",
  platforms="Mac", price="Kostenlos, Trinkgeld optional", version="1.0",
  features=[("Mehrere Cursor","Tippen, Löschen und Eingabe an mehreren Stellen gleichzeitig."),("Alle Vorkommen","Alle Treffer eines Begriffs auf einmal auswählen und ändern.")],
  shots=[], icon=None, buttons=[dict(label="Im Mac App Store", sub="wird bald veröffentlicht", url=None, kind="soon")], links=[]),
 dict(slug="sd-flasher", name="SD-Flasher", accent=("#059669", "#0891b2"), glyph="sdcard",
  slogan="Images sicher auf SD-Karten schreiben.",
  short="SD-Flasher kopiert Image-Dateien auf SD-Karten, mit Prüfung am Ende. Für den Mac.",
  intro="SD-Flasher schreibt Image-Dateien auf SD-Karten und prüft das Ergebnis. Diese Beschreibung wird noch ergänzt.",
  platforms="Mac (Apple silicon)", price="Kostenlos", version="1.0",
  features=[("Image auf Karte schreiben","Wähle eine Image-Datei und die Karte und schreibe sie sicher."),("Notarisiert","Die App ist signiert und von Apple notarisiert, sie startet ohne Warnung.")],
  shots=[], icon=None,
  buttons=[dict(label="Download für den Mac", sub="kostenlos, von GitHub", url="https://github.com/moestaverne77/sd-flasher/releases/latest", kind="primary")],
  links=[("Quelltext und Releases","https://github.com/moestaverne77/sd-flasher")]),
]
# Neues aus Regal 1.3.1 und 1.4: erst online stellen, wenn 1.4.0 im Store ist. Bauen mit  python3 website/build.py --regal-140
if "--regal-140" in sys.argv:
    regal = APPS[0]
    regal["version"] = "1.4.0"
    regal["features"] += [
        ("Mit Freunden teilen","Deine Sammlung oder eine Auswahl über iCloud zum Ansehen freigeben. Freunde stöbern darin und fragen Ausleihen an. Zuerst auf iPhone und iPad, der Mac folgt."),
        ("Artikel senden","Einzelne oder mehrere Artikel per AirDrop, Nachrichten oder Mail schicken, ohne Preise, Standort und Notizen."),
        ("Platte fotografieren","LPs und CDs am Cover oder an der Rückseite erkennen, auch ältere Pressungen über die Katalognummer."),
        ("Sechs Sammelkartenspiele","Magic, Pokémon, Disney Lorcana, Yu-Gi-Oh!, One Piece und Riftbound finden, auf iPhone und iPad auch per Foto.")]

# Optionale Überschreibungen aus apps.json (Texte der anderen Apps), falls vorhanden.
ov = os.path.join(HERE, "apps.json")
if os.path.exists(ov):
    for slug, d in json.load(open(ov)).items():
        for a in APPS:
            if a["slug"] == slug: a.update(d)

for a in APPS:   # Icon automatisch nehmen, wenn assets-src/<slug>/icon.png liegt
    if not a.get("icon") and os.path.exists(os.path.join(HERE, "assets-src", a["slug"], "icon.png")): a["icon"] = a["slug"] + "/icon.png"

e = html.escape
def url(p): return f"{BASE}/{p}".replace("//", "/") if p else f"{BASE}/"

CSS = """
:root{--bg:#fbfaf7;--fg:#1c1b19;--mut:#6b675f;--card:#fff;--line:#e8e4dc;--a1:#2563eb;--a2:#7c3aed;--r:22px}
:root[data-theme=dark]{--bg:#121110;--fg:#f2efe9;--mut:#a39d92;--card:#1c1a18;--line:#2e2b27}
@media(prefers-color-scheme:dark){:root:not([data-theme=light]){--bg:#121110;--fg:#f2efe9;--mut:#a39d92;--card:#1c1a18;--line:#2e2b27}}
*{box-sizing:border-box}html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--fg);font:17px/1.6 -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",system-ui,sans-serif}
a{color:inherit}.wrap{max-width:1080px;margin:0 auto;padding:0 24px}
header.top{display:flex;align-items:center;justify-content:space-between;padding:22px 0}
.brand{font-weight:700;letter-spacing:-.02em;text-decoration:none;font-size:19px}
.brand span{background:linear-gradient(135deg,#2563eb,#db2777);-webkit-background-clip:text;background-clip:text;color:transparent}
nav a{margin-left:20px;text-decoration:none;color:var(--mut);font-size:15px}nav a:hover{color:var(--fg)}
.theme{margin-left:20px;border:1px solid var(--line);background:var(--card);color:var(--mut);border-radius:999px;padding:4px 12px;font:inherit;font-size:14px;cursor:pointer}
.hero{padding:56px 0 40px}.hero h1{font-size:clamp(34px,6vw,60px);line-height:1.05;letter-spacing:-.035em;margin:0 0 18px;max-width:14em}
.hero p{font-size:clamp(18px,2.2vw,22px);color:var(--mut);max-width:34em;margin:0}
.grid{display:grid;gap:20px;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));margin:18px 0 56px}
.card{display:flex;flex-direction:column;gap:14px;background:var(--card);border:1px solid var(--line);border-radius:var(--r);padding:26px;text-decoration:none;transition:transform .18s,box-shadow .18s}
.card:hover{transform:translateY(-3px);box-shadow:0 14px 34px rgba(0,0,0,.10)}
.tile{width:68px;height:68px;border-radius:16px;display:grid;place-items:center;color:#fff;font-weight:800;font-size:30px;background:linear-gradient(135deg,var(--a1),var(--a2));overflow:hidden;flex:none}
.tile img{width:100%;height:100%;object-fit:cover}
.card h2{margin:0;font-size:24px;letter-spacing:-.02em}.card .slogan{margin:-6px 0 0;font-weight:600}
.card p{margin:0;color:var(--mut);font-size:16px}.meta{margin-top:auto;display:flex;gap:8px;flex-wrap:wrap;align-items:center}
.pill{font-size:13px;border:1px solid var(--line);border-radius:999px;padding:2px 10px;color:var(--mut)}.pill.soon{color:#b45309;border-color:#f3c98b;background:rgba(245,158,11,.10)}
.pill.ok{color:#047857;border-color:#a7e3c9;background:rgba(16,185,129,.10)}
.support{display:flex;gap:24px;align-items:center;justify-content:space-between;flex-wrap:wrap;background:linear-gradient(135deg,rgba(37,99,235,.10),rgba(219,39,119,.10));border:1px solid var(--line);border-radius:var(--r);padding:30px;margin:10px 0 60px}
.support h2{margin:0 0 6px;font-size:24px;letter-spacing:-.02em}.support p{margin:0;color:var(--mut);max-width:36em}
.btn{display:inline-flex;flex-direction:column;align-items:flex-start;gap:1px;text-decoration:none;border-radius:14px;padding:12px 20px;font-weight:600;line-height:1.25;background:var(--fg);color:var(--bg);border:1px solid var(--fg)}
.btn small{font-weight:400;opacity:.78;font-size:13px}.btn.soon{background:transparent;color:var(--mut);border:1px dashed var(--line);cursor:default}
.btn.paypal{background:#ffc439;color:#111;border-color:#ffc439}.btns{display:flex;gap:12px;flex-wrap:wrap;margin:26px 0}
.app-hero{display:flex;gap:26px;align-items:center;padding:34px 0 8px;flex-wrap:wrap}.app-hero .tile{width:112px;height:112px;border-radius:26px;font-size:50px}
.app-hero h1{margin:0;font-size:clamp(34px,5vw,52px);letter-spacing:-.03em;line-height:1.05}.app-hero p{margin:6px 0 0;color:var(--mut);font-size:20px}
.facts{display:flex;gap:10px;flex-wrap:wrap;margin:6px 0 0}.lead{font-size:19px;max-width:40em}
h2.sec{font-size:28px;letter-spacing:-.02em;margin:48px 0 16px}
.feat{display:grid;gap:16px;grid-template-columns:repeat(auto-fit,minmax(290px,1fr))}.feat div{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:20px 22px}
.feat h3{margin:0 0 4px;font-size:18px}.feat p{margin:0;color:var(--mut);font-size:16px}
.shots{display:grid;gap:18px;grid-template-columns:repeat(auto-fit,minmax(320px,1fr))}
figure{margin:0}figure img{width:100%;height:auto;border-radius:14px;border:1px solid var(--line);display:block}figcaption{color:var(--mut);font-size:14px;margin-top:6px}.shots img{cursor:zoom-in;transition:transform .15s}.shots img:hover{transform:scale(1.015)}.shots img:focus-visible{outline:3px solid var(--a1,#2563eb);outline-offset:3px}
.lb{position:fixed;inset:0;z-index:50;background:rgba(0,0,0,.86);display:flex;align-items:center;justify-content:center;padding:24px}.lb[hidden]{display:none}
.lb figure{max-width:min(96vw,1400px);max-height:94vh;display:flex;flex-direction:column;align-items:center}.lb figure img{max-width:100%;max-height:calc(94vh - 40px);width:auto;cursor:default;border-radius:12px}.lb figcaption{color:#e5e7eb;margin-top:10px;text-align:center}
.lb button{position:absolute;background:rgba(255,255,255,.14);color:#fff;border:0;border-radius:999px;width:46px;height:46px;font-size:30px;line-height:1;cursor:pointer}.lb button:hover{background:rgba(255,255,255,.28)}
.lbx{top:16px;right:16px}.lbp{left:14px;top:50%}.lbn{right:14px;top:50%}
.links a{margin-right:18px}footer{border-top:1px solid var(--line);margin-top:64px;padding:28px 0 44px;color:var(--mut);font-size:15px;display:flex;gap:18px;flex-wrap:wrap;justify-content:space-between}
footer a{margin-right:16px}.prose{max-width:42em}.prose h2{margin-top:34px}
@media(max-width:560px){nav a{margin-left:12px}.theme{margin-left:12px}}
"""
JS = """(function(){var r=document.documentElement,k='theme',s=localStorage.getItem(k);if(s)r.dataset.theme=s;
var b=document.getElementById('theme');function lab(){var t=r.dataset.theme;b.textContent=t==='dark'?'Dunkel':t==='light'?'Hell':'Auto'}
if(b){lab();b.onclick=function(){var t=r.dataset.theme,n=!t?'light':t==='light'?'dark':'';if(n){r.dataset.theme=n;localStorage.setItem(k,n)}else{delete r.dataset.theme;localStorage.removeItem(k)}lab()}}})();
(function(){var im=[].slice.call(document.querySelectorAll('.shots img'));if(!im.length)return;var i=0,o=document.createElement('div');o.className='lb';o.hidden=true;o.setAttribute('role','dialog');o.setAttribute('aria-modal','true');
o.innerHTML='<button class="lbx" aria-label="Schließen">&times;</button><button class="lbp" aria-label="Zurück">&#8249;</button><button class="lbn" aria-label="Weiter">&#8250;</button><figure><img alt=""><figcaption></figcaption></figure>';document.body.appendChild(o);
var pic=o.querySelector('img'),cap=o.querySelector('figcaption'),last;
function show(n){i=(n+im.length)%im.length;pic.src=im[i].src;pic.alt=im[i].alt;cap.textContent=im[i].alt+'  ('+(i+1)+'/'+im.length+')'}
function open(n){last=document.activeElement;show(n);o.hidden=false;document.body.style.overflow='hidden';o.querySelector('.lbx').focus()}
function close(){o.hidden=true;document.body.style.overflow='';if(last)last.focus()}
im.forEach(function(g,n){g.tabIndex=0;g.setAttribute('role','button');g.onclick=function(){open(n)};g.onkeydown=function(e){if(e.key==='Enter'||e.key===' '){e.preventDefault();open(n)}}});
o.onclick=function(e){if(e.target===o||e.target.className==='lbx')close();else if(e.target.className==='lbp')show(i-1);else if(e.target.className==='lbn')show(i+1)};
document.addEventListener('keydown',function(e){if(o.hidden)return;if(e.key==='Escape')close();else if(e.key==='ArrowLeft')show(i-1);else if(e.key==='ArrowRight')show(i+1)});
})();"""

def tile(a, big=False):
    st = f"--a1:{a['accent'][0]};--a2:{a['accent'][1]}"
    inner = f'<img src="{url("img/"+a["icon"])}" alt="">' if a.get("icon") else e(a["name"][0])
    return f'<div class="tile" style="{st}" aria-hidden="true">{inner}</div>'

def page(title, desc, body, path, accent=None):
    # Appseiten zeigen ihr Symbol im Browser-Tab, Startseite und Datenschutz das der Domain.
    fav = "".join(f'<link rel="{rel}" href="{url("img/"+path+"/"+f)}"{x}>' for rel, f, x in
                  (("icon", "favicon.png", ' type="image/png" sizes="64x64"'), ("apple-touch-icon", "touch.png", ""))
                  if path and os.path.exists(os.path.join(HERE, "assets-src", path, f)))
    st = f' style="--a1:{accent[0]};--a2:{accent[1]}"' if accent else ""
    return f"""<!doctype html><html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{e(title)}</title><meta name="description" content="{e(desc)}"><meta name="color-scheme" content="light dark">
{fav}<link rel="stylesheet" href="{url('style.css')}"></head><body{st}>
<div class="wrap"><header class="top"><a class="brand" href="{url('')}"><span>Moestaverne</span> Apps</a>
<nav><a href="{url('')}#apps">Apps</a><a href="{url('')}#unterstuetzen">Unterstützen</a><a href="{HOME}">Startseite</a><button class="theme" id="theme" type="button" aria-label="Darstellung wechseln">Auto</button></nav></header>
{body}
<footer><div><a href="{IMPRESSUM}">Impressum</a><a href="{url('datenschutz/')}">Datenschutz</a></div><div>© {YEAR} Moestaverne</div></footer></div>
<script src="{url('site.js')}"></script></body></html>"""

def index():
    cards = ""
    for a in APPS:
        soon = all(b["kind"] == "soon" for b in a["buttons"])
        pill = '<span class="pill soon">Wird bald veröffentlicht</span>' if soon else '<span class="pill ok">Verfügbar</span>'
        cards += f'''<a class="card" href="{url(a["slug"]+"/")}" style="--a1:{a["accent"][0]};--a2:{a["accent"][1]}">{tile(a)}
<div><h2>{e(a["name"])}</h2></div><p class="slogan">{e(a["slogan"])}</p><p>{e(a["short"])}</p>
<div class="meta">{pill}<span class="pill">{e(a["platforms"])}</span></div></a>'''
    body = f'''<section class="hero"><h1>Apps, die sich einfach bedienen lassen.</h1><p>Kleine, sorgfältig gebaute Programme für Mac und iPhone. Ohne Konto, ohne Tracking, kostenlos.</p></section>
<section id="apps"><div class="grid">{cards}</div></section>
<section class="support" id="unterstuetzen"><div><h2>Wenn dir eine App gefällt</h2><p>Alle Apps sind kostenlos. Wenn sie dir nützen, freue ich mich über einen Kaffee. Das hilft mir, sie weiterzuentwickeln.</p></div>
<a class="btn paypal" href="{PAYPAL}" rel="noopener">Per PayPal unterstützen<small>paypal.me/moestaverne</small></a></section>'''
    return page(SITE, "Mac- und iPhone-Apps von Moestaverne: Regal, SpaceGlance, Nucleon, SD-Flasher.", body, "")

def app_page(a):
    btns = ""
    for b in a["buttons"]:
        if b["url"]: btns += f'<a class="btn" href="{e(b["url"])}" rel="noopener">{e(b["label"])}<small>{e(b["sub"])}</small></a>'
        else: btns += f'<span class="btn soon" aria-disabled="true">{e(b["label"])}<small>{e(b["sub"])}</small></span>'
    feats = "".join(f"<div><h3>{e(t)}</h3><p>{e(d)}</p></div>" for t, d in a["features"])
    shots = ""
    if a["shots"]:
        shots = '<h2 class="sec">Screenshots</h2><div class="shots">' + "".join(
            f'<figure><img loading="lazy" src="{url("img/"+a["slug"]+"/"+n+".webp")}" alt="{e(c)}"><figcaption>{e(c)}</figcaption></figure>' for n, c in a["shots"]) + "</div>"
    links = "".join(f'<a href="{e(u)}" rel="noopener">{e(t)}</a>' for t, u in a["links"])
    body = f'''<section class="app-hero">{tile(a)}<div><h1>{e(a["name"])}</h1><p>{e(a["slogan"])}</p></div></section>
<div class="facts"><span class="pill">{e(a["platforms"])}</span><span class="pill">{e(a["price"])}</span><span class="pill">Version {e(a["version"])}</span></div>
<div class="btns">{btns}</div><p class="lead">{e(a["intro"])}</p>
<h2 class="sec">Funktionen</h2><div class="feat">{feats}</div>{shots}
<p class="links" style="margin-top:34px">{links}</p>
<section class="support" id="unterstuetzen" style="margin-top:44px"><div><h2>{e(a["name"])} unterstützen</h2><p>{e(a["name"])} ist kostenlos. Ein Kaffee hilft mir bei der Weiterentwicklung.</p></div>
<a class="btn paypal" href="{PAYPAL}" rel="noopener">Per PayPal unterstützen<small>paypal.me/moestaverne</small></a></section>'''
    return page(f'{a["name"]} · {SITE}', a["short"], body, a["slug"], a["accent"])

def privacy():
    body = '''<div class="prose"><section class="hero" style="padding-bottom:10px"><h1 style="font-size:clamp(30px,5vw,46px)">Datenschutz dieser Webseite</h1></section>
<p>Diese Seite ist statisch und setzt <strong>keine Cookies</strong>, nutzt <strong>keine Statistik- oder Werbedienste</strong> und lädt <strong>keine Schriften oder Skripte von Dritten</strong>. Die Wahl der Darstellung (Hell/Dunkel) speichert dein Browser lokal, sie wird nicht übertragen.</p>
<h2>Server-Protokolle</h2><p>Beim Aufruf speichert der Webserver des Hosters technisch notwendige Daten, etwa die IP-Adresse, Datum und Uhrzeit sowie die aufgerufene Seite, kurzzeitig in Protokolldateien. Sie dienen dem sicheren Betrieb der Seite und werden nicht mit anderen Daten zusammengeführt.</p>
<h2>Externe Links</h2><p>Links zu GitHub, dem App Store und PayPal verlassen diese Seite. Dort gelten die Datenschutzbestimmungen der jeweiligen Anbieter.</p>
<h2>Datenschutz der Apps</h2><p>Die Hinweise zu den Apps stehen auf deren Seiten. Regal erhebt keine Daten über dich, siehe <a href="https://github.com/moestaverne77/regal/blob/main/PRIVACY.md">Datenschutzerklärung von Regal</a>. SpaceGlance überträgt nichts über deine Dateien. Es sucht nur auf GitHub nach Updates (beim Start abschaltbar) und lädt sie nach deiner Bestätigung. Für die Anzeige von „Zuletzt gelöscht“ liest es auf deinem Mac eine kurzlebige Kopie der Fotos-Datenbank. SD-Flasher sendet keine eigenen Daten; nur die abschaltbare Updatesuche ruft die öffentliche Release-Seite auf GitHub ab, wobei GitHub deine IP-Adresse sieht.</p>
<h2>Verantwortlich</h2><p>Siehe <a href="''' + IMPRESSUM + '''">Impressum</a>.</p></div>'''
    return page("Datenschutz · " + SITE, "Datenschutz dieser Webseite", body, "datenschutz")

def main():
    if os.path.exists(OUT): shutil.rmtree(OUT)
    os.makedirs(OUT)
    w = lambda p, s: (os.makedirs(os.path.dirname(os.path.join(OUT, p)), exist_ok=True), open(os.path.join(OUT, p), "w").write(s))
    w("index.html", index()); w("style.css", CSS); w("site.js", JS); w("datenschutz/index.html", privacy())
    for a in APPS: w(f'{a["slug"]}/index.html', app_page(a))
    shutil.copytree(os.path.join(HERE, "assets-src"), os.path.join(OUT, "img"))
    open(os.path.join(OUT, "robots.txt"), "w").write("User-agent: *\nAllow: /\n")
    print("fertig:", OUT, "Basis", BASE)
main()
if "--upload" in sys.argv or "--ftp-setup" in sys.argv:
    if BASE != "/apps": sys.exit("Hochgeladen wird nur die Seite für /apps, ohne --base.")
    import upload
    upload.upload(OUT, new_setup="--ftp-setup" in sys.argv)
