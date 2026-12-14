#!/usr/bin/env python3
"""Inspect staged and working Git content for local data and common credentials.

This is a narrow pre-publication check, not a substitute for reviewing the diff.
It prints filenames and rule names only, never matching secret values.
"""
import pathlib
import re
import subprocess
import sys

paths = sorted(set(filter(None, subprocess.check_output(
    ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z']
).decode().split('\0'))))
tracked = set(filter(None, subprocess.check_output(['git', 'ls-files', '-z']).decode().split('\0')))
patterns = {
    'absolute home directory': re.compile(rb'/(?:Users|home)/[A-Za-z0-9_.-]+/'),
    'email address': re.compile(rb'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
    'private key': re.compile(rb'-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----'),
    'GitHub token': re.compile(rb'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b'),
    'OpenAI-style key': re.compile(rb'\bsk-(?:proj-)?[A-Za-z0-9_-]{32,}\b'),
    'AWS access key': re.compile(rb'\b(?:AKIA|ASIA)[A-Z0-9]{16}\b'),
    'Slack token': re.compile(rb'\bxox[baprs]-[A-Za-z0-9-]{20,}\b'),
    'Google API key': re.compile(rb'\bAIza[A-Za-z0-9_-]{35}\b'),
}
forbidden_parts = {'.build', '.local-state', 'dist', '~', 'node_modules', '.aws', '.ssh'}
errors = []
for path in filter(None, paths):
    parts = pathlib.PurePosixPath(path).parts
    if forbidden_parts.intersection(parts) or any(p.endswith('.app') for p in parts):
        errors.append((path, 'generated or private directory'))
    if path.startswith('docs/') and path.endswith('-results.json'):
        errors.append((path, 'raw local diagnostic report'))
    filename = pathlib.PurePosixPath(path).name
    if (filename == '.env' or filename.startswith('.env.') and filename != '.env.example'
            or filename in {'Local State', 'Cookies', 'Login Data', 'launchers.json'}
            or pathlib.PurePosixPath(path).suffix in {'.p12', '.p8', '.key', '.mobileprovision'}):
        errors.append((path, 'private data or credential file'))
    versions = []
    if path in tracked:
        versions.append(('staged', subprocess.check_output(['git', 'show', ':' + path])))
    file = pathlib.Path(path)
    if file.is_symlink():
        errors.append((path, 'symlink requires manual privacy review'))
    elif file.is_file():
        versions.append(('working', file.read_bytes()))
    for version, data in versions:
        for name, pattern in patterns.items():
            if pattern.search(data):
                errors.append((path, f'{version}: {name}'))
if errors:
    for path, reason in errors:
        print(f'FAIL {path}: {reason}')
    sys.exit(1)
print(f'PASS: scanned {len(paths)} files (staged and working content); no matched private-data or credential rules.')
