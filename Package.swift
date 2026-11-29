// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tray",
    platforms: [
        .macOS("14.4")
    ],
    products: [
        .executable(name: "Tray", targets: ["Tray"])
    ],
    targets: [
        .executableTarget(
            name: "Tray",
            path: "Sources/Tray",
            linkerSettings: [
                // Embeds Resources/Info.plist into the Mach-O binary so privacy
                // usage descriptions (camera, reminders, Apple events, audio
                // capture) are available even when running via `swift run`.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist"
                ])
            ]
        )
    ]
)
