import AppKit
import ChromeSpacesCore

let args = CommandLine.arguments
let home = FileManager.default.homeDirectoryForCurrentUser
let launcherDirectory = home.appendingPathComponent("Applications/Chrome Spaces Profiles")
let sync = LauncherIconSync(launchers: launcherDirectory,
    stateURL: home.appendingPathComponent("Library/Application Support/Chrome Spaces/launcher-icons.json"),
    removeLauncher: LauncherDock.remove)
func refresh() {
    do {
        let updated = try sync.refresh()
        let changedDock = try LauncherDock.reconcile(directory: launcherDirectory)
        if changedDock || !updated.isEmpty || !sync.removedProfiles.isEmpty { try LauncherDock.reload() }
        if !sync.removedProfiles.isEmpty { print("Removed deleted-profile launchers: \(sync.removedProfiles.joined(separator: ", "))"); fflush(stdout) }
        if !updated.isEmpty { print("Updated icons: \(updated.joined(separator: ", "))"); fflush(stdout) }
    } catch { fputs("Icon refresh deferred: \(error.localizedDescription)\n", stderr) }
}
refresh()
if args.contains("--watch") {
    let timer = Timer(timeInterval: 3, repeats: true) { _ in autoreleasepool { refresh() } }
    timer.tolerance = 0.5
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.run()
}
