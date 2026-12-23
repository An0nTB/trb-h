#!/bin/bash
# Baut den MCP-Server, signiert ihn mit deinem Apple-Development-Zertifikat und
# verpackt ihn als build/TradingBuddy.mcpb für Claude Desktop. Läuft nur auf dem Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITAET=$(security find-identity -v -p codesigning | grep "Apple Development" | head -1 | awk '{print $2}')
if [ -z "$IDENTITAET" ]; then echo "Kein Apple-Development-Zertifikat gefunden. Die App einmal in Xcode starten."; exit 1; fi

PAKET=Packages/TradingConnector
# Nur für Apple-Chips (arm64): Henry verlangt macOS 27, und macOS 27 läuft auf keinem Intel-Mac. Der frühere
# Universal-Bau (H22, Doc 52) ist damit hinfällig.
ARCH=(--arch arm64)
swift build -c release "${ARCH[@]}" --package-path "$PAKET"
BIN="$(swift build -c release "${ARCH[@]}" --package-path "$PAKET" --show-bin-path)/trading-buddy-mcp"
ARCHS=$(lipo -archs "$BIN")
if [ "$ARCHS" != "arm64" ]; then echo "Server ist nicht nur für Apple-Chips gebaut ($ARCHS)."; exit 1; fi
echo "Architektur: $ARCHS"

ZIEL=build/mcpb
rm -rf "$ZIEL" build/TradingBuddy.mcpb
mkdir -p "$ZIEL/server"
cp "$BIN" "$ZIEL/server/"
cp Connector/manifest.json "$ZIEL/manifest.json"

codesign --force --options runtime --sign "$IDENTITAET" "$ZIEL/server/trading-buddy-mcp"
(cd "$ZIEL" && zip -qr ../TradingBuddy.mcpb .)

echo "Signatur:"
codesign -dv "$ZIEL/server/trading-buddy-mcp" 2>&1 | grep -E "TeamIdentifier" || true
echo "Fertig: build/TradingBuddy.mcpb"
