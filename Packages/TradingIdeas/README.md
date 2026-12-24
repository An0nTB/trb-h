# TradingIdeas

Rechenlogik für den Reiter „Handelsideen“ (Doc 74, Doc 02 Nr. 89 bis 96). Henry rechnet, Claude schätzt ein:
Dieses Paket enthält alles, was Henry dabei selbst tut. Kein Netz, keine Oberfläche, keine Zahl aus dem Modell
ohne Prüfung.

| Teil | Typ | Aufgabe |
|---|---|---|
| Marktbild | `Marktbild.berechne` | Niveaus je Wert aus Tageskerzen oder aus der Handeingabe: Vortag, Pivot, mittlere Tagesspanne (ATR 14), Schnitte |
| Schema | `Ideenvorschlag`, `Handelsidee`, `Ideendatei` | Was Claude liefert, was Henry daraus annimmt, und die Datei dazu |
| Prüfung | `Ideenpruefung.pruefe` | macht aus Vorschlägen Ideen oder lehnt sie mit Gründen ab |
| Auflösung | `Ideenaufloesung.loese`, `.vonHand` | Ausgang je Idee aus Zeitkerzen oder von Hand, Ergebnis in R nach Kosten |
| Bilanz | `Ideenbilanz.berechne` | Trefferquote, Erwartungswert, Vergleich „umgekehrte Richtung“, Urteil der Probe (Kill-Kriterium) |
| Marktbild-Datei | `Marktbilddatei`, `Probemeldung` | Was die App für die Erweiterung bereitlegt, und was davon zu einem Zeitpunkt noch gilt (`sicht`) |
| Auftrag | `Ideenauftrag.lies` | Liest die Argumente von `speichere_handelsideen` nachsichtig: Fehler je Eintrag statt Abbruch |
| Ablage | `Ideenablage.wende` | Wendet einen Auftrag auf die Ideen-Datei an: streichen, annehmen, ablösen, „kein Trade“ vermerken |
| Speicher | `Ideenspeicher` | Liest beide Dateien und ändert die Ideen-Datei unter Sperre, geschrieben in einem Zug |

```swift
let bild = Marktbild.berechne(symbol: "DE40", klasse: .index, handelstag: tag, tageskerzen: kerzen, hand: niveaus)
let ergebnis = Ideenpruefung.pruefe(vorschlaege, bestand: datei.ideen, vergebeneKennungen: gestrichene,
                                    marktbilder: ["DE40": bild!], termine: wichtigeTermine, jetzt: Date())
// ergebnis.angenommen: [Handelsidee]; ergebnis.abgelehnt: je Vorschlag die Gründe, als Satz über `grund.text`;
// ergebnis.wiederholt: Vorschläge, die es als Idee schon gibt
let ausgang = Ideenaufloesung.loese(idee, kerzen: minutenkerzen, kosten: 2, kurseAb: beginnDerKurse,
                                    kurseBis: standDerKurse)
let bilanz = Ideenbilanz.berechne(ideen: datei.ideen, aufloesungen: ausgaenge, heute: heute)
// bilanz.probe.stand: .laeuft, .bestanden, .gekippt, .nichtAuswertbar; bilanz.probe.wartetAuf: offene Ideen
```

## Was im Marktbild steht

Hoch, Tief und Schluss des Vortags kommen aus der Handeingabe, sonst aus der letzten abgeschlossenen Tageskerze
vor dem Handelstag. Die Handeingabe trägt ihren Handelstag und gilt nur für ihn: Die Werte von gestern
überstimmen die Kerzen von heute nicht. Je Tag zählt eine Kerze; unbrauchbare (Tief oder Schluss nicht über null,
Hoch unter Tief) bleiben weg. Die mittlere Tagesspanne (ATR 14, ab 15 Kerzen; sonst die Spanne des Vortags) und
die Schnitte kommen aus den Kerzen, auch neben einer Handeingabe. Ausnahme: Liegt der letzte Kerzen-Schluss mehr
als ein Fünftel neben dem Schluss der Handeingabe, stehen die Kerzen in einem anderen Maßstab und zählen nicht.
Die Nacht-Spanne kommt als Paar aus einer Quelle: aus der Handeingabe, sobald sie dort einen Wert hat, sonst aus
den Kursen. Errechnete Werte (Pivot, Tagesspanne, Schnitte) sind auf zwei Nachkommastellen mehr gerundet, als die
Kurse des Vortags haben, höchstens zehn.

## Zwei Typen statt einem

