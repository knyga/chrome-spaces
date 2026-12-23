# Uninstall

1. Quit Chrome Spaces from its menu bar. Normal quitting restores windows it minimized.
2. If installed, remove the optional icon-sync login helper:

   ```sh
   ./scripts/install-icon-sync.sh --uninstall
   ```

3. Remove generated profile launchers from Dock, then move `~/Applications/Chrome Spaces Profiles` and your `Chrome Spaces.app` bundle to Trash.
4. Optionally remove `~/Library/Application Support/Chrome Spaces` and reset app settings with `defaults delete dev.chromespaces.app`.
5. Remove Chrome Spaces from System Settings → Privacy & Security → System & App Protection Override (formerly Device Control and Data Access or Accessibility).

The global Dock preference “Minimize windows into application icon” can be changed back in System Settings → Desktop & Dock. Do not blindly restore an old full Dock backup: doing so would discard unrelated Dock changes made since the backup.

Uninstalling does not delete Chrome profiles, tabs, or saved Chrome settings. Vertical tabs enabled through Chrome remain enabled until changed in Chrome.
