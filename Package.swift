// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VIMarkdownEditor",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "VIMarkdownEditorCore", targets: ["VIMarkdownEditorCore"]),
        .library(name: "VIMarkdownEditor", targets: ["VIMarkdownEditor"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", exact: "0.8.0"),
        .package(url: "https://github.com/mgriebling/SwiftMath.git", exact: "1.7.3"),
    ],
    targets: [
        .target(
            name: "VIMarkdownEditorCore",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "VIMarkdownEditor",
            dependencies: [
                "VIMarkdownEditorCore",
                .product(name: "SwiftMath", package: "SwiftMath"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "VIMarkdownEditorCoreTests",
            dependencies: ["VIMarkdownEditorCore"]
        ),
        .testTarget(
            name: "VIMarkdownEditorTests",
            dependencies: ["VIMarkdownEditor"]
        ),
    ]
)
