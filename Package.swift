// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "mdv",
    platforms: [.macOS(.v14)],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "mdv",
            dependencies: [],
            path: "mdv",
            exclude: [
                "Info.plist",
                "mdv.entitlements",
                "AppIcon.icns",
                "Help.md",
                "Fonts",
                "Grammars",
                "WebAssets",
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
    ],
)
