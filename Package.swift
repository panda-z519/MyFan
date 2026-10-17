// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "MyFan",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MyFanCore", targets: ["MyFanCore"]),
        .executable(name: "myfan", targets: ["MyFanCLI"]),
        // Named MyFanApp because a "MyFan" product would collide with the
        // "myfan" CLI binary on case-insensitive filesystems.
        .executable(name: "MyFanApp", targets: ["MyFanApp"]),
        .executable(name: "MyFanHelper", targets: ["MyFanHelper"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.9.4")
    ],
    targets: [
        .target(
            name: "MyFanCore",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "MyFanCLI",
            dependencies: ["MyFanCore"]
        ),
        .executableTarget(
            name: "MyFanApp",
            dependencies: [
                "MyFanCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                // Sparkle.framework is staged into Contents/Frameworks by
                // scripts/build_and_run.sh; the bundle binary resolves it here.
                .unsafeFlags(
                    [
                        "-Xlinker", "-rpath",
                        "-Xlinker", "@executable_path/../Frameworks",
                    ], .when(platforms: [.macOS]))
            ]
        ),
        .executableTarget(
            name: "MyFanHelper",
            dependencies: ["MyFanCore"],
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
                .unsafeFlags(
                    [
                        "-Xlinker", "-sectcreate",
                        "-Xlinker", "__TEXT",
                        "-Xlinker", "__info_plist",
                        "-Xlinker", "Resources/MyFanHelperInfo.plist",
                    ], .when(platforms: [.macOS])),
            ]
        ),
        .testTarget(
            name: "MyFanCoreTests",
            dependencies: ["MyFanCore"]
        ),
        .testTarget(
            name: "MyFanAppTests",
            dependencies: ["MyFanApp"]
        ),
    ]
)
