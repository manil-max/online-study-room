// Odak Kampı — öğretmen izleme sayfası (WP-958).
//
// SALT OKUNUR. Öğretmen kendi Odak Kampı hesabıyla girer; sayfa yalnız onun
// kurucusu/yöneticisi olduğu grupların üyelerini gösterir. Yetki SUNUCUDA,
// `teacher_group_overview()` RPC'sinin içinde denetlenir (0151). Bu sayfa
// hiçbir şey yazmaz, üye çıkarmaz, ayar değiştirmez.
//
// Öğrenci verisi (ad) DOM'a YALNIZ textContent ile yazılır; innerHTML yok.

import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/+esm';
import {
  fmtDuration, fmtHours, fmtAgo, summarize, sortMembers, isWeekend,
} from './lib.js';

const cfg = window.OGRETMEN_CONFIG || {};
const root = document.getElementById('root');
const DAYS = 30;
const REFRESH_MS = 60_000;

if (!cfg.url || !cfg.anonKey) {
  root.replaceChildren(h('p', { class: 'boot' }, 'Yapılandırma eksik (config.js).'));
  throw new Error('OGRETMEN_CONFIG missing');
}

const sb = createClient(cfg.url, cfg.anonKey, {
  auth: { persistSession: true, storageKey: 'focuscamp-ogretmen-auth' },
});

const state = {
  overview: null,
  groupId: localStorage.getItem('ogretmen-group') || null,
  sortKey: 'week_seconds',
  sortDir: 'desc',
  loadedAt: null,
  timer: null,
};

// ---------------------------------------------------------------- yardımcılar

function h(tag, attrs, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'class') el.className = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const c of children.flat()) {
    if (c == null || c === false) continue;
    el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return el;
}

const SVG = 'http://www.w3.org/2000/svg';
function s(tag, attrs, text) {
  const el = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs || {})) el.setAttribute(k, v);
  if (text != null) el.textContent = text;
  return el;
}

function errText(e) {
  const msg = (e && (e.message || e.error)) || String(e || '');
  if (/invalid login credentials/i.test(msg)) return 'E-posta ya da şifre yanlış.';
  if (/email not confirmed/i.test(msg)) return 'E-posta adresi henüz doğrulanmamış.';
  if (/rate limit|too many/i.test(msg)) return 'Çok fazla deneme. Birkaç dakika sonra tekrar deneyin.';
  if (/failed to fetch|network/i.test(msg)) return 'Bağlantı kurulamadı. İnterneti kontrol edin.';
  return msg || 'Bilinmeyen hata';
}

const fmtTime = (d) => new Date(d).toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' });
const fmtShortDay = (day) => new Date(day + 'T12:00:00').toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' });

// ---------------------------------------------------------------- giriş

async function boot() {
  const { data: { session } } = await sb.auth.getSession();
  if (session) await showDashboard(session);
  else showLogin();
}

function showLogin(message) {
  stopTimer();
  const email = h('input', { type: 'email', autocomplete: 'username', required: true });
  const pass = h('input', { type: 'password', autocomplete: 'current-password', required: true });
  const err = h('div', { class: 'err' }, message || '');
  const btn = h('button', { class: 'btn primary block', type: 'submit' }, 'Giriş yap');
  const form = h('form', { class: 'login', onsubmit: async (e) => {
    e.preventDefault();
    btn.disabled = true;
    err.textContent = '';
    const { data, error } = await sb.auth.signInWithPassword({ email: email.value.trim(), password: pass.value });
    btn.disabled = false;
    if (error) { err.textContent = errText(error); return; }
    await showDashboard(data.session);
  } },
  h('h1', {}, 'Odak Kampı · Öğretmen'),
  h('p', {}, 'Odak Kampı uygulamasında kullandığınız e-posta ve şifreyle girin. Yalnız kurduğunuz grupların öğrencileri görünür.'),
  h('label', {}, 'E-posta'), email,
  h('label', {}, 'Şifre'), pass,
  btn, err);
  root.replaceChildren(form);
  email.focus();
}

