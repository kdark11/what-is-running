// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "WhatIsRunning",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "what-is-running",
            targets: ["WhatIsRunningApp"]
        ),
        .executable(
            name: "wir",
            targets: ["WhatIsRunningCLI"]
        ),
        .library(
            name: "WhatIsRunningCore",
            targets: ["WhatIsRunningCore"]
        )
    ],
    targets: [
        .executableTarget(
            name: "WhatIsRunningApp",
            dependencies: ["WhatIsRunningCore"],
            path: "Sources/App"
        ),
        .executableTarget(
            name: "WhatIsRunningCLI",
            dependencies: ["WhatIsRunningCore"],
            path: "Sources/CLI"
        ),
        .target(
            name: "WhatIsRunningCore",
            path: "Sources/Core"
        ),
        .testTarget(
            name: "WhatIsRunningCoreTests",
            dependencies: ["WhatIsRunningCore"],
            path: "Tests/CoreTests"
        )
    ]
)
