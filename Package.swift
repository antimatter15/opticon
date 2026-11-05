// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "Opticon",
  platforms: [.macOS(.v14)],
  targets: [
    // WebRTC audio processing (echo cancellation for meeting captions), built by
    // scripts/build-webrtc-apm.sh (scripts/build.sh runs it when it's missing).
    .binaryTarget(name: "WebRTCAPM", path: "Vendor/WebRTCAPM.xcframework"),
    .executableTarget(
      name: "Opticon",
      dependencies: ["WebRTCAPM"],
      path: "Sources/Opticon",
      exclude: ["Vendor/AskForPermission/LICENSE", "Vendor/AskForPermission/VERSION"],
      linkerSettings: [
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("AVKit"),
        .linkedFramework("ServiceManagement"),
        .linkedLibrary("c++"),
      ]
    ),
    .testTarget(name: "OpticonTests", dependencies: ["Opticon"], path: "Tests/OpticonTests"),
  ]
)
