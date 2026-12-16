const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const root = path.join(__dirname, '..');
const read = file => fs.readFileSync(path.join(root, file), 'utf8');
const languages = fs.readdirSync(path.join(root, '_locales')).filter(l => fs.existsSync(path.join(root, '_locales', l, 'messages.json'))).sort();
const locales = Object.fromEntries(languages.map(l => [l, JSON.parse(read(`_locales/${l}/messages.json`))]));
// Apple catalogs and Intl use BCP 47; WebExtensions use underscore-based
// region names, including zh_CN for Simplified Chinese.
const registry = JSON.parse(read('../Localization/locales.json'));
const webToNative = Object.fromEntries(Object.entries(registry.appLanguages).map(([native, row]) => [row.webExtension, native]));
const nativeLocale = language => webToNative[language];
const nativeLanguages = Object.keys(registry.appLanguages).sort();
const unsupportedLanguage = 'zz';
const expectedLanguages = Object.keys(webToNative).sort();
const rtlLanguages = new Set(Object.values(registry.appLanguages).filter(row => row.direction === 'rtl').map(row => row.webExtension));
const direction = language => rtlLanguages.has(language) ? 'rtl' : 'ltr';
const placeholders = value => (value.replaceAll('$$', '').match(/\$\d+/g) || []).sort();

test('every localized manifest description meets the Safari upload limit', () => {
  const manifest = JSON.parse(read('manifest.json'));
  const match = /^__MSG_(.+)__$/.exec(manifest.description);
  assert.ok(match, 'Manifest description must reference a localized message');
  for (const [language, messages] of Object.entries(locales)) {
    const description = messages[match[1]]?.message;
    assert.equal(typeof description, 'string', `${language}: missing description string`);
    assert.ok(description.trim(), `${language}: empty description`);
    assert.ok(description.length <= 112, `${language}: description has ${description.length} characters; Safari allows 112`);
  }
});

test('all WebExtension translations have matching keys and substitutions', () => {
  assert.deepEqual(languages, expectedLanguages);
  assert.ok(!locales[unsupportedLanguage], 'Fallback fixture must remain unsupported');
  for (const [lang, messages] of Object.entries(locales)) {
    assert.deepEqual(Object.keys(messages).sort(), Object.keys(locales.en).sort());
    for (const [key, { message }] of Object.entries(messages)) {
      assert.ok(message.trim(), `${lang}: ${key}`);
      assert.deepEqual(placeholders(message), placeholders(locales.en[key].message), `${lang}: ${key}`);
    }
  }
  for (const file of ['app.html', 'blocked.html']) {
    for (const match of read(file).matchAll(/data-i18n(?:-aria)?="([^"]+)"/g)) {
      assert.ok(locales.en[match[1]], match[1]);
    }
  }
});

test('regional locale names are valid for date, number and duration formatting', () => {
  for (const [language, messages] of Object.entries(locales)) {
    const locale = messages.locale.message;
    assert.equal(locale, nativeLocale(language));
    assert.equal(Intl.getCanonicalLocales(locale)[0], locale);
    assert.equal(Intl.DateTimeFormat.supportedLocalesOf([locale]).length, 1, language);
    assert.ok(new Intl.DateTimeFormat(locale).format(new Date('2026-09-20T12:00:00Z')));
    assert.ok(new Intl.NumberFormat(locale, { style: 'unit', unit: 'minute' }).format(2));
    assert.ok(new Intl.RelativeTimeFormat(locale).format(-2, 'hour'));
  }
});

test('native catalog translations have matching format arguments', () => {
  const catalog = JSON.parse(read('../Localization/Localizable.xcstrings'));
  function args(value) {
    return [...value.matchAll(/%(?:(\d+)\$)?(lld|@)/g)].map((m, i) => `${m[1] || i + 1}:${m[2]}`).sort();
  }
  for (const [key, entry] of Object.entries(catalog.strings)) {
    if (entry.shouldTranslate === false) continue;
    assert.deepEqual(Object.keys(entry.localizations).sort(), nativeLanguages, key);
    for (const lang of languages) {
      const unit = entry.localizations[nativeLocale(lang)].stringUnit;
      assert.equal(unit.state, 'translated', `${lang}: ${key}`);
      assert.ok(unit.value.trim());
      assert.deepEqual(args(unit.value), args(key), `${lang}: ${key}`);
    }
  }
});

