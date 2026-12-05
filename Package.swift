// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ShiftFree", platforms: [.macOS(.v13), .iOS(.v17)], products: [.library(name: "ShiftFreeCore", targets: ["ShiftFreeCore"])], targets: [.target(name: "ShiftFreeCore"), .testTarget(name: "ShiftFreeCoreTests", dependencies: ["ShiftFreeCore"])])
