// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CrewlineCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CrewlineCore",
            targets: ["CrewlineCore"]
        )
    ],
    targets: [
        .target(
            name: "CrewlineCore",
            path: "Crewline",
            exclude: [
                "App",
                "Presentation",
                "Resources"
            ],
            sources: [
                "Domain",
                "Data"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "CrewlineTests",
            dependencies: ["CrewlineCore"],
            path: "CrewlineTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("StrictConcurrency")
            ]
        )
    ]
)
