// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CouchDrumsCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "CouchDrumsCore", targets: ["CouchDrumsCore"]),
        .executable(name: "couch-drums-eval", targets: ["DrumsEval"]),
    ],
    targets: [
        .target(
            name: "DrumDSP",
            linkerSettings: [
                .linkedFramework("AVFAudio"), .linkedFramework("AudioToolbox"),
            ]),
        .target(name: "CouchDrumsCore", dependencies: ["DrumDSP"]),
        .executableTarget(
            name: "DrumsEval", dependencies: ["CouchDrumsCore"],
            // Older evaluation archives share the scene loaders but lack the current guide and trial APIs.
            swiftSettings: [.define("CURRENT_REPLAY")],
            linkerSettings: [
                .unsafeFlags(
                    [
                        "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                        "-Xlinker", "__info_plist", "-Xlinker", "eval/Info.plist",
                    ],
                    .when(platforms: [.macOS]))
            ]),
        .testTarget(name: "CouchDrumsCoreTests", dependencies: ["CouchDrumsCore", "DrumDSP"]),
    ],
    swiftLanguageModes: [.v5]
)
