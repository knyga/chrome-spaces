#!/bin/zsh
# Explicit opt-in: installs a local login helper; never runs during a normal build.
set -euo pipefail
cd "${0:A:h:h}"
if [[ "${1:-}" != "--uninstall" ]]; then
  if [[ $# -gt 0 ]]; then
    print -u2 'Usage: scripts/install-icon-sync.sh [--uninstall]'
    exit 2
  fi
  swift build -c release --product SyncLauncherIcons
fi
python3 - "${1:-install}" <<'PY'
import os
import pathlib
import plistlib
import shutil
import subprocess
import sys
import time

home = pathlib.Path.home()
support = home / 'Library/Application Support/Chrome Spaces'
plist = home / 'Library/LaunchAgents/dev.chromespaces.icon-sync.plist'
service = f'gui/{os.getuid()}/dev.chromespaces.icon-sync'
executable = support / 'SyncLauncherIcons'
subprocess.run(['launchctl', 'bootout', service], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
if sys.argv[1] == '--uninstall':
    plist.unlink(missing_ok=True)
    executable.unlink(missing_ok=True)
    print('Removed the icon-sync login helper. Launchers, logs, Dock settings, and Chrome data were preserved.')
    sys.exit(0)
support.mkdir(parents=True, exist_ok=True)
plist.parent.mkdir(parents=True, exist_ok=True)
backup = support / 'dock-before-auto-sync.plist'
if not backup.exists():
    backup.write_bytes(subprocess.check_output(['defaults', 'export', 'com.apple.dock', '-']))
fresh = executable.with_suffix('.new')
shutil.copy2('.build/release/SyncLauncherIcons', fresh)
os.replace(fresh, executable)
plist.write_bytes(plistlib.dumps({
    'Label': 'dev.chromespaces.icon-sync',
    'ProgramArguments': [str(executable), '--watch'],
    'RunAtLoad': True, 'KeepAlive': {'SuccessfulExit': False},
    'ThrottleInterval': 10, 'ProcessType': 'Background',
    'StandardOutPath': str(support / 'icon-sync.log'),
    'StandardErrorPath': str(support / 'icon-sync-error.log'),
}))
for attempt in range(5):
    result = subprocess.run(['launchctl', 'bootstrap', f'gui/{os.getuid()}', str(plist)], capture_output=True, text=True)
    if result.returncode == 0:
        break
    time.sleep(1)
else:
    sys.exit(result.stderr.strip() or 'Could not start the helper.')
print('Installed icon sync at login. It updates launcher icons, removes deleted-profile shortcuts, and reloads Dock on changes.')
PY
