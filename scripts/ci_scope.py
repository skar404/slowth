#!/usr/bin/env python3
"""Classify changed paths conservatively before selecting required CI jobs."""
import argparse
import re
import subprocess

WEBSITE_FILES = {
    'scripts/render_slowth.py', 'scripts/check_slowth.py',
    'scripts/check_slowth_live.py', 'scripts/test_slowth_seo.py',
    'scripts/render_privacy.py', '.github/workflows/website.yml',
    # Routing changes are covered by the scope job's own tests and the required website job.
    '.github/workflows/ci.yml', 'scripts/ci_scope.py', 'tests/test_ci_scope.py',
}


BROWSERS = ('chrome', 'firefox')
# Inputs of the browser builds: they read nothing else (see BrowserExtensions/build.mjs).
BROWSER_FILES = {'.github/workflows/browser-release.yml'}
# The Android app shares no code with the others: android/ reads nothing outside itself.
ANDROID_FILES = {'.github/workflows/android-release.yml'}
JOBS = ('website', 'apps', *BROWSERS, 'android')


def jobs_for(path):
    """Jobs whose result a changed path can affect. Unknown paths reach the apps job."""
    if path.startswith('website/') or path in WEBSITE_FILES:
        return {'website'}
    if path.startswith('WebExt/'):
        # Shared extension code: bundled into Safari and built into every browser port.
        return {'apps', *BROWSERS}
    if path.startswith('BrowserExtensions/'):
        port = path.split('/')[1].lower()
        return {port} if port in BROWSERS else set(BROWSERS)
    if path in BROWSER_FILES:
        return set(BROWSERS)
    if path.startswith('android/') or path in ANDROID_FILES:
        return {'android'}
    return {'apps'}


def classify(diff, event):
    """Read git --name-status -z --no-renames; unknown/empty input requires every source job."""
    full = {'readme_only': False, 'website': False, 'apps': True,
            **{browser: True for browser in BROWSERS}, 'android': True}
    if event not in {'pull_request', 'push'} or not diff:
        return full
    fields = diff.split(b'\0')
    if fields[-1] != b'' or (len(fields) - 1) % 2:
        return full
    entries = list(zip(fields[:-1:2], fields[1:-1:2]))
    if any(status not in {b'A', b'M', b'D'} for status, _ in entries):
        return full
    # Editing README.md alone needs no job: no build or test reads its text. Adding or
    # deleting it, or any other path alongside it, still selects jobs as usual.
    readme_only = entries == [(b'M', b'README.md')]
    result = {'readme_only': readme_only}
    paths = [path.decode('utf-8', errors='surrogateescape') for _, path in entries]
    needed = set() if readme_only else set().union(*(jobs_for(path) for path in paths))
    result.update({job: job in needed for job in JOBS})
    return result


def detect(event, base, head):
    if event not in {'pull_request', 'push'} or not all(
        re.fullmatch(r'[0-9a-fA-F]{40}', ref or '') and set(ref) != {'0'} for ref in [base, head]
    ):
        return classify(b'', event)
    # PRs use their merge base; pushes inspect everything changed by that push.
    revision = base + ('...' if event == 'pull_request' else '..') + head
    result = subprocess.run(['git', 'diff', '--name-status', '-z', '--no-renames', revision, '--'],
                            capture_output=True, check=False)
    return classify(result.stdout if result.returncode == 0 else b'', event)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--event', required=True)
    parser.add_argument('--base', default='')
    parser.add_argument('--head', default='')
    args = parser.parse_args()
    for key, value in detect(args.event, args.base, args.head).items():
        print(f'{key}={str(value).lower()}')


if __name__ == '__main__':
    main()
