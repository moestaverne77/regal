"""Lädt den Inhalt von website/dist per FTPS auf den Webserver. Aufruf: python3 website/build.py --upload

Überträgt nur, löscht nie etwas auf dem Server. Server, Benutzer und Ordner stehen in ~/.config/moestaverne-apps/ftp.json,
das Passwort liegt im Schlüsselbund. Beides gehört nicht ins öffentliche Repository. Neu eingeben: --ftp-setup
"""
import ftplib, json, os, re, ssl, subprocess, sys

CONFIG = os.path.expanduser("~/.config/moestaverne-apps/ftp.json")
SERVICE = "moestaverne-apps-ftp"
WORDPRESS = {"wp-config.php", "wp-login.php", "wp-admin", "wp-content", "wp-includes"}


class FTPS(ftplib.FTP_TLS):
    """Viele Server verlangen, dass die Datenverbindung dieselbe TLS-Sitzung benutzt. Das kann ftplib nicht von selbst."""
    def ntransfercmd(self, cmd, rest=None):
        conn, size = ftplib.FTP.ntransfercmd(self, cmd, rest)
        if self._prot_p:
            conn = self.context.wrap_socket(conn, server_hostname=self.host, session=self.sock.session)
        return conn, size


def password(user, host):
    r = subprocess.run(["security", "find-generic-password", "-s", SERVICE, "-a", f"{user}@{host}", "-w"],
                       capture_output=True, text=True)
    if r.returncode: return None
    text = r.stdout.rstrip("\n")
    # Passwörter mit Umlauten gibt der Schlüsselbund hexadezimal aus.
    if len(text) % 2 == 0 and re.fullmatch(r"[0-9a-f]+", text):
        try:
            decoded = bytes.fromhex(text).decode()
            if not decoded.isascii(): return decoded
        except UnicodeDecodeError: pass
    return text


def connect(host, user):
    secret = password(user, host)
    if secret is None: sys.exit("Kein Passwort im Schlüsselbund. Neu eingeben: python3 website/build.py --ftp-setup")
    try:
        ftp = FTPS(context=ssl.create_default_context(), timeout=30)
        ftp.connect(host, 21)
        ftp.login(user, secret)     # verschlüsselt die Verbindung vor dem Passwort
        ftp.prot_p()
        return ftp
    except ssl.SSLCertVerificationError as error:
        sys.exit(f"Das Zertifikat passt nicht zu „{host}“ ({error.verify_message}).\n"
                 "Nimm den FTP-Servernamen, den dein Hoster angibt, statt der eigenen Domain.")
    except ftplib.error_perm as error:
        if str(error).startswith("530"): sys.exit(f"Anmeldung abgelehnt: {error}\nNeu eingeben: python3 website/build.py --ftp-setup")
        sys.exit(f"Der Server bietet keine verschlüsselte Verbindung (FTPS) an: {error}")
    except OSError as error:
        sys.exit(f"Keine Verbindung zu „{host}“: {error}")


def names(ftp):
    try: found = ftp.nlst()
    except ftplib.error_perm as error:
        if str(error).startswith("550"): return set()     # leerer Ordner
        raise
    return {os.path.basename(n.rstrip("/")) for n in found} - {".", ".."}


def setup():
    print("Zugangsdaten für den Webserver. Sie bleiben auf diesem Mac.")
    host = re.sub(r"^\w+://|/.*$", "", input("FTP-Server: ").strip())
    user = input("Benutzer: ").strip()
    if not host or not user: sys.exit("Abgebrochen.")
    print("Das Passwort fragt jetzt der Schlüsselbund ab, zweimal und ohne es anzuzeigen.")
    if subprocess.run(["security", "add-generic-password", "-U", "-s", SERVICE, "-a", f"{user}@{host}", "-w"]).returncode:
        sys.exit("Das Passwort wurde nicht gespeichert.")
    ftp = connect(host, user)
    print(f"Angemeldet in „{ftp.pwd()}“. Dort liegt:", ", ".join(sorted(names(ftp))[:40]) or "nichts")
    folder = input("Ordner der Apps-Seite auf dem Server, z. B. /apps: ").strip()
    if not folder: sys.exit("Abgebrochen.")
    open_folder(ftp, folder)
    os.makedirs(os.path.dirname(CONFIG), exist_ok=True)
    with open(CONFIG, "w") as f: json.dump({"host": host, "user": user, "folder": folder}, f, indent=1)
    return ftp


def open_folder(ftp, folder):
    try: ftp.cwd(folder)
    except ftplib.error_perm: sys.exit(f"Den Ordner „{folder}“ gibt es auf dem Server nicht.")
    found = names(ftp)
    if found & WORDPRESS: sys.exit(f"In „{folder}“ liegt WordPress. Dort wird nichts hochgeladen, gemeint ist der Ordner apps.")
    if found and "site.js" not in found:
        print(f"„{folder}“ sieht nicht nach der Apps-Seite aus. Dort liegt:", ", ".join(sorted(found)[:20]))
        if input("Trotzdem hierhin hochladen? (ja/nein) ").strip().lower() != "ja": sys.exit("Abgebrochen.")


def upload(dist, new_setup=False):
    if new_setup or not os.path.exists(CONFIG):
        ftp = setup()
    else:
        with open(CONFIG) as f: c = json.load(f)
        ftp = connect(c["host"], c["user"])
        open_folder(ftp, c["folder"])
    files = [os.path.relpath(os.path.join(d, n), dist) for d, _, ns in os.walk(dist) for n in ns if not n.startswith(".")]
    # Seiten zuletzt, damit sie nie auf Bilder verweisen, die noch fehlen.
    files.sort(key=lambda p: (p.endswith(".html"), p))
    known = set()
    for number, path in enumerate(files, 1):
        remote = path.replace(os.sep, "/")
        parts = remote.split("/")[:-1]
        for depth in range(1, len(parts) + 1):
            folder = "/".join(parts[:depth])
            if folder in known: continue
            known.add(folder)
            try: ftp.mkd(folder)
            except ftplib.error_perm: pass      # gibt es schon
        local = os.path.join(dist, path)
        try:
            with open(local, "rb") as f: ftp.storbinary(f"STOR {remote}", f)
            try: size = ftp.size(remote)
            except ftplib.error_perm: size = None   # Diese Auskunft gibt nicht jeder Server.
        except (ftplib.Error, OSError) as error:
            sys.exit(f"\nAbgebrochen bei {remote}: {error}\nDie Seite ist erst zum Teil aktuell. Starte den Befehl noch einmal.")
        if size is not None and size != os.path.getsize(local):
            sys.exit(f"\n{remote} kam unvollständig an. Starte den Befehl noch einmal.")
        print(f"\r{number} von {len(files)} Dateien hochgeladen", end="", flush=True)
    try: ftp.quit()
    except (ftplib.Error, OSError): pass
    print("\nFertig: https://moestaverne.eu/apps/")
