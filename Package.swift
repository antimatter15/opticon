// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "Opticon",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(
      name: "Opticon",
      path: "Sources/Opticon",
      exclude: ["Vendor/AskForPermission/LICENSE", "Vendor/AskForPermission/VERSION"],
      linkerSettings: [
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("AVKit"),
        .linkedFramework("ServiceManagement"),
      ]
    ),
    .testTarget(name: "OpticonTests", dependencies: ["Opticon"], path: "Tests/OpticonTests"),
  ]
)
