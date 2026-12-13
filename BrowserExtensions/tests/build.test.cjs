const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { test } = require('node:test');

const HERE = path.join(__dirname, '..');
const REPO = path.join(HERE, '..');

test('the Xcode project never references BrowserExtensions', () => {
  // Browser ports must not reach the Safari/iOS/macOS app bundles.
  assert.doesNotMatch(fs.readFileSync(path.join(REPO, 'project.yml'), 'utf8'), /BrowserExtensions/);
});

test('Chrome build derives a valid MV3 package from WebExt', () => {
  const out = fs.mkdtempSync(path.join(os.tmpdir(), 'slowth-chrome-'));
  try {
    execFileSync(process.execPath, [path.join(HERE, 'build.mjs'), 'chrome', '--out', out, '--no-zip'], { stdio: 'pipe' });
    const webext = JSON.parse(fs.readFileSync(path.join(REPO, 'WebExt', 'manifest.json'), 'utf8'));
    const manifest = JSON.parse(fs.readFileSync(path.join(out, 'manifest.json'), 'utf8'));
    const version = JSON.parse(fs.readFileSync(path.join(HERE, 'Chrome', 'target.json'), 'utf8')).version;
    assert.equal(manifest.version, version);
    assert.ok(fs.readFileSync(path.join(out, 'app.html'), 'utf8').includes(`Slowth v${version}<`));
    assert.deepEqual(manifest.background, { service_worker: 'service-worker.js' });
    assert.ok(!manifest.permissions.includes('nativeMessaging'));
    assert.ok(!manifest.permissions.includes('scripting'));
    assert.deepEqual(manifest.content_scripts, webext.content_scripts);
    assert.deepEqual(manifest.host_permissions, webext.host_permissions);

    const worker = fs.readFileSync(path.join(out, 'service-worker.js'), 'utf8');
    const imported = [...worker.matchAll(/"([^"]+)"/g)].map(m => m[1]);
    assert.deepEqual(imported.filter(f => f !== 'local-backend.js'), webext.background.scripts);
    assert.ok(imported.indexOf('local-backend.js') < imported.indexOf('rules-loader.js'));

    assert.ok(!fs.existsSync(path.join(out, 'tests')));
    for (const locale of fs.readdirSync(path.join(out, '_locales'))) {
      const messages = JSON.parse(fs.readFileSync(path.join(out, '_locales', locale, 'messages.json'), 'utf8'));
      assert.match(messages.extensionDescription.message, /Chrome/, locale);
      assert.doesNotMatch(messages.extensionDescription.message, /Safari/, locale);
    }
  } finally {
    fs.rmSync(out, { recursive: true, force: true });
  }
});
