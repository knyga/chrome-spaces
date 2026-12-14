# Validation and known limitations

Local development checks ran on Apple Silicon with macOS 14.7.6 and Swift 6.0.3 Command Line Tools. Historical Chrome integration checks used Chrome 158.0.8127.38. These observations do not establish compatibility with every Chrome/macOS release.

## Automated checks

`swift run ChromeSpacesChecks` covers profile display-name rules, ambiguous names, malformed metadata, avatar paths, coordinate conversion, single-window restoration and failure handling, launcher URL validation, frame preservation, icon content changes, partial-image retries, and deletion grace periods. Fixtures are synthetic; the checks do not alter the user's Chrome profiles or Dock.

The checks use a standalone Swift executable rather than XCTest. CI also compiles a release app bundle. Interactive Accessibility tests are not run in hosted CI.

## Previously exercised locally

- Discovery and matching against Chrome's native Profiles menu.
- Repeated native switches without additional windows after initial profile opens.
- Packaged-app runtime reporting correct active profile and overlay visibility.
- Single-window minimization and restoration, including Chrome omitting minimized windows from its AX window list.
- Installed Dock launchers routing to the intended profiles while preserving window bounds.
- Native vertical-tab activation and automatic launcher icon/deletion maintenance.
- Strict code-signature verification after launcher icon resource updates.

Private profile inventories, screenshots, absolute paths, and raw diagnostic reports are intentionally excluded from this repository.

## Not fully validated

- Overlay hover/click appearance across macOS versions, VoiceOver, and display scaling.
- Multi-monitor moves, display removal, native fullscreen Spaces, Stage Manager, and rapid drag/resize.
- Shortcut conflicts across applications and keyboard layouts.
- Cold Chrome launch, locked/managed profiles, and guest/incognito edge cases.
- Localized Chrome menus: automatic vertical tabs currently matches an English command.
- Intel builds, other Chrome channels, and notarized distribution.

Dock preference manipulation is opt-in and relies on macOS preference structure. The overlay and menu automation depend on Chrome's Accessibility implementation. Treat this as an experimental utility, not a supported browser integration API.

## Live checks

Use disposable test profiles where possible. `scripts/check-switching.py` performs real switches and tries to restore the original active profile. Supply profile directory IDs explicitly, for example:

```sh
python3 scripts/check-switching.py 'Default' 'Profile 1' --rounds 3
```

The AX window count is not a complete count when windows are minimized. Single-window checks validate visible-window count, not the absence of all possible hidden duplicates. Do not publish raw output without reviewing it for personal information.
