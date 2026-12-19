// swift-tools-version:5.9
import PackageDescription
let package = Package(name:"DanVPN", platforms:[.macOS(.v14)],
 targets:[.executableTarget(name:"DanVPN", path:"Sources/DanVPN")])
