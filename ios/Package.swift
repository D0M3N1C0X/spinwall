// swift-tools-version:5.8
// Spinwall for iPhone, iPad and Mac.
//
// SpinwallKit: data, catalogue, listening history, previews (Foundation and AVFoundation only).
// SpinwallUI:  SwiftUI views. Code that needs iOS 26 (Liquid Glass) sits behind `#if compiler(>=6.2)`,
//              so the package still builds with the Swift 5.8 on the 2017 MacBook for checking.
// kit-check:   a small runner that tests SpinwallKit without Xcode (`swift run kit-check`).
//
// The App Store app is an Xcode project that adds this package and shows `SpinwallRootView`.

import PackageDescription

let package = Package(
    name: "Spinwall",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "SpinwallKit", targets: ["SpinwallKit"]),
        .library(name: "SpinwallUI", targets: ["SpinwallUI"]),
    ],
    targets: [
        .target(name: "SpinwallKit"),
        .target(name: "SpinwallUI", dependencies: ["SpinwallKit"]),
        .executableTarget(name: "kit-check", dependencies: ["SpinwallKit"]),
    ]
)
