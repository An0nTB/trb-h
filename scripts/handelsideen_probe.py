#!/usr/bin/env python3
"""Probe der Handelsideen-Werkzeuge am gebauten Server (CI und von Hand).

Aufruf: handelsideen_probe.py <Pfad zu trading-buddy-mcp> <Export-Ordner> [Wert]

Der Export-Ordner enthält die Exportdatei und das Beispiel-Marktbild aus
`tb-export --beispielmarktbild <Wert>` (erfundener Krypto-Wert, Vortag 105 / 95 / 100).
Die Probe spricht mit dem Server wie Claude Desktop (JSON-RPC über die Standardein- und -ausgabe) und prüft:
Werkzeugliste und Kennzeichen, Marktbild, annehmen, derselbe Auftrag noch einmal, streichen, ablehnen,
"kein Trade", unlesbare Einträge, und dass im Ordner nur die Ideen-Datei (und die Statusdatei der Erweiterung)
dazukommt und sonst nichts geändert ist.
Alle Daten sind erfunden. Ende mit 0, wenn alles stimmt, sonst mit 1 und der Liste der Abweichungen.
"""
import datetime
import hashlib
import json
import os
import re
import signal
import subprocess
import sys

PFLICHTSATZ = "Einschätzungen von Claude sind keine Anlageberatung und können falsch sein."
IDEEN = "trading-buddy-handelsideen.json"
MARKTBILD = "trading-buddy-marktbild.json"
STATUS = "trading-buddy-erweiterung.json"

fehler = []


def pruefe(bedingung, text):
    print(("  ok      " if bedingung else "  FEHLER  ") + text)
    if not bedingung:
        fehler.append(text)


class Server:
    def __init__(self, programm, ordner):
        umgebung = dict(os.environ, TB_EXPORT_DIR=ordner)
        self.prozess = subprocess.Popen([programm], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=umgebung)
        self.nummer = 0

    def sende(self, nachricht):
        self.prozess.stdin.write((json.dumps(nachricht, ensure_ascii=False) + "\n").encode("utf-8"))
        self.prozess.stdin.flush()

    def frage(self, methode, parameter=None):
        self.nummer += 1
        nachricht = {"jsonrpc": "2.0", "id": self.nummer, "method": methode}
        if parameter is not None:
            nachricht["params"] = parameter
        self.sende(nachricht)
        while True:
            zeile = self.prozess.stdout.readline()
            if not zeile:
                raise RuntimeError(f"Der Server hat sich bei {methode} beendet.")
            antwort = json.loads(zeile)
            if antwort.get("id") == self.nummer:
                if "error" in antwort:
                    raise RuntimeError(f"{methode}: {antwort['error']}")
                return antwort["result"]

    def werkzeug(self, name, argumente):
        ergebnis = self.frage("tools/call", {"name": name, "arguments": argumente})
        text = "\n".join(teil.get("text", "") for teil in ergebnis.get("content", []))
        return text, bool(ergebnis.get("isError", False))

    def ende(self):
        self.prozess.stdin.close()
        try:
            self.prozess.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.prozess.kill()


def pruefsummen(ordner):
    summen = {}
    for name in sorted(os.listdir(ordner)):
        with open(os.path.join(ordner, name), "rb") as datei:
            summen[name] = hashlib.sha256(datei.read()).hexdigest()
    return summen


def zeit(zeitpunkt):
    return zeitpunkt.strftime("%Y-%m-%dT%H:%M:%S+00:00")


def idee(wert, handelstag, jetzt, **anders):
    eintrag = {
        "symbol": wert, "handelstag": handelstag, "richtung": "long", "art": "ausbruch", "bedingung": "steigtAuf",
        "ausloeser": "101", "stop": "99.5", "ziel1": "104",
        "gueltigVon": zeit(jetzt + datetime.timedelta(hours=1)),
        "gueltigBis": zeit(jetzt + datetime.timedelta(hours=3)),
        "begruendung": "Erfundene Probe: Ausbruch über den Vortagesschluss.",
        "verfaelltWenn": "der Kurs unter 99 fällt", "konfidenz": "niedrig", "hinweis": PFLICHTSATZ,
    }
    eintrag.update(anders)
    return eintrag


