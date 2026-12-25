# Chrome Spaces

A native macOS app for Arc-style Chrome profile switching, with a compact overlay, global shortcuts, and per-profile Dock launchers.

Keep work, personal, and other Chrome profiles within reach. Chrome Spaces places profile avatars at the bottom of Chrome's vertical tab sidebar, letting you switch profiles without opening the Profiles menu each time. When the sidebar is narrow, the overlay shows only the active profile's avatar.

**Experimental, source-only release.** Built with AppKit and SwiftUI, with no Electron, external packages, browser extension, analytics, or external service. Not affiliated with Google or Arc.

## Preview

**Expanded vertical tabs sidebar** — the profile row sits at the bottom. Click an avatar to switch; a blue ring and short underline mark the active profile.

![Light preview with an expanded vertical tabs sidebar and six profile buttons at the bottom](docs/images/expanded-sidebar.png)

**Collapsed sidebar** — only the active profile is shown. Expand the sidebar to see the full profile row again.

![Dark preview with a collapsed vertical tabs sidebar and the active profile button at the bottom](docs/images/collapsed-sidebar.png)

These previews render the app's native profile controls with synthetic profiles in an illustrative browser layout. They contain no personal tabs, accounts, or profile photos; Chrome's surrounding controls vary by version and theme.

## Features

- Discover existing Chrome profiles, display names, and locally cached avatars.
- Switch through Chrome's own Profiles menu, reusing an existing window when possible.
- Highlight the active profile and show its name on hover.
- Collapse to the current profile avatar when the sidebar is too narrow for the profile row.
- Group profiles in a translucent tray with light, dark, and reduced-transparency appearances.
- Follow the active Chrome window and keep the switcher visible when working side by side with another app.
- Configure global shortcuts from the menu bar.
- Optionally minimize other Chrome windows for a single-window experience.
- Preserve window position and size across switches. Only browser windows with a detectable tab strip participate in resizing and minimization. Picture-in-picture windows stay independent.
- Prefer vertical tabs automatically (currently English-language Chrome menus).
- Optionally create profile-specific Dock launchers and keep their icons current.

Chrome still owns separate windows for each profile. The single-window mode minimizes windows; it does not combine profiles into one Chrome window.

## Requirements

- macOS 13 or later; Apple Silicon is the platform tested locally.
- Swift 5.9 or later and Apple Command Line Tools (`xcode-select --install`).
- Google Chrome with native vertical tabs available and enabled.
- Accessibility permission for Chrome Spaces.

Chrome's Accessibility tree and native menus can change between versions. Fullscreen, multi-monitor interaction, and localized menus need broader testing; see [validation and limitations](docs/validation.md).

## Build and run

Clone or download this repository, then run these commands from its root directory:

```sh
./scripts/build-app.sh
open 'dist/Chrome Spaces.app'
```

