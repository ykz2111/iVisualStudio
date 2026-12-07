// swift-tools-version: 5.9
//
// Test harness for the iOS sources.
//
// The Xcode project builds the app, but it has no test target, so the
// regression suites under `ios/Tests` are standalone `@main` executables that
// are compiled against the production sources and run on the command line.
//
// This package exists so those executables can be built with the same
// dependencies the app uses (swift-crypto for digests, swift-nio-ssh for the
// SSH transport) without needing a full Xcode install.
//
//   swift build --package-path ios
//   swift run --package-path ios PullCallerTests
//
// Each suite keeps its own `@main` entry point, so it is built as a plain
// executable target rather than an XCTest bundle.
//
// The files in `ios/Harness/*` are symlinks to the production sources in
// `ios/iDE` and the suites in `ios/Tests`, so an edit in either place is
// picked up by the next build without copying anything.
//
// The app target in `ios/iDE.xcodeproj` is unaffected by this package.

import PackageDescription

let package = Package(
    name: "iDETests",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-nio-ssh.git", from: "0.15.2"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0")
    ],
    targets: [
        // The pull suites need the whole transport half of the app.
        .executableTarget(
            name: "PullCallerTests",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSH", package: "swift-nio-ssh")
            ],
            path: "Harness/PullCallerTests"
        ),
        .executableTarget(
            name: "GitHubPullResolverTests",
            dependencies: [],
            path: "Harness/GitHubPullResolverTests"
        ),
        .executableTarget(
            name: "TrackedFileLookupTests",
            dependencies: [],
            path: "Harness/TrackedFileLookupTests"
        ),
        .executableTarget(
            name: "WorkspacePullTests",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSH", package: "swift-nio-ssh")
            ],
            path: "Harness/WorkspacePullTests"
        ),
        .executableTarget(
            name: "SSHWorkspaceUpgradeTests",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto")
            ],
            path: "Harness/SSHWorkspaceUpgradeTests"
        ),
        .executableTarget(
            name: "KeyboardAccessoryTests",
            dependencies: [],
            path: "Harness/KeyboardAccessoryTests"
        ),
        .executableTarget(
            name: "CodespaceViewTests",
            dependencies: [],
            path: "Harness/CodespaceViewTests"
        )
    ]
)
