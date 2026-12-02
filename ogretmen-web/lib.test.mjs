// node --test ogretmen-web/lib.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  fmtDuration, weekTrend, summarize, sortMembers, addDays, dayDiff, fmtAgo,
} from './lib.js';

test('fmtDuration', () => {
  assert.equal(fmtDuration(0), '—');
  assert.equal(fmtDuration(30), '<1 dk');
  assert.equal(fmtDuration(45 * 60), '45 dk');
  assert.equal(fmtDuration(3600), '1 sa');
  assert.equal(fmtDuration(2 * 3600 + 15 * 60), '2 sa 15 dk');
});

test('date helpers', () => {
  assert.equal(addDays('2026-12-01', -7), '2026-11-24');
  assert.equal(addDays('2026-12-31', 1), '2027-01-01');
  assert.equal(dayDiff('2026-11-30', '2026-12-02'), 2);
});

test('weekTrend compares same number of days', () => {
  // Pazartesi 2026-11-30, bugün Çarşamba 2026-12-02.
  const daily = [
    { day: '2026-11-23', seconds: 100 }, { day: '2026-11-24', seconds: 100 },
    { day: '2026-11-25', seconds: 100 }, { day: '2026-11-26', seconds: 999 },
    { day: '2026-11-30', seconds: 150 }, { day: '2026-12-01', seconds: 150 }, { day: '2026-12-02', seconds: 150 },
  ];
  const t = weekTrend(daily, '2026-11-30', '2026-12-02');
  assert.equal(t.thisWeek, 450);
  assert.equal(t.lastWeek, 300);
  assert.equal(t.pct, 50);
  assert.equal(weekTrend([], '2026-11-30', '2026-12-02').pct, null);
});

test('summarize', () => {
  const g = {
    members: [
      { status: 'studying', today_seconds: 3600, week_seconds: 7200, range_seconds: 9000 },
      { status: 'onBreak', today_seconds: 0, week_seconds: 0, range_seconds: 600 },
      { status: 'offline', today_seconds: 0, week_seconds: 0, range_seconds: 0 },
    ],
    daily: [],
  };
  const sm = summarize(g, { week_start: '2026-11-30', today: '2026-12-02' });
  assert.equal(sm.memberCount, 3);
  assert.equal(sm.studyingNow, 1);
  assert.equal(sm.onBreakNow, 1);
  assert.equal(sm.todayActive, 1);
  assert.equal(sm.weekAvg, 2400);
  assert.equal(sm.rangeActive, 2);
});

test('sortMembers', () => {
  const ms = [
    { display_name: 'Şule', week_seconds: 10, status: 'offline' },
    { display_name: 'Ali', week_seconds: 30, status: 'studying' },
    { display_name: 'Can', week_seconds: 10, status: 'onBreak' },
  ];
  assert.deepEqual(sortMembers(ms, 'week_seconds', 'desc').map((m) => m.display_name), ['Ali', 'Can', 'Şule']);
  assert.deepEqual(sortMembers(ms, 'display_name', 'asc').map((m) => m.display_name), ['Ali', 'Can', 'Şule']);
  assert.deepEqual(sortMembers(ms, 'status', 'desc').map((m) => m.display_name), ['Ali', 'Can', 'Şule']);
});

test('fmtAgo', () => {
  const now = Date.parse('2026-12-02T12:00:00Z');
  assert.equal(fmtAgo(null, now), '—');
  assert.equal(fmtAgo('2026-12-02T11:30:00Z', now), '30 dk önce');
  assert.equal(fmtAgo('2026-12-01T10:00:00Z', now), 'dün');
});
