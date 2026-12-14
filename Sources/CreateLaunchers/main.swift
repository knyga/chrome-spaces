import AppKit
import CoreServices
import ChromeSpacesCore

// Native installer: no shell interpolation of profile names or profile-directory values.
let args = CommandLine.arguments
guard args.count == 4 else { fatalError("Usage: CreateLaunchers <Chrome Spaces.app> <ProfileLauncher binary> <output directory>") }
let host = URL(fileURLWithPath: args[1]).standardizedFileURL
let executable = URL(fileURLWithPath: args[2]).standardizedFileURL
let output = URL(fileURLWithPath: args[3]).standardizedFileURL
let fm = FileManager.default
try fm.createDirectory(at: output, withIntermediateDirectories: true)
let profiles = try ProfileDiscovery().discover()

func run(_ path: String, _ arguments: [String]) throws {
    let process = Process(); process.executableURL = URL(fileURLWithPath: path); process.arguments = arguments
    try process.run(); process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw NSError(domain: "CreateLaunchers", code: Int(process.terminationStatus)) }
}

var bundles: [URL] = []
for profile in profiles {
    let safeName = profile.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    let bundle = output.appendingPathComponent("Chrome · \(safeName) (\(profile.id)).app")
    let contents = bundle.appendingPathComponent("Contents")
    let macOS = contents.appendingPathComponent("MacOS")
    let resources = contents.appendingPathComponent("Resources")
    try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
    try fm.createDirectory(at: resources, withIntermediateDirectories: true)
    let binary = macOS.appendingPathComponent("ProfileLauncher")
    if fm.fileExists(atPath: binary.path) { try fm.removeItem(at: binary) }
    try fm.copyItem(at: executable, to: binary)
    let iconset = output.appendingPathComponent(".\(profile.id).iconset")
    try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        try ProfileIcon.png(profile: profile, pixels: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
        try ProfileIcon.png(profile: profile, pixels: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
    }
    try run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("Profile.icns").path])
    try fm.removeItem(at: iconset)
    let id = profile.id.replacingOccurrences(of: " ", with: "-").lowercased()
    let plist: [String: Any] = [
        "CFBundleExecutable": "ProfileLauncher", "CFBundleIdentifier": "dev.chromespaces.launcher.\(id)",
        "CFBundleName": "Chrome · \(profile.name)", "CFBundleDisplayName": "Chrome · \(profile.name)",
        "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleIconFile": "Profile",
        "LSMinimumSystemVersion": "13.0", "NSHighResolutionCapable": true,
        "ChromeSpacesProfileID": profile.id, "ChromeSpacesAppPath": host.path
    ]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
    try run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path])
    LSRegisterURL(bundle as CFURL, true)
    bundles.append(bundle)
    print("Created \(bundle.lastPathComponent)")
}
let manifest = bundles.map(\.path)
try JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted).write(to: output.appendingPathComponent("launchers.json"))
