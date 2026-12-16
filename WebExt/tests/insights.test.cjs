const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');

function setup() {
  const sent = [];
  const timers = [];
  const api = {runtime: {
    sendNativeMessage(_, payload, cb) { sent.push(payload); cb({ok: true}); },
    onSuspend: {addListener() {}},
  }};
  const context = vm.createContext({browser: api, setTimeout: (fn) => { timers.push(fn); return timers.length; }, clearTimeout() {}});
  vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'insights.js'), 'utf8'), context);
  return {ns: context.Unscroll, sent, timers};
}

test('insights batch allow-listed counters into one native message', async () => {
  const {ns, sent, timers} = setup();
  ns.countInsight('youtube', 'shorts', 3);
  ns.countInsight('youtube', 'shorts');
  ns.countInsight('tiktok', 'blocked');
  ns.countInsight('example', 'blocked');
  ns.countInsight('youtube', 'views');
  ns.countInsight('x', 'redirect', -2);
  assert.equal(timers.length, 1);
  assert.equal(sent.length, 0);
  await ns.flushInsights();
  assert.deepEqual(JSON.parse(JSON.stringify(sent)), [{action: 'recordInsights', counts: {'web.youtube.shorts': 4, 'web.tiktok.blocked': 1}}]);
  assert.equal(await ns.flushInsights(), false);
});

test('insights cap one call and never send URLs', async () => {
  const {ns, sent} = setup();
  ns.countInsight('instagram', 'feed', 1e9);
  await ns.flushInsights();
  assert.equal(sent[0].counts['web.instagram.feed'], 1000);
  assert.ok(!JSON.stringify(sent).includes('http'));
});
