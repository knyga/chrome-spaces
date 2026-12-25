# Native integration decision

Chrome Spaces uses Accessibility and Chrome's native Profiles menu. No extension or Native Messaging host is installed.

## Why this works

Chromium's macOS ProfileMenuController builds menu entries from AvatarMenu items, uses each item's profile display name, and marks the active profile. Its `switchToProfileFromMenu:` action calls `SwitchToProfile(index, false)`.

AvatarMenu passes the profile path to `profiles::SwitchToProfile`. The profile-window code searches for a tabbed browser for that profile when `always_create` is false, activates an existing browser, and creates one only when no suitable browser exists. Chrome owns the window/profile relationship; Chrome Spaces does not infer it from page titles or process IDs.

Sources inspected on 2026-11-30:
- https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/ui/cocoa/profiles/profile_menu_controller.mm
- https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/profiles/avatar_menu.cc
- https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/profiles/profile_window.cc
- https://chromium.googlesource.com/chromium/src/+/main/chrome/browser/profiles/profile_attributes_entry.cc

## Native Messaging assessment

Native Messaging transports JSON between an installed extension and a registered local host; it does not itself expose a macOS window-to-profile lookup. A per-profile extension could maintain an explicit identity and use `chrome.windows.update(id, {focused: true})`. That would provide stronger identity in unusual cases, but requires installation in every profile, a host manifest, lifecycle/IPC management, and an explicit binding between each extension instance and the profile directory.

For the tested Chrome build, native menu actions already provide the desired activation semantics and active-profile state. Therefore Native Messaging is unnecessary for this implementation. If Chrome removes this menu or stops exposing its AX actions, an opt-in extension bridge would be a future compatibility path.

- https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging
- https://developer.chrome.com/docs/extensions/reference/api/windows

## Safety and limitations

- Local State and cached profile pictures are read only. The application never writes Chrome profile data or binaries. Chrome itself may update its normal state when opening/switching windows.
- No Apple Events, scripting permission, Screen Recording, Input Monitoring, network service, or remote debugging port.
- Accessibility is the only required permission. Global shortcuts use Carbon RegisterEventHotKey, not a global keystroke monitor. Shortcut capture uses a local event monitor only while its recording dialog is open.
- Display-name mapping follows Chrome's Gaia/local-name rules. Duplicate indistinguishable names fail closed with a request to rename them in Chrome. It never guesses by tab title or profile order.
- Locked profiles may open Chrome's unlock/profile picker; switches time out visibly rather than falsely confirming success.
- Guest/incognito windows are not separate saved profiles. The menu checkmark identifies the owning profile, not incognito state; selecting a saved profile follows Chrome's regular-window behavior.
- Dock links use `--profile-directory` when Chrome is closed or no tabbed window is detected, including the profile chooser. With a browser window open, the native Profiles menu reuses the window. Failed menu switches never trigger a command-line retry.
- When Local State is inaccessible, the directory ID must match a generated bundle in the local launcher manifest with the expected host path and bundle identifier. Switching through the menu also requires a unique launcher label and a unique matching menu entry. A stale launcher can outlive a profile rename or deletion. Regenerate launchers after profile changes.
- Cached Google avatars and built-in avatar files in Chrome’s Avatars directory are loaded locally. Profiles without usable cached pictures use distinct monograms; Chrome's built-in avatar artwork is not extracted from version-specific resource packs.
- AX sidebar detection uses tab-group geometry, skips web content, and has bounded traversal. No sidebar means no overlay. Chrome Spaces checks the tab group and its following New Tab row. When the 48-point row would cover tabs or New Tab, the active avatar shares the right end of the New Tab row. Only the hover flyout extends over the page. Chrome cannot reserve space for an external overlay.
- Accessibility changes across Chrome versions remain a compatibility risk. Menus are detected by profile contents rather than the localized word “Profiles.”
