// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Mak8rMail",
    defaultLocalization: "fi",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .executable(name: "Mak8rMail", targets: ["Mak8rMail"]),
        .library(name: "MailCore", targets: ["MailCore"]),
    ],
    targets: [
        .target(name: "MailCore"),
        .executableTarget(name: "Mak8rMail", dependencies: ["MailCore"]),
        .testTarget(
            name: "MailCoreTests",
            dependencies: ["MailCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
