# Contributing

Build with `swift build` and run `swift run ChromeSpacesChecks` before submitting a pull request. Explain the behavior change and what was verified. Use synthetic profiles and temporary files in automated tests; never make automated checks change real Chrome data or Dock settings.

Keep Chrome integration local and permission-minimal. Do not patch browser binaries, write Chrome preference files directly, add remote debugging requirements, or silently install extensions. Native-menu behavior and duplicate-name rejection are intentional.

Document manual test limitations. Compilation and successful AX calls are not proof that a UI action completed. For live tests, verify the resulting active profile, visible windows, and geometry. Avoid uploading profile inventories, avatar photos, tokens, local paths, or unredacted screenshots.

Optional install and maintenance commands must clearly state their effects on Dock settings and login behavior. Preserve unrelated Dock entries and use Trash for generated launchers rather than irreversible deletion.