`Ideenvorschlag` ist ungeprüft, `Handelsidee` gibt es nur als Ergebnis der Prüfung. Henry setzt dabei selbst:
Kennung (`2026-12-28-DE40-1`, kleinste freie Nummer), Annahmezeit (nächste volle Sekunde), Horizont (heute oder
Folgetag, nach deutscher Zeit), Wertklasse (aus dem Marktbild), spätesten Schluss (22:00 deutscher Zeit am
Handelstag, bei Krypto 24 Stunden nach der Annahme) und den Pflichtsatz.

In der Datei (`trading-buddy-handelsideen.json`, Format 1) stehen Kurse als Text (`"18532.5"`) und Zeiten als
Weltzeit in vollen Sekunden (`"2026-12-28T08:00:00Z"`). Gelesen wird ein Kurs als Text oder als JSON-Zahl; als
Text nur in eindeutiger Schreibweise: kein Komma, kein Tausenderzeichen, kein Exponent. Eine Zeit wird in genau
einer Schreibweise gelesen: `2026-12-28T09:00:00+01:00` oder mit `Z` am Ende; Sekundenbruchteile entfallen, eine
Zeit ohne Zeitzone ist ein Fehler. Lesen und Schreiben der Zeiten sind selbst ausgeschrieben, damit macOS und
Linux dieselben Texte annehmen. Ein neueres Format wird nicht geraten, sondern abgelehnt.

## Was die Prüfung ablehnt

Fremder Wert (kein Marktbild); anderer Handelstag als das Marktbild; Handelstag vorbei; Pflichtsatz, Begründung
oder „verfällt, wenn“ fehlen; Kurs nicht über null; Zeitfenster verkehrt, vor dem Handelstag, nach dem spätesten
Schluss oder schon abgelaufen; Stop oder Ziel auf der falschen Seite; Ziel 2 nicht hinter Ziel 1; Chance zu Risiko
unter 1,5; Stop weiter als eine Tagesspanne oder näher als ein Fünfzigstel davon; ein Niveau weiter als zwei
Tagesspannen vom Bezugskurs (letzter Kurs, sonst Vortagesschluss); Auslöser beim letzten Kurs schon erreicht;
wichtiger Termin im Zeitfenster (ab der Annahme) ohne Kennzeichnung; mehr als zwei Ideen je Wert und Handelstag.
Die Schwellen stehen in `Ideenpruefung.Grenzen`.

Ein Vorschlag, der einer vorhandenen Idee gleicht, wird weder angenommen noch abgelehnt: Er steht mit der Kennung
der Idee unter `wiederholt`, und die Idee bleibt, wie sie ist, auch ihr Zeitfenster. Gleich heißt: Wert,
Handelstag, Richtung, Bedingung, Auslöser, Stop und Ziel 1 stimmen überein, und die Zeitfenster überschneiden
sich. Sonst zählte die Bilanz denselben Trade doppelt. Zeitfenster, die sich nur berühren, sind ein zweiter
Versuch und eine eigene Idee. Den Bestand und die Kennungen gestrichener Ideen übergibt der Aufrufer bei jedem
Aufruf (`bestand`, `vergebeneKennungen`); vergebene Kennungen werden nicht neu vergeben.

## Zwei Dateien, je ein Schreiber (H2)

Im Export-Ordner liegen zwei Dateien der Handelsideen. `trading-buddy-marktbild.json` schreibt nur die App
(ab Paket H3): Marktbild je Wert, wichtige Termine, Schalter der Funktion und Stand der Probe.
`trading-buddy-handelsideen.json` schreibt nur die Erweiterung über das Werkzeug `speichere_handelsideen`. So
überschreibt keiner den anderen. Die Erweiterung rechnet selbst kein Marktbild; `Marktbilddatei.sicht` siebt nur
aus, was nicht mehr gilt: ein Marktbild für einen vergangenen Handelstag, Tageskerzen, die nicht 1 bis 5
Kalendertage vor dem Handelstag enden (Krypto 1 bis 2), einen doppelten Wert und einen letzten Kurs, der älter
als 30 Minuten ist oder keinen Zeitpunkt hat (dann misst die Prüfung am Vortagesschluss).

`Ideenablage.wende` arbeitet einen Auftrag in fester Reihenfolge ab: erst Streichungen, dann die Vorschläge, dann
die Absagen („kein Trade“). Ändern lässt sich eine Idee nur, bis sie feststeht (`Handelsidee.festAb`: die
Eröffnung oder der Beginn ihres Zeitfensters, je nachdem, was zuerst eintritt, in vollen Sekunden). Ein Vorschlag
mit `ersetzt` löst die genannte Idee nur ab, wenn er selbst die Prüfung besteht; die alte steht danach mit ihrer
Kennung unter `gestrichen`. Eine Absage gilt nur, solange für Wert und Tag keine Idee steht. Derselbe Auftrag ein
zweites Mal ändert nichts. Ist die Funktion ausgeschaltet oder die Probe gekippt, nimmt `wende` nichts an und
ändert nichts (`Bericht.sperre`).

