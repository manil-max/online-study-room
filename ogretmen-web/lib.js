// Odak Kampı — öğretmen izleme sayfası, saf yardımcılar (WP-958).
// DOM'a ve ağa dokunmaz; `lib.test.mjs` Node ile sınar.

export function fmtDuration(seconds) {
  const s = Math.max(0, Math.round(Number(seconds) || 0));
  if (s < 60) return s === 0 ? '—' : '<1 dk';
  const totalMin = Math.floor(s / 60);
  const h = Math.floor(totalMin / 60);
  const m = totalMin % 60;
  if (h === 0) return `${m} dk`;
  if (m === 0) return `${h} sa`;
  return `${h} sa ${m} dk`;
}

export function fmtHours(seconds) {
  const hrs = (Number(seconds) || 0) / 3600;
  return hrs.toLocaleString('tr-TR', { maximumFractionDigits: hrs < 10 ? 1 : 0 }) + ' sa';
}

// Günler 'YYYY-MM-DD'. Hafta karşılaştırması: bu haftanın bugüne kadarki
// günleri, geçen haftanın AYNI gün sayısıyla kıyaslanır (adil kıyas).
export function weekTrend(daily, weekStart, today) {
  const byDay = new Map((daily || []).map((d) => [d.day, Number(d.seconds) || 0]));
  const span = dayDiff(weekStart, today) + 1;
  let thisWeek = 0;
  let lastWeek = 0;
  for (let i = 0; i < span; i++) {
    thisWeek += byDay.get(addDays(weekStart, i)) || 0;
    lastWeek += byDay.get(addDays(weekStart, i - 7)) || 0;
  }
  const pct = lastWeek > 0 ? Math.round(((thisWeek - lastWeek) / lastWeek) * 100) : null;
  return { thisWeek, lastWeek, pct };
}

export function summarize(group, overview) {
  const members = group.members || [];
  const n = members.length;
  const sum = (k) => members.reduce((a, m) => a + (Number(m[k]) || 0), 0);
  const today = sum('today_seconds');
  const week = sum('week_seconds');
  const range = sum('range_seconds');
  return {
    memberCount: n,
    studyingNow: members.filter((m) => m.status === 'studying').length,
    onBreakNow: members.filter((m) => m.status === 'onBreak').length,
    todayTotal: today,
    todayActive: members.filter((m) => (Number(m.today_seconds) || 0) > 0).length,
    weekTotal: week,
    weekAvg: n ? week / n : 0,
    rangeTotal: range,
    rangeActive: members.filter((m) => (Number(m.range_seconds) || 0) > 0).length,
    trend: weekTrend(group.daily, overview.week_start, overview.today),
  };
}

export function sortMembers(members, key, dir) {
  const sign = dir === 'asc' ? 1 : -1;
  const statusRank = { studying: 2, onBreak: 1, offline: 0 };
  return [...(members || [])].sort((a, b) => {
    let va;
    let vb;
    if (key === 'display_name') {
      return sign * String(a.display_name).localeCompare(String(b.display_name), 'tr');
    }
    if (key === 'status') {
      va = statusRank[a.status] ?? 0;
      vb = statusRank[b.status] ?? 0;
    } else if (key === 'last_study_at') {
      va = a.last_study_at ? Date.parse(a.last_study_at) : 0;
      vb = b.last_study_at ? Date.parse(b.last_study_at) : 0;
    } else {
      va = Number(a[key]) || 0;
      vb = Number(b[key]) || 0;
    }
    if (va !== vb) return sign * (va - vb);
    return String(a.display_name).localeCompare(String(b.display_name), 'tr');
  });
}

export function fmtAgo(iso, now = Date.now()) {
  if (!iso) return '—';
  const diffMin = Math.floor((now - Date.parse(iso)) / 60000);
  if (diffMin < 1) return 'az önce';
  if (diffMin < 60) return `${diffMin} dk önce`;
  const h = Math.floor(diffMin / 60);
  if (h < 24) return `${h} sa önce`;
  const d = Math.floor(h / 24);
  return d === 1 ? 'dün' : `${d} gün önce`;
}

export function addDays(day, n) {
  const d = new Date(day + 'T00:00:00Z');
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

export function dayDiff(a, b) {
  return Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 86400000);
}

export function isWeekend(day) {
  const w = new Date(day + 'T00:00:00Z').getUTCDay();
  return w === 0 || w === 6;
}
