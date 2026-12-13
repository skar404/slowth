const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const WEBEXT = process.env.SLOWTH_WEBEXT || path.join(__dirname, '..', '..', 'WebExt');
const BACKEND = path.join(__dirname, '..', 'Standalone', 'local-backend.js');
const read = file => fs.readFileSync(file, 'utf8');
const plain = value => JSON.parse(JSON.stringify(value));
const HOUR = 3600 * 1000;

function setup(initial = {}) {
  const data = JSON.parse(JSON.stringify(initial));
  const chrome = {
    runtime: { lastError: undefined },
    storage: { local: {
      get(keys, cb) { cb(Object.fromEntries(keys.filter(k => k in data).map(k => [k, plain(data[k])]))); },
      set(items, cb) { Object.assign(data, plain(items)); cb(); }
    } }
  };
  const context = vm.createContext({ URL, chrome, Promise, Date, Object });
  vm.runInContext(read(path.join(WEBEXT, 'config.js')), context);
  vm.runInContext(read(BACKEND), context);
  const ns = context.Unscroll;
  let now = Date.UTC(2026, 11, 13, 12);
  ns.nativeBackend.now = () => now;
  const call = async payload => plain(await ns.nativeBackend.handle(payload));
  return { ns, chrome, data, call, advance: ms => { now += ms; }, get now() { return now; } };
}

test('fresh state uses the shared defaults', async () => {
  const { ns, call } = setup();
  const resp = await call({ action: 'getState' });
  assert.equal(resp.ok, true);
  for (const site of ns.SITES) assert.deepEqual(resp.state.toggles[site], plain(ns.DEFAULT_TOGGLES[site]));
  assert.equal(resp.state.strictModeUntil, 0);
  assert.equal(resp.state.rules, undefined);
});

test('toggles persist and invalid features are rejected', async () => {
  const { call, data } = setup();
  let resp = await call({ action: 'setToggle', site: 'youtube', feature: 'hideHomeFeed', enabled: true });
  assert.equal(resp.ok, true);
  assert.equal(resp.state.toggles.youtube.hideHomeFeed, true);
  assert.equal(data.slowthStore.toggles.youtube.hideHomeFeed, true);
  resp = await call({ action: 'getState' });
  assert.equal(resp.state.toggles.youtube.hideHomeFeed, true);
  for (const bad of [
    { site: 'youtube', feature: 'stories', enabled: true },
    { site: 'myspace', feature: 'all', enabled: true },
    { site: 'youtube', feature: 'shorts', enabled: 'yes' },
    { site: '__proto__', feature: 'all', enabled: true }
  ]) assert.deepEqual(await call({ action: 'setToggle', ...bad }), { ok: false, reason: 'invalid_args' });
});

test('legacy stored modes migrate through normalizeSiteSettings', async () => {
  const { call } = setup({ slowthStore: { toggles: { tiktok: 'off', instagram: 'feed' } } });
  const { state } = await call({ action: 'getState' });
  assert.equal(state.toggles.tiktok.all, false);
  assert.equal(state.toggles.instagram.feed, true);
});

test('strict mode only allows strengthening', async () => {
  const { call } = setup();
  await call({ action: 'setToggle', site: 'youtube', feature: 'shorts', enabled: false });
  const on = await call({ action: 'setStrictMode', enabled: true });
  assert.equal(on.ok, true);
  assert.ok(on.state.strictModeUntil > 0);
  assert.equal((await call({ action: 'setToggle', site: 'youtube', feature: 'shorts', enabled: true })).ok, true);
  const weaken = await call({ action: 'setToggle', site: 'youtube', feature: 'shorts', enabled: false });
  assert.equal(weaken.ok, false);
  assert.equal(weaken.reason, 'strict');
  assert.equal(weaken.state.toggles.youtube.shorts, true);
  assert.equal((await call({ action: 'setToggle', site: 'reddit', feature: 'all', enabled: true })).reason, 'strict');
  assert.deepEqual(await call({ action: 'saveRules', rules: '{}', etag: 'x' }), { ok: false, reason: 'strict' });
});

test('strict mode can be cancelled only during its first 60 seconds', async () => {
  const s = setup();
  const start = (await s.call({ action: 'setStrictMode', enabled: true })).state;
  assert.equal(start.strictModeUntil - start.strictModeStartedAt, 24 * 3600);
  s.advance(59 * 1000);
  // Repeated enabling renews neither the lock nor the grace period.
  assert.deepEqual((await s.call({ action: 'setStrictMode', enabled: true })).state.strictModeUntil, start.strictModeUntil);
  const cancelled = await s.call({ action: 'setStrictMode', enabled: false });
  assert.equal(cancelled.ok, true);
  assert.equal(cancelled.state.strictModeUntil, 0);

  await s.call({ action: 'setStrictMode', enabled: true });
  s.advance(60 * 1000);
  assert.equal((await s.call({ action: 'setStrictMode', enabled: false })).reason, 'strict');
  s.advance(24 * HOUR);
  assert.equal((await s.call({ action: 'setToggle', site: 'x', feature: 'shorts', enabled: false })).ok, true);
  assert.equal((await s.call({ action: 'setStrictMode', enabled: false })).ok, true);
});

