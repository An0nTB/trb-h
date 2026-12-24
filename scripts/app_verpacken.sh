#!/bin/bash
# Verpackt Henry für Testerinnen und Tester: die App im Release-Modus als DMG und ZIP, dazu den
# Connector als .mcpb für Claude Desktop, einzeln und als Kopie in der App (Contents/Resources). Läuft nur auf dem Mac (Xcode 27, XcodeGen, Swift).
# Ergebnis in build/verteilung/, dazu PAKETVERSIONEN.txt mit den Versionen der fremden Pakete in dieser Fassung.
# Dasselbe Skript nutzt .github/workflows/release.yml.
#
# Signierung und Notarisierung steuern Umgebungsvariablen; Namen, Team-ID und Schlüssel stehen
# nie im Repository (Doc 51):
#   HENRY_SIGNIERUNG      Identität „Developer ID Application: …“ (Name oder SHA-1, siehe
#                         `security find-identity -v -p codesigning`). Leer: ad-hoc signiert,
#                         dann muss die Testerin die App einmal in den Systemeinstellungen freigeben.
#   HENRY_NOTAR_PROFIL    Profil aus `xcrun notarytool store-credentials`. Leer: keine Notarisierung.
#                         Vor dem Bau fragt das Skript bei Apple an, ob das Konto notarisieren darf.
#   HENRY_NOTAR_KEYCHAIN  Schlüsselbund mit dem Profil, nur wenn nicht der Anmelde-Schlüsselbund (CI).
#   HENRY_VERSION         Versionsnummer der App (MARKETING_VERSION), etwa 0.2.0. Pflicht, sobald signiert
#                         wird, und nie kleiner als das höchste Tag v*: Tester ersetzen ihre App nur
#                         durch eine neuere, und der Update-Hinweis vergleicht nur diese Nummer.
#                         Ohne Signierung (Probebau) gilt die aus project.yml.
#   HENRY_BUILDNUMMER     Build-Nummer (CURRENT_PROJECT_VERSION). Leer: Zahl der Commits auf HEAD
#                         (git rev-list --count), die mit jedem Commit auf main steigt.
#   HENRY_APP_BEHALTEN    1: build/verteilung/Henry.app bleibt nach dem Verpacken liegen (release.yml prüft sie
#                         danach). Leer: Die lose App und der Bauordner werden am Ende entfernt, auch bei einem
#                         Abbruch; die App steckt im DMG und im ZIP.
#
# Aufruf: scripts/app_verpacken.sh
# Beispiel signiert: HENRY_VERSION=0.2.0 HENRY_SIGNIERUNG="Developer ID Application" HENRY_NOTAR_PROFIL=henry-notar scripts/app_verpacken.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ZIEL=build/verteilung
ABLEITUNG=build/release-derived
IDENT="${HENRY_SIGNIERUNG:-}"
PROFIL="${HENRY_NOTAR_PROFIL:-}"
ENTITLEMENTS=App/TradingBuddy-macOS.entitlements

if [ "$(uname)" != "Darwin" ]; then echo "Läuft nur auf dem Mac."; exit 1; fi
command -v xcodegen >/dev/null || { echo "XcodeGen fehlt: brew install xcodegen"; exit 1; }
if [ -n "$PROFIL" ] && [ -z "$IDENT" ]; then echo "Notarisierung braucht eine Developer-ID-Signierung (HENRY_SIGNIERUNG)."; exit 1; fi

# Nur eingecheckter Code kommt in die App (Tim 17.10.2026): Geänderte oder neue Dateien in den Ordnern, aus
# denen gebaut wird, brechen ab. So rutscht nichts Lokales (Testdateien, eigene Links) in eine Fassung.
UNSAUBER="$(git status --porcelain --untracked-files=all -- App Packages Connector Config project.yml)"
if [ -n "$UNSAUBER" ]; then
    echo "Im Repo-Ordner gibt es nicht eingecheckte Änderungen. Verpackt wird nur ein sauberer Stand:"
    echo "$UNSAUBER"
    exit 1