In **System Settings → Privacy & Security**, add the copy of Chrome Spaces you actually run. On macOS 27.3 and later, open **System & App Protection Override**. If offered **Choose Apps**, select **Google Chrome** only. Complete any authentication prompt. See [Apple’s guide to app-specific control](https://support.apple.com/en-us/149699). Earlier versions may call the pane **Device Control and Data Access** or **Accessibility**.

To check the running app, use `"dist/Chrome Spaces.app/Contents/MacOS/ChromeSpaces" --runtime-status`. With Chrome open, look for `trusted: true` and `chromeMenuBar: readable`. An unavailable menu bar can mean Chrome is still starting or access to Google Chrome is missing. The sidebar must also be visible for the overlay to appear.

### Required: use the expanded vertical tabs sidebar

Chrome's tabs must appear in the **left-hand sidebar (tab drawer)**, as in the preview above, instead of the horizontal tab strip across the top.

1. In Chrome, use **Show Tabs Vertically** to move tabs into the sidebar. This requires a Chrome version with native vertical tabs available.
2. Use Chrome's sidebar expand/collapse button near the top-left to **expand the tab drawer**, so tab titles are visible. Widen it if needed to show the full profile row.
3. Open Chrome Spaces. Its profile avatars appear at the bottom of the sidebar. Click an avatar to switch; hover over it to see the profile name.

Chrome Spaces enables **Prefer Vertical Tabs** by default and tries Chrome’s native command once when it detects horizontal tabs in a focused window on English-language Chrome. To retry in the same window, toggle **Prefer Vertical Tabs** off and on. If it does not switch the layout, enable vertical tabs manually. The overlay needs a detectable vertical sidebar to appear.

Collapsing the sidebar shows only the active profile's avatar. Expand it again to select from the full row. Chrome Spaces follows the active Chrome window and hides its overlay when you switch to another app.

### When macOS blocks Chrome’s profile files

A warning triangle next to **Chrome Spaces** in the menu bar means Accessibility is unavailable. The app rechecks every three seconds and reconnects when access returns.

With Chrome running, Chrome Spaces can use the English **Profiles** menu through Accessibility. It rechecks the menu every three seconds and uses matching Dock launcher icons or initials. Installed Dock shortcuts still work through their local launcher manifest. If Chrome is closed or only the profile chooser is open, the shortcut opens the requested profile directly. With a browser window open, Chrome Spaces requires a unique match between the launcher label and the Profiles menu. Regenerate shortcuts after renaming profiles. Select **Refresh Profiles** to retry file access.

### Rebuilding and Accessibility permission

The build is ad-hoc signed and not notarized. Quit Chrome Spaces before replacing its app bundle. Rebuilding changes its signature and may invalidate Accessibility approval. If an entry is stale, remove only that entry and add the current app again. If the app is already absent, go straight to adding it.

A stable Developer ID signature is recommended for distribution. Keep one installed copy of the app. If you move it after creating Dock launchers, regenerate the launchers with the new app path.

## Controls

- Click a profile icon to switch. The active profile stays pinned on the left. Scroll horizontally to reach the rest.
- A narrow sidebar shows just the active profile. Hover over its avatar to open the row to the right, with your current profile first.
- **Show Only Active Profile** minimizes other regular Chrome windows, including additional windows of the same profile. Disabling it or quitting normally restores windows the mode minimized. Manually minimized windows are left alone. Native fullscreen windows are not forced out of fullscreen.
- **Prefer Vertical Tabs** is on by default. It uses Chrome's native menu command; disabling it stops enforcement but does not revert settings already applied.
- **Keyboard Shortcuts → profile → Record Shortcut…** records a modifier/key combination. Escape cancels. **Set ⌃⌥1–9 Defaults** assigns shortcuts in the displayed order.
- **Overlay Theme for This Profile** lets you choose Dark or Light when Chrome differs from macOS. The default is **Follow macOS**.
- **Refresh Profiles**, **Bottom Spacing**, and **Show Sidebar Overlay** are available from the menu bar.

When the sidebar fills up, the active avatar sits at the right end of the New Tab row. Hover to expand it and move away to fold it back. Use **Bottom Spacing** to adjust its height or **Show Sidebar Overlay** to hide it. Profiles with indistinguishable display names are rejected instead of guessed. Missing avatar files use monograms.

## Optional Dock launchers

This is a separate, opt-in setup. Launchers are shortcuts with profile icons; they do not own Chrome's windows or show per-profile running state.

```sh
swift build -c release --product ProfileLauncher
swift build -c release --product CreateLaunchers
.build/release/CreateLaunchers "$PWD/dist/Chrome Spaces.app" \
  "$PWD/.build/release/ProfileLauncher" "$HOME/Applications/Chrome Spaces Profiles"
```

To pin them, the following commands **also enable the global Dock setting “Minimize windows into application icon”** and restart Dock. Existing Dock entries are preserved; a preference backup is saved locally.

```sh
swift scripts/pin-launchers.swift \
  "$HOME/Applications/Chrome Spaces Profiles/launchers.json" \
  "$PWD/.local-state/dock-before-launchers.plist"
killall Dock
```

For automatic icon/name updates and cleanup after deleting Chrome profiles:

```sh
./scripts/install-icon-sync.sh
```

The native helper starts at login and checks every three seconds. It updates only changed icons. After a profile is absent from two valid snapshots at least three seconds apart, its generated launcher moves to Trash and its Dock entry is removed. Hidden profiles are not treated as deleted. Dock briefly reloads when entries or icons change. Newly created profiles are not automatically pinned; rerun launcher generation for those.

The helper updates and re-signs generated launcher bundles only. It never edits Chrome's profile files. See [privacy and local data](docs/privacy.md) and [uninstalling](docs/uninstall.md).

## Development and checks

```sh
swift build
swift run ChromeSpacesChecks
./scripts/check-panel.sh  # Offscreen rendering with synthetic profiles in a macOS desktop session
```

The standalone check runner works with Command Line Tools without XCTest. CI runs it and builds the app on macOS. Live diagnostics below read your actual Chrome state; their output may contain profile names and local paths. Do not post it without reviewing it.

```sh
.build/debug/ChromeSpaces --list-profiles
.build/debug/ChromeSpaces --diagnose
.build/debug/ChromeSpaces --runtime-status
```

For an explicit real switch, pass a directory ID printed by `--list-profiles`:

```sh
.build/debug/ChromeSpaces --switch 'Profile 1'
```

[Contributing](CONTRIBUTING.md) · [Native integration](docs/native-integration.md) · [Validation](docs/validation.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

## License

[MIT](LICENSE). Chromium-derived portions retain the notices in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
