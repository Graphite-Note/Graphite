// swift-tools-version: 6.2
/**
 * File: Package.swift
 * -------------------
 * Layer: Build
 * Description: The Swift package of Graphite's modules, tests and benchmarks, its dependencies, the system framework
 *              linked by name (AVKit), the setting that makes a warning in any of its targets fail the build, and
 *              the ones that compile GraphiteUI for size and with direct access to its types in Release.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.28
 * Date: 28/12/2026
 */
import PackageDescription

let package = Package(
    name: "Graphite",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "GraphiteUI", targets: ["GraphiteUI"]),
        .library(name: "GraphiteCore", targets: ["GraphiteCore"]),
        // Read by the separate PostgreSQL Mirror program (https://github.com/Graphite-Note/PostgreSQLMirror).
        .library(name: "GraphiteIndex", targets: ["GraphiteIndex"]),
        .library(name: "GraphiteApple", targets: ["GraphiteApple"]),
        .executable(name: "GraphiteBenchmarks", targets: ["GraphiteBenchmarks"]),
        // The `graphite` command for Terminal, scripts and agents (Docs/Agent-CLI.md), a download of its own beside the app.
        .executable(name: "graphite", targets: ["GraphiteCommandLine"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", exact: "0.8.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
        // Vendored Textual 0.5.0 with Graphite's patches, each listed in Vendor/textual/GRAPHITE-PATCHES.md.
        .package(path: "Vendor/textual"),
        .package(url: "https://github.com/jpsim/Yams.git", exact: "6.2.2"),
        // SwiftDraw (zlib license) draws the SVG files Graphite did not write; Apple's frameworks read no SVG.
        .package(url: "https://github.com/swhitty/SwiftDraw.git", exact: "0.29.0"),
        // Standalone packages (Docs/solid/rewrite-foundations.md section 3.5): they know nothing of Graphite.
        .package(path: "Packages/NotebookImport"),
        // Mermaid diagrams read, laid out and drawn natively, in Pele's style: Graphite's own package, in a repository of its own.
        .package(url: "https://github.com/Graphite-Note/MermaidDiagrams.git", exact: "0.8.1"),
        // Other note apps' exports turned into vault files, Notion's HTML export and API first: Graphite's own package, in a repository of its own.
        .package(url: "https://github.com/Graphite-Note/Importer.git", exact: "0.9.0")
    ],
    targets: [
        .target(name: "GraphiteCore", dependencies: [
            .product(name: "Markdown", package: "swift-markdown"),
            .product(name: "Yams", package: "Yams")
        ]),
        .target(name: "GraphiteIndex", dependencies: ["GraphiteCore", .product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "GraphiteApple", dependencies: ["GraphiteCore", .product(name: "NotebookImport", package: "NotebookImport"),
                                            .product(name: "SwiftDraw", package: "SwiftDraw")]),
        // The PostgreSQL Mirror core plugin: a one-way copy of the index into a PostgreSQL database.
        .target(name: "GraphitePostgreSQLMirror", dependencies: ["GraphiteCore", "GraphiteIndex"]),
        .target(name: "GraphiteUI", dependencies: ["GraphiteCore", "GraphiteIndex", "GraphiteApple", "GraphitePostgreSQLMirror", .product(name: "Textual", package: "textual"),
                                          .product(name: "NotebookImport", package: "NotebookImport"),
                                          .product(name: "MermaidDiagrams", package: "MermaidDiagrams"),
                                          .product(name: "Importer", package: "Importer")],
                // The Obsidian plugin runtime's page, scripts and vendored libraries, copied as
                // one folder so the page's relative script paths keep working.
                // The theme resolver's default variables and probe script (`ThemeTokenResolver`).
                // The release history the What's New page shows (`ReleaseHistory.bundledForThisDevice`).
                resources: [.copy("Resources/CommunityPluginRuntime"), .copy("Resources/ThemeResolver"), .copy("Resources/ReleaseNotes.md")],
                // Release code for size: a sixth less of the app's largest part, and as many instructions for launch, typing,
                // scrolling, PDFs and the graph as for speed (Docs/App-size-todo.md, section 3). Core and the index stay for speed.
                // Its views ask the Swift runtime for their types directly, not by a name it has to look up: a start takes a twentieth
                // fewer instructions, in a program of the same size (Docs/Snappiness-Mac-todo.md, section 12).
                swiftSettings: [.unsafeFlags(["-Osize", "-Xfrontend", "-disable-concrete-type-metadata-mangled-name-accessors"],
                                             .when(configuration: .release))],
                // SwiftUI's VideoPlayer (`EmbeddedMediaPlayer`) subclasses AVKit's AVPlayerView. `import AVKit` only
                // hints AVKit to the linker, which drops it as no symbol of it is named, and `_AVKit_SwiftUI` does not
                // load it on macOS 27.2: without this link the Swift runtime aborts as it builds the player (HUNT-398).
                linkerSettings: [.linkedFramework("AVKit")]),
        .executableTarget(name: "GraphiteBenchmarks", dependencies: ["GraphiteCore", "GraphiteIndex"]),
        .executableTarget(name: "GraphiteCommandLine", dependencies: ["GraphiteCore", "GraphiteIndex", "GraphiteApple"]),
        // Fakes and helpers the test targets share (temporary vaults, isolated preferences, the one polling
        // wait, the conflict-version fake). It imports XCTest, so only test targets depend on it.
        .target(name: "GraphiteTestSupport", dependencies: ["GraphiteCore", "GraphiteApple"], path: "Tests/GraphiteTestSupport"),
        // Where the checked-in fixture vaults under `Tests/` are found, for every test target that reads one.
        .target(name: "GraphiteFixtures", path: "Tests/GraphiteFixtures"),
        .testTarget(name: "GraphiteCoreTests", dependencies: ["GraphiteCore", "GraphiteTestSupport", "GraphiteFixtures"]),
        .testTarget(name: "GraphiteIndexTests", dependencies: ["GraphiteIndex", "GraphiteBenchmarks", "GraphiteTestSupport", "GraphiteFixtures"]),
        .testTarget(name: "GraphiteAppleTests", dependencies: ["GraphiteApple", "GraphiteTestSupport", "GraphiteFixtures",
                                                          .product(name: "NotebookImport", package: "NotebookImport")]),
        .testTarget(name: "GraphiteCommandLineTests", dependencies: ["GraphiteCommandLine", "GraphiteCore", "GraphiteIndex", "GraphiteApple", "GraphiteTestSupport", "GraphiteFixtures"]),
        .testTarget(name: "GraphitePostgreSQLMirrorTests", dependencies: ["GraphitePostgreSQLMirror", "GraphiteIndex", "GraphiteTestSupport"]),
        .testTarget(name: "GraphiteUITests", dependencies: ["GraphiteUI", "GraphiteCommandLine", "GraphiteTestSupport", "GraphiteFixtures", .product(name: "Textual", package: "textual"),
                                                       .product(name: "NotebookImport", package: "NotebookImport"),
                                                       .product(name: "MermaidDiagrams", package: "MermaidDiagrams"),
                                                       .product(name: "Importer", package: "Importer")])
    ]
)

// Graphite's own code builds with no warning (RULES.md, "No warnings"): a warning in any of this package's
// targets fails the build. Dependencies are other packages and keep their own settings.
for target in package.targets {
    target.swiftSettings = (target.swiftSettings ?? []) + [.treatAllWarnings(as: .error)]
}