fi
# Ignorierte Dateien zeigt die Prüfung oben nicht. project.yml legt aber ganz App/Resources ins Bundle, und
# .gitignore ignoriert gerade Broker-Exporte (*.csv, *.pdf …): Ein Kontoauszug dort käme sonst mit in die App.
# Dasselbe gilt für die Quellordner der Pakete: Was ein Paket mit `.copy(…)` als Ressource mitgibt (Termine,
# Boersen), kopiert Xcode samt Inhalt ins Bundle.
# Erlaubt sind nur Reste, die auf jedem Mac entstehen, und die eigene Config/Local.xcconfig; in App/Resources
# und in den Quellordnern der Pakete nur .DS_Store (lassen XcodeGen und Xcodes Kopierschritt weg), denn alles
# andere dort käme mit ins Bundle.
IGNORIERT=""
while IFS= read -r -d '' zeile; do
    [[ "$zeile" == '!! '* ]] || continue
    pfad="${zeile#!! }"
    case "$pfad" in
        .DS_Store|*/.DS_Store) continue ;;
        App/Resources/*|Packages/*/Sources/*) ;;
        *xcuserdata/*|*.xcuserstate|*.xcscmblueprint) continue ;;
        build/*|*/build/*|DerivedData/*|*/DerivedData/*|.build/*|*/.build/*|.swiftpm/*|*/.swiftpm/*) continue ;;
        Config/Local.xcconfig) continue ;;
    esac
    IGNORIERT+="$pfad"$'\n'
done < <(git status --porcelain -z --ignored --untracked-files=all -- App Connector Config Packages/*/Sources)
if [ -n "$IGNORIERT" ]; then
    echo "In App, Connector, Config oder den Quellordnern der Pakete liegen von Git ignorierte Dateien, die mitverpackt werden könnten:"
    printf '%s' "$IGNORIERT"
    echo "Bitte verschieben, etwa nach ~/Henry-Privat, und erneut verpacken."
    exit 1
fi
# Signierte Fassungen nur vom aktuellen main (Lehre 06.10.2026); in GitHub Actions entscheidet release.yml.
if [ -n "$IDENT" ] && [ -z "${GITHUB_ACTIONS:-}" ]; then
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
        echo "HEAD ist $(git rev-parse --short HEAD), origin/main ist $(git rev-parse --short origin/main). Signiert wird nur der aktuelle main: git checkout main && git pull"
        exit 1
    fi
fi