async function signOut() {
  stopTimer();
  await sb.auth.signOut();
  state.overview = null;
  showLogin();
}

// ---------------------------------------------------------------- pano

async function showDashboard(session) {
  root.replaceChildren(h('p', { class: 'boot' }, 'Veriler yükleniyor…'));
  try {
    await load();
  } catch (e) {
    if (/auth|jwt|42501/i.test(errText(e) + (e?.code || ''))) {
      await sb.auth.signOut();
      showLogin('Oturum süresi doldu, tekrar giriş yapın.');
      return;
    }
    root.replaceChildren(h('div', { class: 'login' },
      h('h1', {}, 'Veriler alınamadı'), h('p', {}, errText(e)),
      h('button', { class: 'btn primary block', onclick: () => showDashboard(session) }, 'Tekrar dene'),
      h('button', { class: 'btn block', onclick: signOut }, 'Çıkış yap')));
    return;
  }
  state.email = session?.user?.email || '';
  render();
  startTimer();
}

async function load() {
  const { data, error } = await sb.rpc('teacher_group_overview', { p_days: DAYS });
  if (error) throw error;
  state.overview = data;
  state.loadedAt = new Date();
  const groups = data?.groups || [];
  if (!groups.some((g) => g.id === state.groupId)) state.groupId = groups[0]?.id || null;
}

function startTimer() {
  stopTimer();
  state.timer = setInterval(async () => {
    if (document.hidden) return;
    try { await load(); render(); } catch (_) { /* bir sonraki turda yeniden denenir */ }
  }, REFRESH_MS);
}
function stopTimer() { if (state.timer) clearInterval(state.timer); state.timer = null; }

document.addEventListener('visibilitychange', async () => {
  if (!document.hidden && state.overview && state.loadedAt && Date.now() - state.loadedAt > REFRESH_MS) {
    try { await load(); render(); } catch (_) { /* sessiz */ }
  }
});

function render() {
  const ov = state.overview;
  const groups = ov?.groups || [];
  const refresh = h('button', { class: 'btn', onclick: async (e) => {
    e.target.disabled = true;
    try { await load(); render(); } catch (err) { alert(errText(err)); e.target.disabled = false; }
  } }, 'Yenile');
  const top = h('header', { class: 'top' },
    h('h1', {}, 'Odak Kampı · Öğretmen'),
    h('span', { class: 'who' }, state.email || ''),
    h('span', { class: 'spacer' }),
    refresh,
    h('button', { class: 'btn', onclick: signOut }, 'Çıkış'));

  const main = h('main', {});
  if (!groups.length) {
    main.append(h('div', { class: 'card empty' },
      h('p', {}, 'Bu hesapla kurulmuş bir grup yok.'),
      h('p', {}, 'Uygulamada Gruplar → Grup oluştur ile sınıf grubunu açın, öğrenciler davet koduyla katılınca burada görünürler. Sayfayı kuran hesapla girdiğinizden emin olun.')));
    root.replaceChildren(top, main);
    return;
  }

  const group = groups.find((g) => g.id === state.groupId) || groups[0];
  const picker = h('div', { class: 'picker' });
  if (groups.length > 1) {
    const sel = h('select', { 'aria-label': 'Grup', onchange: (e) => {
      state.groupId = e.target.value;
      localStorage.setItem('ogretmen-group', state.groupId);
      render();
    } }, groups.map((g) => {
      const o = h('option', { value: g.id }, `${g.name} (${g.member_count})`);
      if (g.id === group.id) o.selected = true;
      return o;
    }));
    picker.append(sel);
  } else {
    picker.append(h('strong', {}, `${group.name}`));
  }
  picker.append(h('span', { class: 'updated' }, `· ${group.member_count} öğrenci · son güncelleme ${fmtTime(state.loadedAt)} (her dakika yenilenir)`));
  main.append(picker);

  if (!group.member_count) {
    main.append(h('div', { class: 'card empty' }, 'Bu grupta henüz öğrenci yok. Öğrenciler davet koduyla katılınca burada görünür.'));
    root.replaceChildren(top, main);
    return;
  }

  main.append(tiles(group, ov), chart(group, ov), table(group, ov),
    h('p', { class: 'note' },
      'Süreler tamamlanan çalışma oturumlarından hesaplanır; süren oturum bitince eklenir. ',
      '"Bu hafta" Pazartesi başlar. Gruptan ayrılan öğrenci listeden çıkar. Bu sayfa salt okunurdur.'));
  root.replaceChildren(top, main);
}

