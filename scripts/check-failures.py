"""What scripts/check.sh's failure log says: how many runs, each test that failed with how often and when last, and the
tests that never failed in those runs, for finding tests that catch nothing.

    python3 -I scripts/check-failures.py [LOG]    (default: check-failures.tsv in the main working tree's .pending)
    --since 2026-12-01    only runs from that day on
    --never               list the tests that never failed (from the test files' own names)

The log has a line per step of each run ("step") and one per test that failed ("failed"), tab-separated: time,
commit, step, kind, text.
"""
import argparse
import collections
import os
import re
import subprocess
import sys


def default_log():
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], capture_output=True,
                            text=True, check=True).stdout.strip()
    return os.path.join(os.path.dirname(common), '.pending', 'check-failures.tsv')


def every_test(root):
    """Every test by its own name: "Target.Class test" for XCTest, "module.Class test" for unittest."""
    tests = set()
    for target in ('TinySAKitTests', 'TinySAScreenTests'):
        folder = os.path.join(root, 'Tests', target)
        for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            if not name.endswith('.swift'):
                continue
            klass = None
            for line in open(os.path.join(folder, name), encoding='utf-8'):
                m = re.match(r'\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase', line) or \
                    re.match(r'\s*extension\s+(\w+)\s*\{', line)
                if m:
                    klass = m.group(1)
                m = re.match(r'\s*func\s+(test\w*)\s*\(\s*\)', line)
                if m and klass:
                    tests.add(f'{target}.{klass} {m.group(1)}')
    folder = os.path.join(root, 'integrations', 'python')
    for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        if name.startswith('test') and name.endswith('.py'):
            klass = None
            for line in open(os.path.join(folder, name), encoding='utf-8'):
                m = re.match(r'class\s+(\w+)\(', line)
                if m:
                    klass = m.group(1)
                m = re.match(r'\s+def\s+(test\w*)\(', line)
                if m and klass:
                    tests.add(f'{name[:-3]}.{klass} {m.group(1)}')
    return tests


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('log', nargs='?')
    parser.add_argument('--since')
    parser.add_argument('--never', action='store_true')
    args = parser.parse_args()
    path = args.log or default_log()
    if not os.path.exists(path):
        print(f'No failure log yet at {path}: scripts/check.sh adds to it each run.')
        return 0
    runs = set()
    failures = collections.defaultdict(list)
    for line in open(path, encoding='utf-8'):
        parts = line.rstrip('\n').split('\t')
        if len(parts) < 5:
            continue
        time, commit, _step, kind, text = parts[:5]
        if args.since and time < args.since:
            continue
        if kind == 'step':
            runs.add((time[:16], commit))
        elif kind == 'failed':
            failures[text].append((time, commit))
    print(f'{len(runs)} runs logged in {path}' if runs else f'Nothing logged in {path}')
    for test, seen in sorted(failures.items(), key=lambda kv: (-len(kv[1]), kv[0])):
        last = max(seen)
        print(f'{len(seen):4}  {test}  (last {last[0]} on {last[1]})')
    if args.never:
        root = subprocess.run(['git', 'rev-parse', '--show-toplevel'], capture_output=True, text=True,
                              check=True).stdout.strip()
        never = sorted(every_test(root) - set(failures))
        print(f'\n{len(never)} tests never failed in these runs:')
        for test in never:
            print(f'      {test}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
