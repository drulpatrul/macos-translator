// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "Translator",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Translator", targets: ["Translator"])
    ],
    targets: [
        .target(
            name: "TranslatorCore"
        ),
        .executableTarget(
            name: "Translator",
            dependencies: ["TranslatorCore"]
        ),
        .executableTarget(
            name: "TranslatorSelfTest",
            dependencies: ["TranslatorCore"]
        )
    ]
)
