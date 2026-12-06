// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "Opticon",
  platforms: [.macOS(.v14)],
  dependencies: [
    // Updates: checks, downloads and installs new versions in the background (scripts/build.sh --publish).
    .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
  ],
  targets: [
    // WebRTC audio processing (echo cancellation for meeting captions), built by
    // scripts/build-webrtc-apm.sh (scripts/build.sh runs it when it's missing).
    .binaryTarget(name: "WebRTCAPM", path: "Vendor/WebRTCAPM.xcframework"),
    .executableTarget(
      name: "Opticon",
      dependencies: ["WebRTCAPM", .product(name: "Sparkle", package: "Sparkle")],
      path: "Sources/Opticon",
      exclude: ["Vendor/AskForPermission/LICENSE", "Vendor/AskForPermission/VERSION"],
      linkerSettings: [
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("AVKit"),
        .linkedFramework("ServiceManagement"),
        .linkedLibrary("c++"),
        // Sparkle.framework is copied into Contents/Frameworks.
        .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
      ]
    ),
    // SQL on the index for agents and scripts, without the app (see its main.swift: its other
    // sources are links to the app's).
    .executableTarget(name: "OpticonQuery", path: "Sources/OpticonQuery"),
    // The microphone with voice processing, in its own process (see its main.swift for why).
    .executableTarget(name: "OpticonMicHelper", path: "Sources/OpticonMicHelper"),
    // Keeps the menu bar's capture indicator lit between frames, in its own process (see its main.swift for why).
    .executableTarget(name: "OpticonIndicatorHelper", path: "Sources/OpticonIndicatorHelper"),
    .testTarget(name: "OpticonTests", dependencies: ["Opticon"], path: "Tests/OpticonTests"),
  ]
)