function tile(k, v, sub, subClass) {
  return h('div', { class: 'tile' }, h('div', { class: 'k' }, k), h('div', { class: 'v' }, v),
    sub ? h('div', { class: 's' + (subClass ? ' ' + subClass : '') }, sub) : null);
}

function tiles(group, ov) {
  const sm = summarize(group, ov);
  const t = sm.trend;
  let trendText = 'geçen hafta veri yok';
  let trendClass = '';
  if (t.pct != null) {
    trendText = `geçen haftaya göre ${t.pct >= 0 ? '+' : '−'}%${Math.abs(t.pct)}`;
    trendClass = t.pct >= 0 ? 'up' : 'down';
  }
  return h('section', { class: 'tiles' },
    tile('Şu an çalışan', `${sm.studyingNow} / ${sm.memberCount}`, sm.onBreakNow ? `${sm.onBreakNow} kişi molada` : 'canlı durum'),
    tile('Bugün sınıf toplamı', fmtDuration(sm.todayTotal), `${sm.todayActive} öğrenci çalıştı`),
    tile('Bu hafta toplam', fmtHours(sm.weekTotal), trendText, trendClass),
    tile('Haftalık ortalama', fmtDuration(sm.weekAvg), 'öğrenci başına'),
    tile(`Son ${ov.days} gün`, fmtHours(sm.rangeTotal), `${sm.rangeActive} / ${sm.memberCount} öğrenci en az bir gün çalıştı`));
}

function chart(group, ov) {
  const daily = group.daily || [];
  const W = 720;
  const H = 180;
  const padL = 34;
  const padB = 22;
  const padT = 8;
  const max = Math.max(3600, ...daily.map((d) => Number(d.seconds) || 0));
  const maxH = Math.ceil(max / 3600);
  const step = maxH <= 4 ? 1 : maxH <= 10 ? 2 : maxH <= 25 ? 5 : 10;
  const top = Math.ceil(maxH / step) * step * 3600;
  const plotW = W - padL - 4;
  const plotH = H - padB - padT;
  const bw = plotW / Math.max(daily.length, 1);
  const svg = s('svg', { viewBox: `0 0 ${W} ${H}`, preserveAspectRatio: 'none', role: 'img',
    'aria-label': `Son ${daily.length} günün günlük sınıf toplamı` });
  for (let v = 0; v <= top; v += step * 3600) {
    const y = padT + plotH - (v / top) * plotH;
    svg.append(s('line', { class: 'grid', x1: padL, x2: W - 4, y1: y, y2: y }));
    svg.append(s('text', { x: padL - 6, y: y + 3, 'text-anchor': 'end' }, `${v / 3600} sa`));
  }
  daily.forEach((d, i) => {
    const sec = Number(d.seconds) || 0;
    const bh = (sec / top) * plotH;
    const x = padL + i * bw + bw * 0.15;
    const cls = 'bar' + (d.day === ov.today ? ' today' : isWeekend(d.day) ? ' weekend' : '');
    const rect = s('rect', { class: cls, x, y: padT + plotH - bh, width: Math.max(bw * 0.7, 1), height: Math.max(bh, sec ? 1 : 0), rx: 2 });
    rect.append(s('title', {}, `${fmtShortDay(d.day)}: ${fmtDuration(sec)} · ${d.active_members} öğrenci`));
    svg.append(rect);
    const every = daily.length > 14 ? 7 : 2;
    if ((daily.length - 1 - i) % every === 0) {
      svg.append(s('text', { x: x + bw * 0.35, y: H - 6, 'text-anchor': 'middle' }, fmtShortDay(d.day)));
    }
  });
  return h('section', { class: 'card chart' },
    h('h2', {}, `Günlük sınıf toplamı (son ${daily.length} gün)`), svg,
    h('div', { class: 'muted', style: 'font-size:12.5px;margin-top:4px' }, 'Yeşil: bugün · açık renk: hafta sonu. Çubuğun üstüne gelince ayrıntı görünür.'));
}

