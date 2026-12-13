const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { test } = require('node:test');

const HERE = path.join(__dirname, '..');
const REPO = path.join(HERE, '..');
const readJSON = file => JSON.parse(fs.readFileSync(file, 'utf8'));

test('Firefox build derives a valid MV3 add-on from WebExt', () => {
  const out = fs.mkdtempSync(path.join(os.tmpdir(), 'slowth-firefox-'));
  try {
    execFileSync(process.execPath, [path.join(HERE, 'build.mjs'), 'firefox', '--out', out, '--no-zip'], { stdio: 'pipe' });
    const webext = readJSON(path.join(REPO, 'WebExt', 'manifest.json'));
    const manifest = readJSON(path.join(out, 'manifest.json'));

    const version = JSON.parse(fs.readFileSync(path.join(HERE, 'Firefox', 'target.json'), 'utf8')).version;
    assert.equal(manifest.version, version);
    assert.ok(fs.readFileSync(path.join(out, 'app.html'), 'utf8').includes(`Slowth v${version}<`));
    assert.deepEqual(manifest.content_scripts, webext.content_scripts);
    assert.deepEqual(manifest.host_permissions, webext.host_permissions);
    assert.ok(!manifest.permissions.includes('nativeMessaging'));
    assert.ok(!manifest.permissions.includes('scripting'));

    // Event page (Firefox MV3): same scripts as Safari, backend before the
    // loader that calls sendNativeMessage, permissions helper last.
    assert.deepEqual(Object.keys(manifest.background), ['scripts']);
    const scripts = manifest.background.scripts;
    assert.deepEqual(scripts.filter(f => !['local-backend.js', 'permissions.js'].includes(f)), webext.background.scripts);
    assert.equal(scripts.indexOf('local-backend.js'), scripts.indexOf('config.js') + 1);
    assert.equal(scripts.at(-1), 'permissions.js');

    // The add-on ID is permanent once published on AMO.
    const gecko = manifest.browser_specific_settings.gecko;
    assert.equal(gecko.id, 'slowth@malina.page');
    assert.deepEqual(gecko.data_collection_permissions, { required: ['none'] });
    assert.ok(Number.parseFloat(gecko.strict_min_version) >= 142);

    for (const file of ['permissions.html', 'permissions-page.js']) assert.ok(fs.existsSync(path.join(out, file)), file);
    assert.ok(!fs.existsSync(path.join(out, 'tests')));

    // Firefox accepts every WebExt locale: none dropped, store text rebranded,
    // permission-page strings present (en fallback where untranslated).
    const locales = fs.readdirSync(path.join(REPO, 'WebExt', '_locales')).filter(l => !l.startsWith('.'));
    assert.deepEqual(fs.readdirSync(path.join(out, '_locales')).sort(), locales.sort());
    for (const locale of locales) {
      const messages = readJSON(path.join(out, '_locales', locale, 'messages.json'));
      assert.match(messages.extensionDescription.message, /Firefox/, locale);
      assert.doesNotMatch(messages.extensionDescription.message, /Safari/, locale);
      for (const key of ['firefoxPermissionsBody', 'firefoxPermissionsGrant', 'firefoxPermissionsDone']) {
        assert.ok(messages[key]?.message, `${locale}: ${key}`);
      }
    }
    assert.equal(readJSON(path.join(out, '_locales', 'ru', 'messages.json')).firefoxPermissionsGrant.message, 'Разрешить доступ');

    // Every data-i18n key on the permissions page exists.
    const html = fs.readFileSync(path.join(out, 'permissions.html'), 'utf8');
    const en = readJSON(path.join(out, '_locales', 'en', 'messages.json'));
    for (const [, key] of html.matchAll(/data-i18n="([^"]+)"/g)) assert.ok(en[key], key);
  } finally {
    fs.rmSync(out, { recursive: true, force: true });
  }
});
