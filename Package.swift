// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PhantomCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PhantomCore", targets: ["PhantomCore"]),
        .executable(
            name: "PhantomCoreContractTests",
            targets: ["PhantomCoreContractTests"]
        )
    ],
    targets: [
        .target(name: "PhantomCore"),
        .executableTarget(
            name: "PhantomCoreContractTests",
            dependencies: ["PhantomCore"],
            path: "Tests/PhantomCoreContractTests"
        )
    ]
)