const COLS = [
  { key: 'rank', label: '#', sortable: false },
  { key: 'display_name', label: 'Öğrenci' },
  { key: 'status', label: 'Şu an' },
  { key: 'today_seconds', label: 'Bugün', num: true },
  { key: 'week_seconds', label: 'Bu hafta', num: true },
  { key: 'range_seconds', label: '30 gün', num: true },
  { key: 'active_days', label: 'Aktif gün', num: true, cls: 'hide-sm' },
  { key: 'last_study_at', label: 'Son çalışma', cls: 'hide-sm' },
];

function table(group, ov) {
  const members = sortMembers(group.members, state.sortKey, state.sortDir);
  const maxWeek = Math.max(1, ...members.map((m) => Number(m.week_seconds) || 0));
  const thead = h('tr', {}, COLS.map((c) => {
    const sorted = state.sortKey === c.key;
    return h('th', {
      class: [c.num ? 'num' : '', sorted ? 'sorted' : '', c.cls || ''].join(' ').trim() || null,
      onclick: c.sortable === false ? null : () => {
        if (state.sortKey === c.key) state.sortDir = state.sortDir === 'desc' ? 'asc' : 'desc';
        else { state.sortKey = c.key; state.sortDir = c.key === 'display_name' ? 'asc' : 'desc'; }
        render();
      },
    }, c.label + (sorted ? (state.sortDir === 'desc' ? ' ▾' : ' ▴') : ''));
  }));
  const now = Date.now();
  const rows = members.map((m, i) => {
    let statusText = '—';
    if (m.status === 'studying') {
      statusText = m.live_started_at ? `Çalışıyor · ${fmtDuration((now - Date.parse(m.live_started_at)) / 1000)}` : 'Çalışıyor';
    } else if (m.status === 'onBreak') statusText = 'Molada';
    return h('tr', {},
      h('td', { class: 'rank' }, String(i + 1)),
      h('td', { class: 'name' }, m.display_name),
      h('td', {}, h('span', { class: 'dot ' + (m.status || 'offline') }), statusText),
      h('td', { class: 'num' }, fmtDuration(m.today_seconds)),
      h('td', { class: 'num' }, fmtDuration(m.week_seconds),
        h('span', { class: 'mini', style: `width:${Math.round((Number(m.week_seconds) || 0) / maxWeek * 40)}px` })),
      h('td', { class: 'num' }, fmtDuration(m.range_seconds)),
      h('td', { class: 'num hide-sm' }, `${m.active_days} / ${ov.days}`),
      h('td', { class: 'hide-sm' }, fmtAgo(m.last_study_at, now)));
  });
  return h('section', { class: 'card' },
    h('h2', {}, 'Öğrenciler'),
    h('div', { class: 'tablewrap' }, h('table', {}, h('thead', {}, thead), h('tbody', {}, rows))));
}

sb.auth.onAuthStateChange((event) => {
  if (event === 'SIGNED_OUT' && state.overview) { state.overview = null; showLogin(); }
});

boot();
