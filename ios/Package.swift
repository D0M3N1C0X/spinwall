// swift-tools-version:5.9
// SpinwallKit: everything the iPhone app does that is not a screen. Data, catalogue, listening
//              history, shared links, previews. Mirrors the files in ../js.
// kit-check:   tests SpinwallKit without Xcode (`swift run kit-check`, or ./check.sh on an older Mac).
//
// The app itself, in SwiftUI, is the Xcode project in App/, which adds this package.

import PackageDescription

let package = Package(
    name: "Spinwall",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "SpinwallKit", targets: ["SpinwallKit"]),
    ],
    targets: [
        .target(name: "SpinwallKit"),
        .executableTarget(name: "kit-check", dependencies: ["SpinwallKit"]),
    ]
)