`Ideenspeicher.aendere` liest, rechnet und schreibt unter zwei Sperren (im Prozess und per `flock` auf dem
Ordner) und schreibt in einem Zug. Eine unlesbare Ideen-Datei oder eine aus einem neueren Format wird nie
überschrieben.

## Wie die Auflösung rechnet

1 R ist der geplante Abstand vom Auslöser zum Stop. Es zählen nur Kerzen ab dem Beginn der Idee
(`Handelsidee.beginn`: Beginn des Zeitfensters, frühestens die Annahme), die bis zum Stand der Kurse (`kurseBis`)
vollständig sind. Die Kurse müssen vom Beginn der Idee an vorliegen (`kurseAb`), sonst gibt es kein Urteil: Die
Idee kann vorher unbemerkt ausgelöst worden sein. Überschneiden sich zwei dieser Kerzen (zwei Längen gemischt,
eine Kerze doppelt), gibt es ebenfalls kein Urteil: Die Reihenfolge ihrer Kurse steht dann nicht fest. Eröffnet
eine Kerze schon hinter dem Auslöser, gilt ihre Eröffnung als Einstieg; liegt der am Stop oder am Ziel oder
dahinter, ist die Idee „übersprungen“ und zählt wie nicht ausgelöst.

Wo die Reihenfolge in einer Kerze unbekannt ist, gilt die schlechtere Lesart: Ein berührter Stop zählt in der
Auslöse-Kerze immer, und trifft eine spätere Kerze Stop und Ziel, zählt der Stop. Wo die Reihenfolge feststeht,
zählt sie: Das Ziel zählt in der Auslöse-Kerze, wenn der Stop unberührt ist und der Einstieg ihre Eröffnung war,
der Kurs durch den Auslöser weiter zum Ziel lief (Ausbruch) oder die Kerze am Ziel oder dahinter schließt (der
Schluss ist ihr letzter Kurs). Eine spätere Kerze, die schon am Ziel eröffnet, ist ein Ziel, auch wenn sie danach
den Stop reißt. Hinter dem Stop gilt die Eröffnung als Ausstieg, hinter dem Ziel nur das Ziel. Ohne Stop und Ziel
endet die Idee zum letzten Kurs vor dem spätesten Schluss.

`nil` heißt: noch nicht entschieden oder aus diesen Kerzen nicht zu entscheiden; dann bleibt `vonHand`. Endgültig
ist `nil` erst, wenn `kurseAb` den Beginn der Idee abdeckt und `kurseBis` ihren spätesten Schluss erreicht hat:
Dann liegt keine Kerze im Zeitfenster, oder Kerzen überschneiden sich.

## Probe und Kill-Kriterium (Doc 02 Nr. 95)

Es zählen die ersten 50 ausgelösten Ideen mit Handelstag bis 31.03.2027, über alle Werte zusammen. Erwartungswert
nach Kosten bei null oder darunter: `gekippt`, der Reiter zeigt keine Einstiege mehr. Unter 30 ausgelösten Ideen
nach dem Stichtag: `nichtAuswertbar`. War „hoch“ nicht besser als „niedrig“, entfällt die Konfidenz
(`widerlegt`); der Vergleich braucht je Stufe fünf ausgelöste Ideen. Beide Vergleiche rechnen auf zwölf
Nachkommastellen, damit kein Urteil am Rest einer Division hängt (dreimal ein Drittel ist als `Decimal` nicht
genau eins).

Ein Urteil gibt es erst, wenn keine offene Idee die Stichprobe mehr ändern kann; bis dahin läuft die Probe weiter
und nennt die Zahl dieser Ideen (`wartetAuf`). Ist die Stichprobe voll, sind das offene Ideen, die in der Folge
(Handelstag, Beginn der Idee, Kennung) vor ihrer letzten stehen; nach dem Stichtag alle offenen bis zum Stichtag.
Sonst kippte die Probe am Nachmittag und bestünde am Abend. Länger als sieben Kalendertage nach ihrem Handelstag
hält keine Idee das Urteil auf (`Probe.fristOffen`).

## Grenzen

- Die Schwellen in `Ideenpruefung.Grenzen` (darunter der Mindestabstand des Stops, ein Fünfzigstel der
  Tagesspanne), der Schutz gegen fremde Kursmaßstäbe im Marktbild (ein Fünftel), `Probe.mindestJeStufe` und
  `Probe.fristOffen` sind Richtwerte, nicht belegt.
