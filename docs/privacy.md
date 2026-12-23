# Privacy and local data

Chrome Spaces has no network client, analytics, account, or external service. It uses the local Chrome `Local State` profile cache and cached avatar files. These inputs are read-only; Chrome itself may save settings when its native commands are invoked.

Accessibility permission allows the app to inspect and control Chrome's native menus and windows. Browser-chrome traversal skips web content. Shortcuts use Carbon's registered hotkey API; recording a shortcut uses an app-local event monitor only while its dialog is open.

The app stores settings in the `dev.chromespaces.app` preferences domain. A read-only local distributed-notification diagnostic endpoint reports app state, profile identifiers (including menu titles in fallback mode), and window geometry. A `chromespaces://switch?profile=…` URL can request a switch to an existing profile; it does not expose arbitrary command execution.

When access to profile metadata is denied, the app reads Chrome’s English Profiles menu and looks for matching artwork in existing launchers. Shortcuts configured in this mode use the displayed profile title.

Optional launchers contain profile names, icons, profile directory IDs, and the main app path. They live under `~/Applications/Chrome Spaces Profiles` and must not be committed or shared as generic releases. The optional sync helper stores fingerprints and logs under `~/Library/Application Support/Chrome Spaces`, and registers a local LaunchAgent under `~/Library/LaunchAgents`.

Dock pinning changes the global minimize-to-application preference. Automatic cleanup moves only validated generated launchers for deleted profiles to Trash; it does not delete Chrome profiles. The helper may restart Dock when icons or entries change.

Local build products, Dock backups, diagnostic histories, and credentials are excluded by `.gitignore`. Review any screenshots or command output before posting an issue.
