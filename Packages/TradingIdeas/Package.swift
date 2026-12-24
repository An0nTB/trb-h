// swift-tools-version: 6.0
import PackageDescription

// Handelsideen (Doc 74, Doc 02 Nr. 89 bis 96): Marktbild aus Kerzen, festes Schema je Idee, Prüfung vor der
// Anzeige, Auflösung nach Tagesende und Bilanz mit Kill-Kriterium. Nur Rechenlogik, kein Netz, keine Oberfläche.
// Getrennt vom Kern, damit TradingCore von der Funktion unberührt bleibt.
let package = Package(
    name: "TradingIdeas",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "TradingIdeas", targets: ["TradingIdeas"])
    ],
    dependencies: [
        .package(path: "../TradingCore")
    ],
    targets: [
        .target(
            name: "TradingIdeas",
            dependencies: ["TradingCore"]
        ),
        .testTarget(
            name: "TradingIdeasTests",
            dependencies: ["TradingIdeas", "TradingCore"]
        )
    ]
)