- Kerzen müssen in den Kursen des gehandelten Werts stehen und dürfen sich nicht überschneiden (eine Quelle, jede
  Zeit einmal). Eine Überschneidung irgendwo zwischen Beginn der Idee und Stand der Kurse nimmt der Idee das
  Urteil aus Kerzen, auch wenn sie erst nach dem Ausgang liegt. Kerzen eines anderen Werts rechnet der Aufrufer
  um und kennzeichnet sie (`naeherung`).
- Den Beginn der Kurse nennt der Aufrufer (`kurseAb`). Eine Lücke mitten in den Kursdaten erkennt das Paket nicht.
- Die schlechtere Lesart drückt das Ergebnis der Ideen und hebt damit den Vergleich „umgekehrte Richtung“.
- Das Urteil der Probe wird jedes Mal aus den Daten gerechnet und nicht gespeichert: Wird eine Idee erst nach der
  Frist von sieben Tagen aufgelöst, kann sich ein schon gefälltes Urteil noch ändern.
- Gibt es zu einer Idee mehrere Auflösungen, zählt die letzte der Liste. `vonHand` prüft nicht, ob der Zeitpunkt
  zur Idee passt; wann die Hand-Auflösung angeboten wird, entscheidet der Aufrufer.
- Termine prüft das Paket nur im Zeitfenster der Auslösung, nicht für die Haltezeit bis zum Schluss.
- Eine Idee für einen späteren Handelstag gilt erst ab seiner Eröffnung, wenn das Marktbild sie nennt
  (`Marktbild.eroeffnung`, die App kennt sie aus dem Paket TradingClock). Nennt es keine, darf die Idee ab 00:00
  ihres Handelstags gelten; ob der Markt dann offen ist, prüft das Paket nicht.
- „Verfällt, wenn“ ist freier Text und wird nicht ausgewertet. Eine vorhandene Idee ersetzt nur ein Vorschlag,
  der ihre Kennung in `ersetzt` nennt (`Ideenablage`). Ohne `ersetzt` meldet die Prüfung nur die Wiederholung;
  das gilt auch für denselben Plan mit einem anderen, sich überschneidenden Zeitfenster: Das neue Fenster wird
  nicht übernommen.
- Die Kennung enthält den Namen des Werts (auch „/“) und taugt nicht als Dateiname. Begründung und „verfällt,
  wenn“ dürfen höchstens 500 Zeichen haben (`Grenzen.maxTextlaenge`, Richtwert).
- Die Ideen-Datei wächst: Alte Ideen, Absagen und gestrichene Ideen werden in H2 nicht ausgedünnt.
- Krypto handelt durch: Derselbe Plan mit dem Handelstag danach gilt als Wiederholung, solange sich die Fenster
  überschneiden. Die Grenze „zwei je Wert und Handelstag“ zählt aber je Handelstag; über Mitternacht können so
  bis zu vier verschiedene Krypto-Ideen in dasselbe Zeitfenster fallen.
- „Derselbe Auftrag ändert beim zweiten Mal nichts“ gilt für Aufträge, die in `streichen` und `ersetzt` nur
  Kennungen aus dem Bestand nennen. Kennungen sind vorhersagbar; nennt ein Auftrag eine, die er selbst erst
  anlegt, trifft der zweite Aufruf die neue Idee. Von zwei Absagen für denselben Wert und Tag gilt die erste.
- Die Prüfung vergleicht den Namen eines Werts genau (nur Leerraum am Rand fällt weg). Die Erweiterung zeigt
  Namen einzeilig, mit „/“ statt „|“ und höchstens 40 Zeichen: Wer die Marktbild-Datei schreibt (H3), nennt
  Werte deshalb einzeilig, ohne „|“ und mit höchstens 40 Zeichen, sonst lässt sich der Wert nicht ansprechen.
- Die Sperre auf dem Ordner (`flock`) wirkt nur, wo der Datenträger Sperren kennt; sonst gilt allein die Sperre
  im Prozess. Die Zeitgrenzen der Marktbild-Datei (30 Minuten für den letzten Kurs, 5 und 2 Kalendertage für
  Tageskerzen) sind Richtwerte, nicht belegt.

Tests: `swift test` in diesem Ordner (Linux und macOS). Alle Daten in den Tests sind erfunden. Die CI lässt sie
zusätzlich in einer zweiten Zeitzone laufen (`TZ=America/St_Johns`), weil Handelstag und Schluss in deutscher
Zeit gelten und das nicht an der Zeitzone des Rechners hängen darf.
