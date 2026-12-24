// swift-tools-version: 6.1
import PackageDescription

// Lokaler MCP-Server für Claude Desktop (wird als .mcpb verpackt).
// ConnectorKern enthält die reine Logik und ist ohne MCP testbar.
// tb-export baut die Exportdatei aus MT4-Auszügen, damit der Connector ohne App testbar ist.
let package = Package(
    name: "TradingConnector",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "trading-buddy-mcp", targets: ["trading-buddy-mcp"]),
        .executable(name: "tb-export", targets: ["tb-export"])
    ],
    dependencies: [
        // Feste Version (Doc 02 Nr. 75): der Stand aus Henry 0.3.1. Eine neue Version kommt nur mit einem eigenen PR.
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "0.12.1"),
        .package(path: "../TradingCore"),
        // Handelsideen (Doc 74): Prüfung, Ablage und Dateien liegen dort, hier nur die beiden Werkzeuge dazu.
        .package(path: "../TradingIdeas")
    ],
    targets: [
        .target(
            name: "ConnectorKern",
            dependencies: [
                .product(name: "TradingCore", package: "TradingCore"),
                .product(name: "TradingIdeas", package: "TradingIdeas")
            ]
        ),
        .executableTarget(
            name: "trading-buddy-mcp",
            dependencies: [
                "ConnectorKern",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "TradingCore", package: "TradingCore"),
                .product(name: "TradingIdeas", package: "TradingIdeas")
            ]
        ),
        .executableTarget(
            name: "tb-export",
            dependencies: [
                .product(name: "TradingCore", package: "TradingCore"),
                .product(name: "TradingIdeas", package: "TradingIdeas")
            ]
        ),
        .testTarget(
            name: "ConnectorKernTests",
            dependencies: [
                "ConnectorKern",
                .product(name: "TradingCore", package: "TradingCore"),
                .product(name: "TradingIdeas", package: "TradingIdeas")
            ]
        )
    ]
)
