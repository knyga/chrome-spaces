#!/usr/bin/env python3
"""Live test: switch only among explicitly supplied existing profile IDs; restore original."""
import argparse
import json
import pathlib
import re
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument('profiles', nargs='+', help='Existing Chrome profile directory IDs')
parser.add_argument('--rounds', type=int, default=3)
parser.add_argument('--single-window', action='store_true')
args = parser.parse_args()
if args.rounds < 1:
    parser.error('--rounds must be at least 1')
root = pathlib.Path(__file__).resolve().parent.parent
binary = root / '.build/debug/ChromeSpaces'

def run(*arguments):
    return subprocess.check_output([str(binary), *arguments], text=True, timeout=12)

def parse(text):
    return {'active': re.search(r'^Active: (.+)$', text, re.M).group(1),
            'windows': int(re.search(r'windows: (\d+)', text).group(1)),
            'visible': int(re.search(r'Visible windows: (\d+)', text).group(1))}

initial = parse(run('--diagnose'))
assert initial['active'] != 'unknown', 'Start with a regular Chrome window focused.'
results = []
try:
    for iteration in range(args.rounds):
        for profile in args.profiles:
            start = time.perf_counter()
            state = parse(run('--switch', profile, *(['--single-window'] if args.single_window else [])))
            if args.single_window:
                assert state['visible'] == 1, state
            assert state['active'] == profile, state
            results.append({**state, 'milliseconds': round((time.perf_counter() - start) * 1000, 1)})
    # AX can omit minimized windows; only compare this inventory in ordinary mode.
    if not args.single_window:
        warm_count = results[len(args.profiles) - 1]['windows']
        assert all(item['windows'] == warm_count for item in results[len(args.profiles):]), 'AX window inventory changed'
finally:
    restored = parse(run('--switch', initial['active'], *(['--single-window'] if args.single_window else [])))
print(json.dumps({'initial': initial, 'switches': results, 'restored': restored, 'passed': True}, indent=2))
