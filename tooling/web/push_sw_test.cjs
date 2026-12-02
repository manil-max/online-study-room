// WP-949: app/web/push/sw.js davranis testi (Node, bagimlilik yok).
// Calistir: node tooling/web/push_sw_test.cjs
'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const vm = require('node:vm');
const fs = require('node:fs');

function load(language) {
  const listeners = {};
  const sandbox = {
    module: { exports: {} },
    URL,
    self: {
      location: { href: 'https://example.test/online-study-room/app/push/sw.js' },
      navigator: { language },
      addEventListener: (name, fn) => { listeners[name] = fn; },
      registration: { showNotification: (...args) => { sandbox.shown.push(args); return Promise.resolve(); } },
      clients: {},
    },
    shown: [],
  };
  const file = path.join(__dirname, '..', '..', 'app', 'web', 'push', 'sw.js');
  vm.runInNewContext(fs.readFileSync(file, 'utf8'), sandbox);
  return { api: sandbox.module.exports, listeners, sandbox };
}

const cases = [];
function test(name, fn) { cases.push([name, fn]); }

test('dispatcher data-only mesaji gosterilir', () => {
  const { api } = load('tr-TR');
  const n = api.notificationFor({ data: { notification_type: 'nudge', title: 'Ali seni dürttü 👋', body: 'Hadi', outbox_id: 'o1' } });
  assert.equal(n.title, 'Ali seni dürttü 👋');
  assert.equal(n.options.body, 'Hadi');
  assert.equal(n.options.tag, 'o1');
  assert.equal(n.options.data.url, 'https://example.test/online-study-room/app/');
  assert.equal(n.options.icon, 'https://example.test/online-study-room/app/icons/Icon-192.png');
});

test('timer_sync sessizdir', () => {
  const { api } = load('tr');
  assert.equal(api.notificationFor({ data: { notification_type: 'timer_sync' } }), null);
});

test('update web metniyle yazilir (indir demez)', () => {
  const { api } = load('tr');
  const n = api.notificationFor({ data: { notification_type: 'update', title: 'Odak Kampı güncellendi', body: '1.0.89 sürümü indirilmeye hazır.' } });
  assert.equal(n.title, 'Odak Kampı güncellendi');
  assert.ok(!n.options.body.includes('indir'));
});

test('bos yukte de bildirim gosterilir (iOS sessiz push kabul etmez)', () => {
  const { api } = load('en-US');
  const n = api.notificationFor({});
  assert.equal(n.title, 'Focus Camp');
  assert.ok(n.options.body.length > 0);
});

test('notification blogu data metnine ustundur', () => {
  const { api } = load('tr');
  const n = api.notificationFor({ notification: { title: 'A', body: 'B' }, data: { title: 'X', body: 'Y' } });
  assert.equal(n.title, 'A');
  assert.equal(n.options.body, 'B');
});

test('push olayi showNotification cagirir; bozuk yukte de', async () => {
  const { listeners, sandbox } = load('tr');
  const waits = [];
  listeners.push({ data: { json: () => { throw new Error('bad'); } }, waitUntil: (p) => waits.push(p) });
  await Promise.all(waits);
  assert.equal(sandbox.shown.length, 1);
  assert.equal(sandbox.shown[0][0], 'Odak Kampı');
});

(async () => {
  let failed = 0;
  for (const [name, fn] of cases) {
    try { await fn(); console.log(`ok   ${name}`); } catch (e) { failed++; console.log(`FAIL ${name}\n${e.stack}`); }
  }
  console.log(`${cases.length - failed}/${cases.length} gecti`);
  process.exit(failed ? 1 : 0);
})();