# Version und Build-Nummer müssen bei jeder Fassung für Tester steigen (Doc 51, Abschnitt 6).
VORGABE="${HENRY_VERSION:-}"
if [ -n "$IDENT" ] && [ -z "$VORGABE" ]; then echo "Signierter Bau ohne HENRY_VERSION. Bitte eine neue Versionsnummer setzen, etwa HENRY_VERSION=0.2.0."; exit 1; fi
if [ -n "$VORGABE" ]; then
    [[ "$VORGABE" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "HENRY_VERSION ${VORGABE} ist keine Nummer wie 0.2.0."; exit 1; }
    # Als Zahl mit drei Stellen je Teil vergleichen (0.10.0 > 0.9.0); sort -V gibt es nicht überall.
    zahl() { local a b c; IFS=. read -r a b c <<< "$1"; echo $(( 10#$a * 1000000 + 10#${b:-0} * 1000 + 10#${c:-0} )); }
    HOECHSTE=""
    while read -r tag; do
        [[ "$tag" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || continue
        if [ -z "$HOECHSTE" ] || [ "$(zahl "$tag")" -gt "$(zahl "$HOECHSTE")" ]; then HOECHSTE="$tag"; fi
    done < <(git tag -l 'v*' | sed 's/^v//')
    if [ -n "$HOECHSTE" ] && [ "$(zahl "$VORGABE")" -lt "$(zahl "$HOECHSTE")" ]; then
        echo "HENRY_VERSION ${VORGABE} ist kleiner als das höchste Tag v${HOECHSTE}. Tester können keine ältere Version über eine neuere installieren."
        exit 1
    fi
fi
BUILDNUMMER="${HENRY_BUILDNUMMER:-}"
if [ -z "$BUILDNUMMER" ]; then
    if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then echo "Flacher Klon: Die Build-Nummer aus der Commit-Zahl wäre falsch. Bitte mit voller Historie auschecken oder HENRY_BUILDNUMMER setzen."; exit 1; fi
    BUILDNUMMER=$(git rev-list --count HEAD)
fi
[[ "$BUILDNUMMER" =~ ^[0-9]+$ ]] || { echo "Build-Nummer ${BUILDNUMMER} ist keine ganze Zahl."; exit 1; }

if [ -n "$IDENT" ]; then
    echo "Signierung: Developer ID ($IDENT)"
    SIGNATUR=(--force --options runtime --timestamp --sign "$IDENT")
else
    echo "Signierung: ad-hoc, ohne Developer ID. Tester müssen die App einmal unter Systemeinstellungen › Datenschutz & Sicherheit freigeben."
    SIGNATUR=(--force --options runtime --sign -)
fi
if [ -n "$PROFIL" ]; then
    echo "Notarisierung: Profil $PROFIL"
    # Zugang zum Notar-Dienst, für die Vorabfrage und für jede Einreichung derselbe.
    NOTAR_ZUGANG=(--keychain-profile "$PROFIL")
    [ -n "${HENRY_NOTAR_KEYCHAIN:-}" ] && NOTAR_ZUGANG+=(--keychain "$HENRY_NOTAR_KEYCHAIN")
    # Vorabfrage: Sperrt Apple das Konto (22.12.2026: HTTP 403 „A required agreement is missing or has expired“), kam
    # das bisher erst nach Bau und Signatur heraus. `history` liest nur die Liste der bisherigen Einreichungen, reicht
    # nichts ein und dauert Sekunden. Ein Abbruch hier heißt: nichts gebaut, keine alten Pakete verschoben.
    NOTAR_ANTWORT="$(xcrun notarytool history "${NOTAR_ZUGANG[@]}" 2>&1)" && NOTAR_FREI=ja || NOTAR_FREI=nein
    case "$NOTAR_ANTWORT" in *"HTTP status code: "[45]*) NOTAR_FREI=nein ;; esac
    if [ "$NOTAR_FREI" != ja ]; then
        echo "Die Vorabfrage bei Apples Notar-Dienst ist mit dem Profil $PROFIL gescheitert. Es wurde nichts gebaut und nichts verschoben:"
        printf '%s\n' "$NOTAR_ANTWORT" | tail -n 5
        case "$NOTAR_ANTWORT" in
            *agreement*) echo "Im Apple-Entwicklerkonto ist eine Vereinbarung offen oder abgelaufen. Für die Notarisierung zählt das „Apple Developer Program License Agreement“: auf developer.apple.com/account anmelden und als Kontoinhaber (Account Holder) der aktuellen Fassung zustimmen. Apple übernimmt die Zustimmung nicht sofort; danach erneut verpacken." ;;
        esac
        exit 1
    fi
    echo "Notarisierung: Vorabfrage bei Apple in Ordnung."
else
    echo "Notarisierung: aus (HENRY_NOTAR_PROFIL leer)"
fi

# Reicht eine Datei bei Apple ein und bricht ab, wenn Apple sie nicht annimmt.
notarisieren() {
    local datei="$1" antwort status kennung
    antwort="$ZIEL/notar-$(basename "$1").json"
    echo "Notarisierung von $(basename "$datei") läuft, das dauert meist einige Minuten."
    xcrun notarytool submit "$datei" "${NOTAR_ZUGANG[@]}" --wait --output-format json > "$antwort" || true
    status=$(plutil -extract status raw -o - "$antwort" 2>/dev/null || echo "unbekannt")
    kennung=$(plutil -extract id raw -o - "$antwort" 2>/dev/null || echo "")
    echo "Notarisierung $(basename "$datei"): $status"
    if [ "$status" != "Accepted" ]; then
        cat "$antwort"
        [ -n "$kennung" ] && xcrun notarytool log "$kennung" "${NOTAR_ZUGANG[@]}" || true
        exit 1
    fi
}

# Fertige Pakete der letzten Fassung und den Ordner alt/ nicht löschen, sondern nach build/verteilung-alt/<Zeit>
# legen, ohne die .app, damit Spotlight nur eine Henry findet.
if compgen -G "$ZIEL/*.dmg" > /dev/null || compgen -G "$ZIEL/*.mcpb" > /dev/null || [ -d "$ZIEL/alt" ]; then
    ALT="build/verteilung-alt/$(date +%Y-%m-%d_%H%M%S)"
    mkdir -p "$ALT"
    for f in "$ZIEL"/*.dmg "$ZIEL"/*.zip "$ZIEL"/*.mcpb "$ZIEL"/SHA256SUMS.txt "$ZIEL"/PAKETVERSIONEN.txt "$ZIEL"/alt; do if [ -e "$f" ]; then mv "$f" "$ALT/"; fi; done
    echo "Vorige Pakete liegen in $ALT"
fi
rm -rf "$ZIEL" "$ABLEITUNG"
mkdir -p "$ZIEL"

# Nach dem Verpacken bleibt keine Henry.app im Projektordner: Spotlight findet jede, und der Programmstarter des
# Macs zeigt sie neben der installierten (24.12.2026 nach dem Bau von 0.3.2: drei „Henry“ mit denselben Daten).
# Weg kommen der Bauordner, die Bühne des DMG und die lose App. Läuft am Ende und bei jedem Abbruch.
aufraeumen() {
    rm -rf "$ABLEITUNG" "$ZIEL/dmg"
    if [ "${HENRY_APP_BEHALTEN:-}" != "1" ]; then rm -rf "$ZIEL/Henry.app"; fi
}
trap aufraeumen EXIT

# Fremde Pakete frisch auflösen, wie die CI: Eine Package.resolved aus einem früheren Lauf (von Git ignoriert, nicht
# eingecheckt) hielte sonst die Versionen von damals fest. Nur die Merkdatei direkt im Paketordner, nichts in .build;
# eine eingecheckte bliebe stehen. Für die Erweiterung reicht das allein nicht, siehe `swift package update` unten.
for merkdatei in Packages/*/Package.resolved; do
    [ -f "$merkdatei" ] || continue
    git ls-files --error-unmatch -- "$merkdatei" > /dev/null 2>&1 && continue
    rm -f "$merkdatei"
    echo "Alte Merkdatei der Paketversionen entfernt: $merkdatei"
done
# Dasselbe im erzeugten Xcode-Projekt (von Git ignoriert): Bleibt dessen Merkdatei über `xcodegen generate` hinweg
# liegen, hielte Xcode auf dem Mac die Versionen eines früheren Baus fest; in der CI gibt es den Ordner noch nicht.
if [ -d TradingBuddy.xcodeproj ]; then
    while IFS= read -r -d '' merkdatei; do
        rm -f "$merkdatei"
        echo "Alte Merkdatei der Paketversionen entfernt: $merkdatei"
    done < <(find TradingBuddy.xcodeproj -name Package.resolved -print0)
fi

# 1. App bauen, ohne Signierung durch Xcode; signiert wird unten einheitlich. Nur für Apple-Chips (arm64): Henry
# verlangt macOS 27, und macOS 27 läuft auf keinem Intel-Mac. Ein x86_64-Teil könnte nirgends starten, Xcode meldet
# ihn für dieses Mindestsystem als veraltet.
xcodegen generate
BAU=(-project TradingBuddy.xcodeproj -scheme TradingBuddy -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$ABLEITUNG" CODE_SIGNING_ALLOWED=NO ARCHS=arm64)
[ -n "$VORGABE" ] && BAU+=("MARKETING_VERSION=$VORGABE")
BAU+=("CURRENT_PROJECT_VERSION=$BUILDNUMMER")
xcodebuild "${BAU[@]}" build

GEBAUT="$(find "$ABLEITUNG/Build/Products/Release" -maxdepth 1 -name '*.app' | head -1)"
[ -n "$GEBAUT" ] || { echo "Keine App unter $ABLEITUNG/Build/Products/Release gefunden."; exit 1; }
# Für Tester heißt das Paket wie die App; Bundle-ID und Datenordner bleiben „Trading Buddy“.
APP="$ZIEL/Henry.app"
ditto "$GEBAUT" "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")
echo "Henry $VERSION ($BUILD)"
APP_ARCHS=$(lipo -archs "$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")")
if [ "$APP_ARCHS" != "arm64" ]; then echo "Die App ist nicht nur für Apple-Chips gebaut ($APP_ARCHS)."; exit 1; fi
echo "App-Architektur: $APP_ARCHS"

# 1b. Connector wie scripts/connector_bauen.sh, aber mit derselben Signierung wie die App. Vor dem Signieren der App,
# weil eine Kopie in die App kommt (E9, Tim 17.10.2026): Henry kann die passende Erweiterung selbst anbieten, und
# App und Erweiterung haben immer denselben Rechenkern.
PAKET=Packages/TradingConnector
# Nur für Apple-Chips wie die App und wie connector_bauen.sh: Ohne Henry hat die Erweiterung nichts zu lesen.
ARCH=(--arch arm64)
# Solange der Bauordner .build aus einem früheren Lauf steht, bleibt SwiftPM bei dessen Versionen und schreibt die
# entfernte Merkdatei nur neu. `update` löst neu auf: die neueste Version, die Package.swift erlaubt, wie in der CI.
swift package update --package-path "$PAKET"
swift build -c release "${ARCH[@]}" --package-path "$PAKET"
SERVER="$(swift build -c release "${ARCH[@]}" --package-path "$PAKET" --show-bin-path)/trading-buddy-mcp"
ARCHS=$(lipo -archs "$SERVER")
if [ "$ARCHS" != "arm64" ]; then echo "Connector ist nicht nur für Apple-Chips gebaut ($ARCHS)."; exit 1; fi
echo "Connector-Architektur: $ARCHS"
CVERSION=$(plutil -extract version raw -o - Connector/manifest.json)

# 1c. Versionen der fremden Pakete festhalten (Doc 02 Nr. 75): Xcode und SwiftPM schreiben beim Auflösen je eine
# Merkdatei (Package.resolved). Die Liste daraus liegt neben den Paketen, damit sich später sagen lässt, womit eine
# Fassung gebaut wurde. Vor dem Signieren, damit ein Fehler hier keine Notarisierung kostet.
paketliste() {
    local datei="$1" i=0 name version stand
    while name=$(plutil -extract "pins.$i.identity" raw -o - "$datei" 2>/dev/null); do
        if ! version=$(plutil -extract "pins.$i.state.version" raw -o - "$datei" 2>/dev/null); then version="ohne Version"; fi
        if ! stand=$(plutil -extract "pins.$i.state.revision" raw -o - "$datei" 2>/dev/null); then stand="ohne Commit"; fi
        echo "$name $version $stand"
        i=$((i + 1))
    done
    if [ "$i" -eq 0 ]; then echo "Keine Paketversionen in $datei gefunden." >&2; exit 1; fi
}
APP_MERKDATEI="$(find TradingBuddy.xcodeproj -name Package.resolved | head -1)"
[ -n "$APP_MERKDATEI" ] || { echo "Xcode hat keine Merkdatei der Paketversionen geschrieben (TradingBuddy.xcodeproj)."; exit 1; }
[ -f "$PAKET/Package.resolved" ] || { echo "SwiftPM hat keine Merkdatei der Paketversionen geschrieben ($PAKET/Package.resolved)."; exit 1; }
{
    echo "Henry $VERSION ($BUILD), Erweiterung $CVERSION"
    echo "Fremde Pakete in dieser Fassung: Name, Version, Commit."
    echo ""
    echo "App:"
    paketliste "$APP_MERKDATEI"
    echo ""
    echo "Erweiterung:"
    paketliste "$PAKET/Package.resolved"
} > "$ZIEL/PAKETVERSIONEN.txt"
cat "$ZIEL/PAKETVERSIONEN.txt"
MCPB="$ZIEL/mcpb"
mkdir -p "$MCPB/server"
cp "$SERVER" "$MCPB/server/"
cp Connector/manifest.json "$MCPB/manifest.json"
codesign "${SIGNATUR[@]}" "$MCPB/server/trading-buddy-mcp"
codesign --verify --strict "$MCPB/server/trading-buddy-mcp"
if [ -n "$PROFIL" ]; then
    # Ein einzelnes Programm lässt sich nicht heften; Gatekeeper fragt das Ticket bei Apple ab.
    ditto -c -k "$MCPB/server/trading-buddy-mcp" "$ZIEL/notar-connector.zip"
    notarisieren "$ZIEL/notar-connector.zip"
    rm "$ZIEL/notar-connector.zip"
fi
(cd "$MCPB" && zip -qr "../Henry-Connector-$CVERSION.mcpb" .)
rm -rf "$MCPB"
# Fester Name, damit die App sie findet (Bundle.main.url(forResource: "Henry-Connector", withExtension: "mcpb")).
cp "$ZIEL/Henry-Connector-$CVERSION.mcpb" "$APP/Contents/Resources/Henry-Connector.mcpb"

# 2. Signieren: erst eingebettete Teile, dann die App mit den Berechtigungen (Sandbox, Netz, Ordnerzugriff).
while IFS= read -r -d '' teil; do
    codesign "${SIGNATUR[@]}" "$teil"
done < <(find "$APP/Contents/Frameworks" "$APP/Contents/PlugIns" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' -o -name '*.appex' -o -name '*.xpc' \) -print0 2>/dev/null)
codesign "${SIGNATUR[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict --verbose=2 "$APP"
codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "com.apple.security.app-sandbox" || { echo "Sandbox-Berechtigung fehlt in der Signatur."; exit 1; }

# 3. App notarisieren und das Ticket anheften, damit sie auch ohne Netz beim ersten Start geprüft ist.
if [ -n "$PROFIL" ]; then
    ditto -c -k --keepParent "$APP" "$ZIEL/notar-app.zip"
    notarisieren "$ZIEL/notar-app.zip"
    rm "$ZIEL/notar-app.zip"
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose=2 "$APP"
fi

# 4. ZIP und DMG (mit Verknüpfung zum Programme-Ordner zum Hineinziehen).
ditto -c -k --keepParent "$APP" "$ZIEL/Henry-$VERSION.zip"
BUEHNE="$ZIEL/dmg"
mkdir -p "$BUEHNE"
ditto "$APP" "$BUEHNE/Henry.app"
ln -s /Applications "$BUEHNE/Programme"
hdiutil create -volname "Henry $VERSION" -srcfolder "$BUEHNE" -ov -format UDZO "$ZIEL/Henry-$VERSION.dmg"
rm -rf "$BUEHNE"
if [ -n "$IDENT" ]; then
    codesign --force --timestamp --sign "$IDENT" "$ZIEL/Henry-$VERSION.dmg"
fi
if [ -n "$PROFIL" ]; then
    notarisieren "$ZIEL/Henry-$VERSION.dmg"
    xcrun stapler staple "$ZIEL/Henry-$VERSION.dmg"
fi

# 6. Prüfsummen, damit Tester sehen können, dass die Datei vollständig angekommen ist.
(cd "$ZIEL" && shasum -a 256 Henry-*.dmg Henry-*.zip Henry-Connector-*.mcpb > SHA256SUMS.txt)
rm -f "$ZIEL"/notar-*.json

aufraeumen
echo "Fertig in $ZIEL:"
ls -l "$ZIEL"
if [ "${HENRY_APP_BEHALTEN:-}" != "1" ]; then echo "Lose App und Bauordner sind entfernt; die App steckt im DMG und im ZIP."; fi
if [ -z "$IDENT" ]; then echo "Hinweis: ad-hoc signiert, nicht notarisiert. Für Tester gilt Doc 51, Abschnitt Gatekeeper."; fi
