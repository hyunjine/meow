// swift-tools-version: 6.2
import PackageDescription

// macOS · iOS 앱이 함께 쓰는 로직. 화면(SwiftUI)은 App/ 에 두고 여기에는 넣지 않는다.
let package = Package(
    name: "MeowKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "MeowCore", targets: ["MeowCore"])],
    targets: [
        .target(name: "MeowCore"),
        .testTarget(name: "MeowCoreTests", dependencies: ["MeowCore"]),
    ]
)