function harness(requested) {
  const messages = locales[requested] || locales.en;
  const elements = new Map();
  for (const [, id] of read('blocked.html').matchAll(/id="([^"]+)"/g)) {
    elements.set(id, { textContent: '', dataset: {}, setAttribute() {}, addEventListener() {} });
  }
  const context = vm.createContext({
    Intl, URLSearchParams, setInterval: () => 0,
    location: { search: '?host=youtube' },
    document: { documentElement: {}, querySelectorAll: () => [], getElementById: id => elements.get(id) },
    browser: { i18n: { getMessage(key, substitutions = []) {
      assert.ok(messages[key], `missing key ${key}`);
      const values = Array.isArray(substitutions) ? substitutions : [substitutions];
      return messages[key].message.replace(/\$\$|\$(\d+)/g, (m, n) => m === '$$' ? '$' : values[Number(n) - 1] || '');
    } } }
  });
  vm.runInContext(read('i18n.js'), context);
  return { context, elements };
}

for (const language of [...languages, unsupportedLanguage]) {
  const expected = (locales[language] || locales.en).blockedTitle.message.replace('$1', 'YouTube');
  test(`${language}: blocked page renders title, links and localized time`, () => {
    const { context, elements } = harness(language);
    vm.runInContext(read('blocked.js'), context);
    assert.equal(elements.get('blocked-title').textContent, expected);
    assert.equal(context.document.documentElement.lang, locales[language] ? nativeLocale(language) : 'en');
    assert.equal(context.document.documentElement.dir, direction(language));
    assert.equal(elements.get('back-link').href, 'https://www.youtube.com/');
    assert.ok(context.Unscroll.i18n.duration(61000).length);
    assert.ok(!context.Unscroll.i18n.t('storiesTime', context.Unscroll.i18n.duration(1000)).includes('$1'));
    if (language === 'en') assert.ok(context.Unscroll.i18n.t('quoteTeam').includes('$400k'));
  });
}

test('all content scripts load i18n before site-specific code', () => {
  const manifest = JSON.parse(read('manifest.json'));
  assert.equal(manifest.default_locale, 'en');
  assert.equal(manifest.description, '__MSG_extensionDescription__');
  for (const script of manifest.content_scripts) {
    assert.ok(script.js.indexOf('i18n.js') >= 0);
    assert.ok(script.js.indexOf('i18n.js') < script.js.length - 1);
  }
});

function popupHarness(language, namespace, tabURL, tabError = false) {
  const { context } = harness(language);
  class Element {
    constructor(tag = 'div') {
      this.tagName = tag;
      this.dataset = {};
      this.children = [];
      this.listeners = {};
      this.classes = new Set();
      this.classList = {
        toggle: (name, enabled) => enabled ? this.classes.add(name) : this.classes.delete(name),
        add: name => this.classes.add(name),
        remove: name => this.classes.delete(name)
      };
    }
    appendChild(el) { this.children.push(el); }
    prepend(el) {
      this.children = this.children.filter(child => child !== el);
      this.children.unshift(el);
    }
    addEventListener(name, callback) { this.listeners[name] = callback; }
    setAttribute(name, value) { this[name] = value; }
    querySelectorAll(tag) {
      return this.children.flatMap(el => [...(el.tagName === tag ? [el] : []), ...el.querySelectorAll(tag)]);
    }
  }
  const elements = new Map();
  const translated = [];
  for (const match of read('app.html').matchAll(/<([a-z][\w-]*)\b([^>]*)>/g)) {
    const el = new Element(match[1]);
    const id = match[2].match(/\bid="([^"]+)"/);
    const key = match[2].match(/\bdata-i18n="([^"]+)"/);
    if (id) elements.set(id[1], el);
    if (key) { el.dataset.i18n = key[1]; translated.push(el); }
  }
  const state = { strictModeUntil: 0, onboardingDone: false, rulesFetchedAt: Date.now() / 1000 - 120, toggles: { youtube: 'shorts' } };
  const calls = [];
  const api = context.browser;
  context.URL = URL;
  api.tabs = { query(query, callback) {
    assert.equal(query.active, true);
    assert.equal(query.currentWindow, true);
    if (tabError) {
      if (!callback) return Promise.reject(new Error("No tab access"));
      api.runtime.lastError = { message: "No tab access" };
      callback();
      delete api.runtime.lastError;
      return;
    }
    const tabs = tabURL ? [{ url: tabURL }] : [];
    if (callback) callback(tabs);
    else return Promise.resolve(tabs);
  } };
  api.runtime = {
    getURL: name => `safari-web-extension://test/${name}`,
    id: 'safari-localization-test',
    sendMessage(message, callback) {
      calls.push(message);
      const response = { ok: true, state };
      if (callback) callback(response);
      else return Promise.resolve(response);
    }
  };
  context[namespace] = api;
  if (namespace === 'chrome') delete context.browser;
  context.popupTimers = [];
  context.setInterval = callback => { context.popupTimers.push(callback); return 1; };
  context.window = {};
  context.document = {
    body: new Element(), documentElement: {},
    getElementById: id => elements.get(id),
    createElement: tag => new Element(tag),
    querySelectorAll: selector => selector === '[data-i18n]' ? translated : []
  };
  vm.runInContext(read('config.js'), context);
  vm.runInContext(read('i18n.js'), context);
  // Expose refresh inside the fixture only; production has no WKWebView bridge.
  vm.runInContext(read('app.js').replace('  refreshState();', '  globalThis.refreshPopup = refreshState; refreshState();'), context);
  return { context, elements, translated, calls, state };
}