test('legacy lock without a start time cannot be cancelled', async () => {
  const s = setup({ slowthStore: { strictModeUntil: Date.UTC(2026, 11, 14) / 1000 } });
  assert.equal((await s.call({ action: 'setStrictMode', enabled: false })).reason, 'strict');
});

test('rules, etag and attempts are stored', async () => {
  const s = setup();
  const resp = await s.call({ action: 'saveRules', rules: '{"version":99}', etag: 'W/"a"' });
  assert.equal(resp.ok, true);
  assert.equal(resp.state.rules, '{"version":99}');
  assert.equal(resp.state.rulesEtag, 'W/"a"');
  assert.equal(resp.state.rulesFetchedAt, s.now / 1000);
  assert.equal((await s.call({ action: 'rulesAttempt' })).ok, true);
  assert.equal(s.data.slowthStore.rulesLastAttemptAt, s.now / 1000);
  assert.deepEqual(await s.call({ action: 'saveRules' }), { ok: false, reason: 'invalid_args' });
});

test('feed reminder shows at most once per 7 calendar days', async () => {
  const s = setup();
  assert.deepEqual(await s.call({ action: 'claimFeedReminder' }), { show: true });
  assert.deepEqual(await s.call({ action: 'claimFeedReminder' }), { show: false });
  s.advance(6 * 24 * HOUR);
  assert.deepEqual(await s.call({ action: 'claimFeedReminder' }), { show: false });
  s.advance(24 * HOUR);
  assert.deepEqual(await s.call({ action: 'claimFeedReminder' }), { show: true });
});

test('onboarding, insights and unknown actions', async () => {
  const s = setup();
  assert.deepEqual(await s.call({ action: 'setOnboardingDone', value: true }), { ok: true });
  assert.equal((await s.call({ action: 'getState' })).state.onboardingDone, true);
  assert.deepEqual(await s.call({ action: 'recordInsights', counts: { 'web.youtube.shorts': 3 } }), { ok: true });
  assert.equal(s.data.slowthStore.counts, undefined);
  assert.deepEqual(await s.call({ action: 'nope' }), { ok: false, reason: 'unknown_action' });
});

test('concurrent writes are serialized', async () => {
  const s = setup();
  await Promise.all(s.ns.SITE_FEATURES.reddit.filter(f => f !== 'all').map(feature =>
    s.ns.nativeBackend.handle({ action: 'setToggle', site: 'reddit', feature, enabled: true })));
  const { state } = await s.call({ action: 'getState' });
  for (const f of ['following', 'hidePromoted', 'hideRecommendations', 'oldReddit']) assert.equal(state.toggles.reddit[f], true);
});

test('shared rules-loader works on top of the shim', async () => {
  const data = {};
  const chrome = {
    runtime: { lastError: undefined },
    storage: { local: {
      get(keys, cb) { cb(Object.fromEntries([].concat(keys).filter(k => k in data).map(k => [k, plain(data[k])]))); },
      set(items, cb) { Object.assign(data, plain(items)); cb && cb(); }
    } }
  };
  const context = vm.createContext({ URL, chrome, Date, setTimeout, clearTimeout, AbortController });
  for (const file of [path.join(WEBEXT, 'config.js'), BACKEND,
    path.join(WEBEXT, 'rules-loader.js')]) vm.runInContext(read(file), context);
  const ns = context.Unscroll;
  assert.equal(typeof chrome.runtime.sendNativeMessage, 'function');
  const r = plain(await ns.setToggle('linkedin', 'hideNews', true));
  assert.equal(r.ok, true);
  assert.equal(r.state.toggles.linkedin.hideNews, true);
  assert.equal((await ns.getStateFresh()).toggles.linkedin.hideNews, true);
  assert.equal((await ns.setStrictMode(true)).ok, true);
  assert.equal((await ns.setToggle('linkedin', 'hideNews', false)).reason, 'strict');
  assert.equal(await ns.claimFeedReminder(), true);
  assert.equal(await ns.claimFeedReminder(), false);
});

test('the shim also serves the browser namespace (Firefox) and never claims a web-app host', async () => {
  const data = {};
  const storage = { local: {
    get(keys, cb) { cb(Object.fromEntries([].concat(keys).filter(k => k in data).map(k => [k, plain(data[k])]))); },
    set(items, cb) { Object.assign(data, plain(items)); cb && cb(); }
  } };
  const chrome = { runtime: { lastError: undefined }, storage };
  const browser = { runtime: { lastError: undefined }, storage };
  const context = vm.createContext({ URL, chrome, browser, Date, setTimeout, clearTimeout, AbortController });
  for (const file of [path.join(WEBEXT, 'config.js'), BACKEND, path.join(WEBEXT, 'rules-loader.js')]) vm.runInContext(read(file), context);
  assert.equal(typeof browser.runtime.sendNativeMessage, 'function');
  assert.equal(browser.runtime.sendNativeMessage, chrome.runtime.sendNativeMessage);
  const reply = await new Promise(resolve => browser.runtime.sendNativeMessage('application.id', { action: 'getState' }, resolve));
  assert.equal(reply.ok, true);
  assert.equal('webAppHost' in reply, false);
  assert.equal((await context.Unscroll.setToggle('x', 'following', true)).ok, true);
  assert.notEqual(context.Unscroll.webAppHost, true);
});
