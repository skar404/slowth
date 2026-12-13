const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');

const SCRIPT = path.join(__dirname, '..', 'release.mjs');
const run = tag => spawnSync(process.execPath, [SCRIPT, tag], { encoding: 'utf8' });
const version = name => require(path.join(__dirname, '..', name, 'target.json')).version;

test('release tags name a port and its current target.json version', () => {
  for (const [name, dir] of [['chrome', 'Chrome'], ['firefox', 'Firefox']]) {
    const result = run(`${name}-${version(dir)}`);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, new RegExp(`^target=${name}$`, 'm'));
    assert.match(result.stdout, new RegExp(`^zip=BrowserExtensions/dist/slowth-${name}-`, 'm'));
  }
});

test('app tags, stale versions and malformed tags are rejected', () => {
  for (const tag of [`v${version('Chrome')}`, 'chrome-2000.1.1', 'chrome-2026.01.1', 'chrome-v2026.12.1', `chrome-v${version('Chrome')}`,
    'safari-2026.12.1', 'chrome-2026.12.1rc1', 'Chrome-2026.12.1', 'chrome/2026.12.1', '']) {
    assert.notEqual(run(tag).status, 0, tag);
  }
});