for (const namespace of ['browser', 'chrome']) {
  for (const language of [...languages, unsupportedLanguage]) {
    test(`${namespace}/${language}: popup localizes independent switches, status and strict lock`, async () => {
      const { context, elements, translated, calls, state } = popupHarness(language, namespace);
      await context.refreshPopup();
      const messages = locales[language] || locales.en;
      assert.equal(context.document.documentElement.lang, messages.locale.message);
      assert.equal(context.document.documentElement.dir, direction(language));
      assert.ok(calls.some(call => call.action === 'getState'));
      assert.ok(!read('app.html').includes('id="onboarding"'));
      assert.equal(translated.find(el => el.dataset.i18n === 'strictMode').textContent, messages.strictMode.message);
      const switches = elements.get('sites').querySelectorAll('input');
      assert.equal(switches.length, 35);
      assert.equal(switches[0].dataset.feature, 'all');
      assert.equal(switches[0].checked, false);
      assert.equal(switches[1].checked, true);
      const homeFeed = switches.find(input => input.dataset.site === 'youtube' && input.dataset.feature === 'hideHomeFeed');
      assert.equal(homeFeed.checked, false);
      assert.equal(homeFeed.disabled, false);
      const youtubeFeed = switches.find(input => input.dataset.site === 'youtube' && input.dataset.feature === 'feed');
      const tiktokFeed = switches.find(input => input.dataset.site === 'tiktok' && input.dataset.feature === 'feed');
      assert.equal(tiktokFeed.checked, false);
      assert.equal(tiktokFeed.disabled, true, 'Whole-site blocking takes priority by default');
      const stories = switches.find(input => input.dataset.site === 'instagram' && input.dataset.feature === 'stories');
      assert.equal(stories.checked, false);
      assert.equal(stories.disabled, false);
      assert.equal(youtubeFeed.checked, false);
      assert.equal(youtubeFeed.disabled, false);
      const labels = elements.get('sites').querySelectorAll('span');
      assert.equal(elements.get('sites').querySelectorAll('strong')[0].textContent, 'YouTube');
      assert.ok(labels.some(label => label.textContent === messages.blockShorts.message));
      assert.ok(labels.some(label => label.textContent === messages.blockInfiniteFeed.message));
      assert.ok(labels.some(label => label.textContent === messages.stories.message));
      assert.ok(labels.some(label => label.textContent === messages.hideHomeFeed.message));
      assert.ok(elements.get('rules-status').textContent.startsWith(messages.rulesRelative.message.split('$1')[0]));
      state.strictModeUntil = Date.now() / 1000 + 3600;
      await context.refreshPopup();
      for (const input of switches) {
        const wholeSite = context.Unscroll.normalizeSiteSettings(input.dataset.site, state.toggles[input.dataset.site]).all;
        assert.equal(input.disabled, input.dataset.feature === 'all' || input.checked || wholeSite);
      }
      assert.equal(youtubeFeed.disabled, false, 'Strict mode permits strengthening the policy');
      assert.ok(elements.get('strict-toggle').disabled);
      assert.ok(elements.get('strict-banner-text').textContent.startsWith(messages.strictUntil.message.split('$1')[0]));
    });
  }
}

