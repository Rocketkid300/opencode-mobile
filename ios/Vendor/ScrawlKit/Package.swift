// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "ScrawlKit",
  // macOS only so `swift test` can run the platform-independent parts (the outbox) on a Mac;
  // everything UIKit is `#if os(iOS)`.
  // iOS floor matches the host app's Stage-1 backport floor (16.1): the
  // sources use Duration/ContinuousClock/OSAllocatedUnfairLock (16.0+).
  // The iOS 15 endgame drops ScrawlKit from the build (the APP_STORE
  // variant already excludes it) rather than porting the strip physics.
  platforms: [.iOS(.v16_1), .macOS(.v15)],
  products: [
    .library(name: "ScrawlKit", targets: ["ScrawlKit"]),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-perception", exact: "2.0.12"),
  ],
  targets: [
    .target(name: "ScrawlAudioException", path: "Sources/ScrawlAudioException"),
    .target(
      name: "ScrawlKit",
      dependencies: [
        "ScrawlAudioException",
        .product(name: "Perception", package: "swift-perception"),
      ],
      path: "Sources/ScrawlKit",
      resources: [.copy("PrivacyInfo.xcprivacy")],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(
      name: "ScrawlKitTests",
      dependencies: ["ScrawlKit"],
      path: "Tests/ScrawlKitTests",
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
  ]
)
