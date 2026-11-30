// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IFitKit",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v14)],
    products: [
        .library(name: "IFitKit", targets: ["IFitKit"]),
    ],
    targets: [
        .target(name: "IFitKit"),
        .testTarget(
            name: "IFitKitTests",
            dependencies: ["IFitKit"],
            resources: [.copy("Resources/vectors.json")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