def laufe(programm, ordner, wert):
    vorher = pruefsummen(ordner)
    pruefe(MARKTBILD in vorher, "Das Beispiel-Marktbild liegt im Ordner")
    pruefe(IDEEN not in vorher, "Vor der Probe gibt es keine Ideen-Datei")
    server = Server(programm, ordner)
    start = server.frage("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                        "clientInfo": {"name": "probe", "version": "1"}})
    pruefe("serverInfo" in start, "Der Server meldet sich")
    server.sende({"jsonrpc": "2.0", "method": "notifications/initialized"})

    print("Werkzeugliste")
    werkzeuge = {w["name"]: w for w in server.frage("tools/list")["tools"]}
    pruefe("hole_marktbild" in werkzeuge and "speichere_handelsideen" in werkzeuge, "Beide Werkzeuge stehen in der Liste")
    schreibend = sorted(n for n, w in werkzeuge.items() if not w.get("annotations", {}).get("readOnlyHint", False))
    pruefe(schreibend == ["speichere_handelsideen"], f"Nur speichere_handelsideen ist nicht „nur lesend“: {schreibend}")
    kennzeichen = werkzeuge.get("speichere_handelsideen", {}).get("annotations", {})
    pruefe(kennzeichen.get("destructiveHint") is False, "speichere_handelsideen ist als nicht zerstörend gekennzeichnet")
    felder = werkzeuge.get("speichere_handelsideen", {}).get("inputSchema", {}).get("properties", {})
    pruefe(sorted(felder) == ["ideen", "keinTrade", "streichen"], f"Das Schema nennt die drei Listen: {sorted(felder)}")
    vorlage = server.frage("prompts/get", {"name": "handelsideen", "arguments": {"wert": wert}})
    pruefe(f"hole_marktbild mit symbol={wert}" in json.dumps(vorlage, ensure_ascii=False), "Vorlage „Handelsideen“ nennt den Wert")

    print("Marktbild")
    text, istFehler = server.werkzeug("hole_marktbild", {})
    pruefe(not istFehler, "hole_marktbild antwortet ohne Fehler")
    kopf = re.search(r"^## " + re.escape(wert) + r" \(krypto\), Handelstag (\d{4}-\d{2}-\d{2})$", text, re.M)
    pruefe(kopf is not None, "Das Marktbild nennt den Wert mit Handelstag")
    if kopf is None:
        print(text)
        server.ende()
        return
    handelstag = kopf.group(1)
    for stueck in ["# Henry · Marktbild für Handelsideen", "Vortag: Hoch 105, Tief 95, Schluss 100. Quelle: Handeingabe.",
                   "Pivot 100, R1 105, R2 110, S1 95, S2 90.", "vom Auslöser zum Stop mindestens 0.2 und höchstens 10",
                   "0 von 2 Ideen für diesen Wert und Handelstag stehen.", "## Ideen, die stehen\nKeine.",
                   "## So übergibst du Ideen (speichere_handelsideen)", "## Rezept für die Handelsideen (Henry)",
                   "Probe, noch nicht bewertet", PFLICHTSATZ]:
        pruefe(stueck in text, f"Marktbild enthält: {stueck[:70]!r}")
    text, istFehler = server.werkzeug("hole_marktbild", {"symbol": "gibtesnicht"})
    pruefe(istFehler and "WERT FEHLT" in text and f"Vorhanden: {wert}." in text, "Ein fremder Wert ergibt WERT FEHLT")

    print("Annehmen")
    jetzt = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    auftrag = {"ideen": [idee(wert, handelstag, jetzt)]}
    kennung = f"{handelstag}-{wert}-1"
    text, istFehler = server.werkzeug("speichere_handelsideen", auftrag)
    pruefe(not istFehler and "# Henry · Handelsideen gespeichert" in text, "Die Idee ist gespeichert")
    pruefe("Angenommen 1, davon als neue Fassung 0" in text and kennung in text, f"Die Antwort nennt die Kennung {kennung}")
    pruefe("änderbar bis" in text, "Die Idee ist noch änderbar")
    pruefe(PFLICHTSATZ in text, "Die Antwort trägt den Pflichtsatz")
    nachAnnahme = pruefsummen(ordner)
    pruefe(IDEEN in nachAnnahme, "Die Ideen-Datei liegt im Ordner")
    with open(os.path.join(ordner, IDEEN), encoding="utf-8") as datei:
        inhalt = json.load(datei)
    pruefe([i["id"] for i in inhalt["ideen"]] == [kennung], "Die Datei enthält genau diese Idee")
    erste = inhalt["ideen"][0] if inhalt["ideen"] else {}
    pruefe(erste.get("ausloeser") == "101" and erste.get("stop") == "99.5" and erste.get("ziel1") == "104",
           "Kurse stehen als Text und unverändert in der Datei")
    pruefe(erste.get("hinweis") == PFLICHTSATZ and erste.get("klasse") == "krypto", "Pflichtsatz und Wertklasse setzt Henry")

    print("Derselbe Auftrag noch einmal")
    text, istFehler = server.werkzeug("speichere_handelsideen", auftrag)
    pruefe(not istFehler and "# Henry · Handelsideen: nichts geändert" in text, "Der zweite Aufruf ändert nichts")
    pruefe("schon vorhanden 1" in text and f"gleicht der Idee {kennung}" in text, "Der Vorschlag gilt als schon vorhanden")
    pruefe(pruefsummen(ordner)[IDEEN] == nachAnnahme[IDEEN], "Die Ideen-Datei ist Byte für Byte dieselbe")
    text, _ = server.werkzeug("hole_marktbild", {"symbol": wert.lower()})
    pruefe(f"| {kennung} |" in text and "1 von 2 Ideen" in text, "hole_marktbild zeigt die Idee und den belegten Platz")

    print("Listen als Text, Ablehnung, unlesbarer Eintrag")
    verpackt = {"ideen": json.dumps([idee(wert, handelstag, jetzt, stop="102"), {"symbol": wert},
                                     idee("FREMDCOIN", handelstag, jetzt)])}
    text, istFehler = server.werkzeug("speichere_handelsideen", verpackt)
    pruefe(not istFehler and "nichts geändert" in text, "Abgelehnte Vorschläge ändern die Datei nicht")
    pruefe("abgelehnt 2" in text and "Der Stop liegt nicht auf der Verlustseite des Auslösers." in text,
           "Der Stop auf der falschen Seite ist mit Grund abgelehnt")
    pruefe("Für diesen Wert gibt es kein Marktbild." in text, "Ein Wert ohne Marktbild ist abgelehnt")
    pruefe("nicht lesbar 1" in text and "ideen, Eintrag 2: Das Feld „handelstag“ fehlt." in text,
           "Der unlesbare Eintrag steht mit Stelle und Feld da")
    pruefe(pruefsummen(ordner)[IDEEN] == nachAnnahme[IDEEN], "Die Ideen-Datei ist weiter dieselbe")
    text, istFehler = server.werkzeug("speichere_handelsideen", {})
    pruefe(istFehler and "LEERER AUFTRAG" in text, "Ein leerer Auftrag ist ein Fehler und speichert nichts")

    print("Streichen und „kein Trade“")
    text, istFehler = server.werkzeug("speichere_handelsideen", {
        "streichen": [{"kennung": kennung, "grund": "Probe beendet."}, {"kennung": "gibt-es-nicht"}],
        "keinTrade": [{"symbol": wert, "handelstag": handelstag, "grund": "Probe: kein Niveau in Reichweite."}]})
    pruefe(not istFehler and "gestrichen 1" in text and f"- {kennung}: gestrichen." in text, "Die Idee ist gestrichen")
    pruefe("- gibt-es-nicht: Eine Idee mit dieser Kennung gibt es nicht." in text, "Eine fremde Kennung ist benannt")
    pruefe("kein Trade vermerkt 1" in text, "„Kein Trade“ ist vermerkt")
    with open(os.path.join(ordner, IDEEN), encoding="utf-8") as datei:
        inhalt = json.load(datei)
    pruefe(inhalt["ideen"] == [] and [g["idee"]["id"] for g in inhalt["gestrichen"]] == [kennung],
           "Die gestrichene Idee bleibt in der Datei vermerkt")
    pruefe([k["symbol"] for k in inhalt["keinTrade"]] == [wert], "Die Absage steht in der Datei")
    text, _ = server.werkzeug("hole_marktbild", {})
    pruefe("## Kein Trade vermerkt" in text and "0 von 2 Ideen" in text, "hole_marktbild zeigt die Absage und freie Plätze")
    server.ende()

    print("Ordner")
    nachher = pruefsummen(ordner)
    neu = sorted(set(nachher) - set(vorher))
    pruefe(IDEEN in neu and set(neu) <= {IDEEN, STATUS},
           f"Dazugekommen sind nur die Ideen-Datei und die Statusdatei der Erweiterung: {neu}")
    geaendert = sorted(n for n in vorher if nachher.get(n) != vorher[n] and n != STATUS)
    pruefe(geaendert == [], f"Keine andere Datei ist geändert oder gelöscht: {geaendert}")


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    wert = sys.argv[3] if len(sys.argv) > 3 else "PROBECOIN"
    if hasattr(signal, "alarm"):
        signal.alarm(60)
    laufe(sys.argv[1], sys.argv[2], wert)
    if fehler:
        print(f"\n{len(fehler)} Abweichungen:")
        for zeile in fehler:
            print(f"- {zeile}")
        return 1
    print("\nProbe der Handelsideen bestanden.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