for (const language of [...languages, unsupportedLanguage]) {
  test(`${language}: content localization is isolated from the host document`, () => {
    const { context } = harness(language);
    const host = { lang: 'de', dir: 'ltr' };
    context.document.documentElement = host;
    vm.runInContext(read('i18n.js'), context);
    assert.deepEqual(host, { lang: 'de', dir: 'ltr' });
    const overlay = {};
    context.Unscroll.i18n.setLocale(overlay);
    assert.equal(overlay.lang, (locales[language] || locales.en).locale.message);
    assert.equal(overlay.dir, direction(language));
    assert.deepEqual(host, { lang: 'de', dir: 'ltr' });
    for (const ms of [-1000, 0, 59000, 60000, 61000, 3600000, 3660000, 86400000]) {
      const text = context.Unscroll.i18n.duration(ms);
      assert.ok(text.trim());
      assert.doesNotMatch(text, /NaN|undefined|\$\d/);
    }
  });
}

test('RTL translations isolate substitutions and preserve literal dollar amounts', () => {
  const catalog = JSON.parse(read('../Localization/Localizable.xcstrings'));
  const balanced = (text, label) => {
    let depth = 0;
    for (const char of text) {
      if (/[\u2066-\u2068]/.test(char)) depth++;
      if (char === '\u2069') depth--;
      assert.ok(depth >= 0, label);
    }
    assert.equal(depth, 0, label);
  };
  for (const language of rtlLanguages) {
    const { context } = harness(language);
    assert.ok(context.Unscroll.i18n.t('quoteTeam').includes('$400k'), language);
    assert.ok(context.Unscroll.i18n.t('blockedTitle', 'YouTube').includes('\u2068YouTube\u2069'));
    for (const [key, { message }] of Object.entries(locales[language])) balanced(message, `${language}/${key}`);
    for (const [key, entry] of Object.entries(catalog.strings)) {
      if (entry.shouldTranslate === false) continue;
      const value = entry.localizations[nativeLocale(language)].stringUnit.value;
      balanced(value, `${language}/${key}`);
      for (const match of value.matchAll(/%(?:\d+\$)?(?:@|lld)/g)) {
        assert.equal(value[match.index - 1], '\u2068', key);
        assert.equal(value[match.index + match[0].length], '\u2069', key);
      }
    }
  }
});

test('extension CSS and overlays use logical direction without changing host direction', () => {
  for (const file of ['app.css', 'blocked.css']) {
    assert.doesNotMatch(read(file), /(?:text-align\s*:\s*(?:left|right)|(?:margin|padding|border)-(?:left|right)\s*:|^\s*(?:left|right)\s*:)/m, file);
  }
  for (const file of ['content/instagram.js', 'content/facebook.js', 'content/youtube.js']) {
    assert.match(read(file), /ns\.i18n\.setLocale\(wrap\)/);
    assert.doesNotMatch(read(file), /(?:document\.documentElement|root)\.(?:dir|lang)\s*=/);
  }
  const project = read('../project.yml');
  assert.equal((project.match(/path: Localization/g) || []).length, 10);
  assert.equal((project.match(/path: WebExt\/_locales/g) || []).length, 2);
});

test('popup sends a feature write and restores the state after a rejected save', async () => {
  const { context, elements, state } = popupHarness('ru', 'browser');
  state.toggles.instagram = { shorts: false, feed: true, all: false };
  await context.refreshPopup();
  const inputs = elements.get('sites').querySelectorAll('input');
  const reels = inputs.find(input => input.dataset.site === 'instagram' && input.dataset.feature === 'shorts');
  const feed = inputs.find(input => input.dataset.site === 'instagram' && input.dataset.feature === 'feed');
  let payload;
  context.browser.runtime.sendMessage = async message => {
    payload = message.payload;
    return { ok: false, reason: 'no_response' };
  };
  reels.checked = true;
  await elements.get('sites').listeners.change({ target: reels });
  assert.deepEqual(JSON.parse(JSON.stringify(payload)), { site: 'instagram', feature: 'shorts', enabled: true });
  assert.equal(reels.checked, false);
  assert.equal(feed.checked, true);
  assert.equal(reels.disabled, false);
  assert.equal(elements.get('rules-status').textContent, locales.ru.settingsSaveFailed.message);
});

test('whole-site blocking disables content controls without changing their checks', async () => {
  const { context, elements, state } = popupHarness('en', 'browser');
  const flags = state.toggles.facebook = { shorts: false, feed: true, all: true };
  await context.refreshPopup();
  const controls = elements.get('sites').querySelectorAll('input').filter(input => input.dataset.site === 'facebook');
  assert.deepEqual(controls.map(input => [input.checked, input.disabled]), [[true, false], [false, true], [true, true], [false, true]]);
  flags.all = false;
  await context.refreshPopup();
  assert.deepEqual(controls.map(input => [input.checked, input.disabled]), [[false, false], [false, false], [true, false], [false, false]]);
});

for (const namespace of ['browser', 'chrome']) {
  for (const [url, expected] of [
    ['https://www.youtube.com/watch?v=123', 'youtube'],
    ['https://m.youtube.com/', 'youtube'],
    ['https://www.instagram.com/reels/', 'instagram'],
    ['https://twitter.com/home', 'x'],
    ['https://www.facebook.com/', 'facebook'],
    ['https://www.tiktok.com/', 'tiktok'],
    ['safari-web-extension://test/blocked.html?host=instagram', 'instagram'],
    ['safari-web-extension://other/blocked.html?host=instagram', null],
    ['https://youtube.com.evil.example/', null],
    ['https://notyoutube.com/', null],
    ['https://example.com/blocked.html?host=youtube', null],
    ['file:///youtube.com', null],
    [undefined, null]
  ]) test(`${namespace}: popup expands only the active site: ${url}`, async () => {
    const { context, elements } = popupHarness('en', namespace, url);
    await context.refreshPopup();
    const sections = elements.get('sites').children;
    assert.deepEqual(sections.filter(el => el.open).map(el => el['aria-label']),
      expected ? [context.Unscroll.SITE_LABELS[expected]] : []);
    const originalOrder = Array.from(context.Unscroll.SITES);
    const expectedOrder = expected
      ? [expected, ...originalOrder.filter(site => site !== expected)] : originalOrder;
    assert.deepEqual(sections.map(el => el['aria-label']),
      expectedOrder.map(site => context.Unscroll.SITE_LABELS[site]));
    assert.equal(sections.length, 8);
    assert.ok(sections.every(el => el.tagName === 'details'));
    assert.ok(sections.every(el => fs.existsSync(path.join(root, el.children[0].children[0].src))));
  });
  test(`${namespace}: failed tab access still loads controls`, async () => {
    const { context, elements, state } = popupHarness('en', namespace, undefined, true);
    await context.refreshPopup();
    for (const input of elements.get('sites').querySelectorAll('input')) {
      const wholeSite = context.Unscroll.normalizeSiteSettings(input.dataset.site, state.toggles[input.dataset.site]).all;
      assert.equal(input.disabled, input.dataset.feature !== 'all' && wholeSite);
    }
    assert.ok(elements.get('sites').children.every(el => !el.open));
  });
  test(`${namespace}: automatic expansion respects manual interaction`, async () => {
    const { context, elements } = popupHarness('en', namespace, 'https://youtube.com/');
    elements.get('sites').children[1].children[0].listeners.click();
    await context.refreshPopup();
    assert.ok(elements.get('sites').children.every(el => !el.open));
  });
}

for (const namespace of ['browser', 'chrome']) {
  test(`${namespace}: strict cancellation expires locally without renewing or polling`, async () => {
    const { context, elements, calls, state } = popupHarness('en', namespace);
    context.testNow = Date.now();
    vm.runInContext('Date.now = () => globalThis.testNow', context);
    state.strictModeUntil = context.testNow / 1000 + 86400;
    state.strictModeStartedAt = context.testNow / 1000;
    await context.refreshPopup();
    assert.equal(elements.get('strict-toggle').disabled, false);
    assert.equal(elements.get('sites').querySelectorAll('input')[1].disabled, true);
    const count = calls.length;
    context.testNow += 59999;
    context.popupTimers.forEach(tick => tick());
    assert.equal(elements.get('strict-toggle').disabled, false);
    context.testNow += 1;
    context.popupTimers.forEach(tick => tick());
    assert.equal(elements.get('strict-toggle').disabled, true);
    assert.equal(calls.length, count, 'Timer must not call native messaging or any network');
  });
}
