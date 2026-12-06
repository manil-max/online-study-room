// Odak Kampı — yönetim paneli (WP-950).
//
// Uygulamadaki admin ekranlarının bilgisayar tarayıcısı için ayrı, sade
// sürümü. Flutter'a bağlı değildir; doğrudan aynı Supabase sunucusuyla
// konuşur. Yetki SUNUCUDA denetlenir: RPC'ler ve Edge Function'lar
// `is_super_admin()` kapısının arkasındadır. Buradaki admin kontrolü
// yalnız arayüzü gizlemek içindir.
//
// Kullanıcı verisi (ad, e-posta, mesaj) DOM'a YALNIZ textContent ile yazılır;
// innerHTML kullanılmaz.

import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.120.0/+esm';

const cfg = window.ADMIN_CONFIG || {};
const root = document.getElementById('root');

if (!cfg.url || !cfg.anonKey) {
  root.replaceChildren(h('p', { class: 'boot' }, 'Yapılandırma eksik (config.js).'));
  throw new Error('ADMIN_CONFIG missing');
}

const sb = createClient(cfg.url, cfg.anonKey, {
  auth: { persistSession: true, storageKey: 'focuscamp-admin-auth' },
});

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

const fmt = (d) => d ? new Date(d).toLocaleString('tr-TR', { dateStyle: 'short', timeStyle: 'short' }) : '—';
const fmtDay = (d) => d ? new Date(d).toLocaleDateString('tr-TR') : '—';
const ROLE_LABELS = { admin: 'Yönetici', member: 'Üye' };

// Mobilde kart görünümüne dönen tablo: her hücre başlığını `data-label`
// olarak taşır (style.css `.stack`).
function stackTable(headers, rows) {
  return h('div', { class: 'table-wrap' }, h('table', { class: 'stack' },
    h('thead', {}, h('tr', {}, headers.map((t) => h('th', {}, t)))),
    h('tbody', {}, rows.map((cells) => h('tr', {},
      cells.map((c, i) => h('td', { 'data-label': headers[i] || null }, c)))))));
}

let toastTimer;
function toast(text, bad = false) {
  const t = document.getElementById('toast');
  t.textContent = text;
  t.className = 'show' + (bad ? ' bad' : '');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.className = ''; }, bad ? 6000 : 3000);
}

function errText(e) {
  if (!e) return 'Bilinmeyen hata';
  if (typeof e === 'string') return e;
  return e.message || e.error || JSON.stringify(e);
}

async function rpc(name, params) {
  const { data, error } = await sb.rpc(name, params);
  if (error) throw error;
  return data;
}

// Edge Function hatası gövdede `{error}` olarak döner; supabase-js bunu
// FunctionsHttpError içinde saklar. Admin'e sunucunun cümlesini gösteririz.
async function fn(name, body) {
  const { data, error } = await sb.functions.invoke(name, { body });
  if (error) {
    let msg = error.message;
    try {
      const j = await error.context?.json?.();
      if (j?.error) msg = j.error;
    } catch (_) { /* gövde okunamadı */ }
    throw new Error(msg);
  }
  return data?.data;
}

function modal(build) {
  return new Promise((resolve) => {
    const close = (v) => { bg.remove(); resolve(v); };
    const box = h('div', { class: 'modal', role: 'dialog' });
    const bg = h('div', { class: 'modal-bg', onclick: (e) => { if (e.target === bg) close(null); } }, box);
    build(box, close);
    document.body.append(bg);
    box.querySelector('input,textarea,select,button.primary')?.focus();
  });
}

// Gerekçe ister; boş bırakılırsa işlem yapılmaz.
function askReason(title, detail, { danger = false, okLabel = 'Uygula' } = {}) {
  return modal((box, close) => {
    const input = h('textarea', { placeholder: 'Gerekçe (denetim kaydına yazılır)' });
    const err = h('div', { class: 'err' });
    const ok = h('button', { class: 'btn ' + (danger ? 'danger' : 'primary'), onclick: () => {
      const v = input.value.trim();
      if (!v) { err.textContent = 'Gerekçe yaz.'; return; }
      close(v);
    } }, okLabel);
    box.append(h('h3', {}, title), detail ? h('p', { class: 'muted' }, detail) : null, input, err,
      h('div', { class: 'row' }, h('button', { class: 'btn', onclick: () => close(null) }, 'Vazgeç'), ok));
  });
}

function showSecret(title, secret, note) {
  return modal((box, close) => {
    const copy = h('button', { class: 'btn', onclick: async () => {
      try { await navigator.clipboard.writeText(secret); toast('Kopyalandı'); } catch (_) { toast('Kopyalanamadı, elle seç', true); }
    } }, 'Kopyala');
    box.append(h('h3', {}, title), h('div', { class: 'secret' }, secret), h('p', { class: 'muted' }, note),
      h('div', { class: 'row' }, copy, h('button', { class: 'btn primary', onclick: () => close(true) }, 'Tamam')));
  });
}

function drawer(build) {
  document.querySelector('.drawer-bg')?.remove();
  const box = h('aside', { class: 'drawer' });
  const bg = h('div', { class: 'drawer-bg', onclick: (e) => { if (e.target === bg) bg.remove(); } }, box);
  const closeBtn = h('button', { class: 'btn close', onclick: () => bg.remove() }, 'Kapat');
  box.append(closeBtn);
  document.body.append(bg);
  build(box, () => bg.remove());
}

async function run(button, work) {
  if (button) button.disabled = true;
  try { return await work(); }
  catch (e) { toast(errText(e), true); }
  finally { if (button) button.disabled = false; }
}

// ---------------------------------------------------------------- giriş

let me = null;

async function start() {
  const { data: { session } } = await sb.auth.getSession();
  if (!session) return renderLogin();
  me = session.user;
  let admin = false;
  try { admin = await rpc('is_super_admin'); } catch (_) { admin = false; }
  if (!admin) {
    await sb.auth.signOut();
    return renderLogin('Bu hesabın yönetim yetkisi yok.');
  }
  renderShell();
}

// Giriş hatalarını Türkçeye çevirir (öğretmen paneliyle aynı eşleme);
// tanınmayan mesaj olduğu gibi gösterilir.
function loginErrText(e) {
  const msg = (e && (e.message || e.error)) || String(e || '');
  if (/invalid login credentials|invalid/i.test(msg)) return 'E-posta veya şifre hatalı.';
  if (/email not confirmed/i.test(msg)) return 'E-posta adresi henüz doğrulanmamış.';
  if (/rate limit|too many/i.test(msg)) return 'Çok fazla deneme. Birkaç dakika sonra tekrar dene.';
  if (/failed to fetch|network/i.test(msg)) return 'Bağlantı kurulamadı. İnterneti kontrol et.';
  return msg || 'Bilinmeyen hata';
}

function renderLogin(message) {
  const email = h('input', { type: 'email', autocomplete: 'username', required: true });
  const pass = h('input', { type: 'password', autocomplete: 'current-password', required: true });
  const err = h('div', { class: 'err' }, message || '');
  const btn = h('button', { class: 'btn primary block', type: 'submit' }, 'Giriş yap');
  const form = h('form', { class: 'login', onsubmit: async (e) => {
    e.preventDefault();
    err.textContent = '';
    btn.disabled = true;
    const { error } = await sb.auth.signInWithPassword({ email: email.value.trim(), password: pass.value });
    btn.disabled = false;
    if (error) { err.textContent = loginErrText(error); return; }
    start();
  } },
  h('h1', {}, 'Odak Kampı · Yönetim'),
  h('p', {}, 'Uygulamadaki admin hesabınla giriş yap.'),
  h('label', {}, 'E-posta'), email,
  h('label', {}, 'Şifre'), pass,
  btn, err);
  root.replaceChildren(form);
  email.focus();
}

// ---------------------------------------------------------------- kabuk

const PAGES = [
  ['ozet', 'Özet', renderSummary],
  ['kullanicilar', 'Kullanıcılar', renderUsers],
  ['gruplar', 'Gruplar', renderGroups],
  ['destek', 'Destek talepleri', renderTickets],
  ['sikayetler', 'Şikâyetler', renderReports],
  ['duyurular', 'Duyurular', renderAnnouncements],
  ['denetim', 'Denetim kaydı', renderAudit],
];

function currentPage() {
  const key = location.hash.replace('#', '');
  return PAGES.find((p) => p[0] === key) || PAGES[0];
}

function renderShell() {
  const nav = h('nav', {},
    h('div', { class: 'brand' }, 'Odak Kampı', h('small', {}, 'Yönetim paneli')),
    PAGES.map(([key, label]) => h('a', { href: '#' + key, 'data-key': key }, label)),
    h('div', { class: 'spacer' }),
    h('div', { class: 'me' }, me.email),
    h('a', { href: '#', onclick: async (e) => { e.preventDefault(); await sb.auth.signOut(); location.hash = ''; renderLogin(); } }, 'Çıkış yap'));
  const main = h('main', {});
  root.replaceChildren(h('div', { class: 'shell' }, nav, main));
  const show = () => {
    const [key, label, render] = currentPage();
    nav.querySelectorAll('a[data-key]').forEach((a) => a.classList.toggle('active', a.dataset.key === key));
    document.querySelector('.drawer-bg')?.remove();
    main.replaceChildren(h('h2', {}, label), h('p', { class: 'muted' }, 'Yükleniyor…'));
    render(main).catch((e) => {
      main.replaceChildren(h('h2', {}, label), h('p', { class: 'err' }, 'Yüklenemedi: ' + errText(e)));
    });
  };
  window.onhashchange = show;
  show();
}

function page(main, title, ...content) {
  main.replaceChildren(h('h2', {}, title), ...content);
}

// ---------------------------------------------------------------- özet

async function renderSummary(main) {
  const s = await rpc('admin_dashboard_summary');
  const card = (n, l) => h('div', { class: 'card' }, h('div', { class: 'num' }, n ?? '—'), h('div', { class: 'lbl' }, l));
  page(main, 'Özet',
    h('div', { class: 'cards' },
      card(s.user_count, 'Kullanıcı'),
      card(s.group_count, 'Grup'),
      card(s.session_count, 'Çalışma oturumu'),
      card(s.open_ticket_count, 'Açık destek talebi')));
}

// ---------------------------------------------------------------- kullanıcılar

let usersCache = null;

function userState(u) {
  if (u.deleted) return h('span', { class: 'tag bad' }, 'Silinmiş');
  if (u.bannedUntil && new Date(u.bannedUntil) > new Date()) return h('span', { class: 'tag warn' }, 'Askıda');
  return h('span', { class: 'tag ok' }, 'Aktif');
}

async function renderUsers(main, { refresh = false } = {}) {
  if (!usersCache || refresh) usersCache = await fn('admin-user-actions', { action: 'list_users' });
  const users = [...usersCache].sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt));
  const search = h('input', { type: 'search', placeholder: 'Ad veya e-posta ara' });
  const count = h('span', { class: 'muted' });
  const tbody = h('tbody');
  const draw = () => {
    const q = search.value.trim().toLocaleLowerCase('tr');
    const list = q ? users.filter((u) => (u.email || '').toLowerCase().includes(q)
      || (u.displayName || '').toLocaleLowerCase('tr').includes(q)) : users;
    count.textContent = `${list.length} / ${users.length} hesap`;
    tbody.replaceChildren(...list.map((u) => h('tr', { class: 'click', onclick: () => openUser(u, main) },
      h('td', {}, u.displayName || h('span', { class: 'muted' }, '(adsız)')),
      h('td', {}, u.email || '—'),
      h('td', {}, fmtDay(u.createdAt)),
      h('td', {}, fmt(u.lastSignInAt)),
      h('td', {}, userState(u)))));
  };
  search.addEventListener('input', draw);
  const reload = h('button', { class: 'btn', onclick: (e) => run(e.target, () => renderUsers(main, { refresh: true })) }, 'Yenile');
  page(main, 'Kullanıcılar',
    h('div', { class: 'toolbar' }, search, reload, count),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Ad', 'E-posta', 'Kayıt', 'Son giriş', 'Durum'].map((t) => h('th', {}, t)))),
      tbody)));
  draw();
  search.focus();
}

const SANCTION_LABELS = {
  warn: 'Uyarı', name_reset: 'Ad sıfırlama', mute_24h: '24 saat susturma', suspend_24h: '24 saat askı',
  suspend_7d: '7 gün askı', suspend_14d: '14 gün askı', suspend_30d: '30 gün askı', ban_permanent: 'Kalıcı engel',
  no_action: 'İşlem yok',
};

// Üye detay sayfası. `u` Kullanıcılar listesinden (tam) ya da grup üyeleri
// tablosundan ({ id, displayName, email }) gelebilir; eksikler `user_detail`
// yanıtından (WP-974) doldurulur.
function openUser(u, main) {
  drawer(async (box, close) => {
    const refreshList = () => (location.hash === '#kullanicilar' ? renderUsers(main, { refresh: true }) : null);
    const userAction = async (btn, action, title, detail, opts) => {
      const reason = await askReason(title, detail, opts);
      if (!reason) return null;
      return run(btn, async () => {
        const r = await fn('admin-user-actions', { action, targetUserId: u.id, reason });
        return r ?? { success: true };
      });
    };

    const tempBtn = h('button', { class: 'btn primary', onclick: async (e) => {
      const r = await userAction(e.target, 'set_temp_password', 'Geçici şifre ver',
        'Hesabın şifresi rastgele yeni bir şifreyle değiştirilir. Yeni şifreyi kullanıcıya sen iletirsin.');
      if (r?.tempPassword) {
        await showSecret('Geçici şifre', r.tempPassword,
          `${u.email} bu şifreyle giriş yapabilir. Girişten sonra Hesabım > Şifre değiştir'den kendi şifresini koymasını söyle. Bu şifre bir daha gösterilmez.`);
      }
    } }, 'Geçici şifre ver');

    const mailBtn = h('button', { class: 'btn', onclick: async (e) => {
      const r = await userAction(e.target, 'send_password_reset', 'Şifre sıfırlama postası gönder', u.email);
      if (r) toast('Sıfırlama postası gönderildi.');
    } }, 'Sıfırlama postası gönder');

    const nameBtn = h('button', { class: 'btn', onclick: async (e) => {
      const r = await userAction(e.target, 'reset_user_name', 'Adı sıfırla', 'Görünen ad nötr bir adla değiştirilir.');
      if (r) { toast('Ad sıfırlandı.'); close(); refreshList(); }
    } }, 'Adı sıfırla');

    const suspendSel = h('select', {},
      ['warn', 'mute_24h', 'suspend_24h', 'suspend_7d', 'suspend_30d', 'ban_permanent'].map((a) => h('option', { value: a }, SANCTION_LABELS[a])));
    const suspendBtn = h('button', { class: 'btn danger', onclick: async (e) => {
      const action = suspendSel.value;
      const effect = action === 'warn' ? 'Kullanıcıya uyarı bildirimi gider.'
        : action === 'mute_24h' ? 'Kullanıcı 24 saat mesaj yazamaz.'
        : `${u.email || 'Kullanıcı'} giriş yapamaz.`;
      const reason = await askReason(SANCTION_LABELS[action], effect, { danger: true });
      if (!reason) return;
      const ok = await run(e.target, () => fn('admin-user-actions', {
        action: 'moderation_sanction', targetUserId: u.id, sanctionAction: action, reason,
        idempotencyKey: crypto.randomUUID(),
      }).then(() => true));
      if (ok) { toast('Uygulandı.'); close(); refreshList(); }
    } }, 'Uygula');

    const deleteBtn = h('button', { class: 'btn danger', onclick: async (e) => {
      const r = await userAction(e.target, 'soft_delete_user', 'Hesabı sil',
        'Hesap kalıcı olarak kapatılır ve adı "Silinmiş Kullanıcı" olur. Geri alınamaz.', { danger: true, okLabel: 'Sil' });
      if (r) { toast('Hesap silindi.'); close(); refreshList(); }
    } }, 'Hesabı sil');

    const sanctionsBox = h('div', {}, h('p', { class: 'muted' }, 'Yükleniyor…'));
    const head = h('div', {});
    const groupsBox = h('div', {});

    const drawHead = (d) => {
      const p = d?.profile || {};
      const a = d?.auth || {};
      const insight = d?.insight || {};
      head.replaceChildren(
        h('div', { class: 'who' },
          p.avatar_url ? h('img', { class: 'avatar', src: p.avatar_url, alt: '' }) : null,
          h('div', {}, h('h3', {}, p.display_name || u.displayName || '(adsız)'),
            userState({ ...u, bannedUntil: a.banned_until || u.bannedUntil }))),
        h('dl', {},
          h('dt', {}, 'E-posta'), h('dd', {}, a.email || u.email || '—'),
          h('dt', {}, 'Giriş türü'), h('dd', {}, u.provider || (a.providers || []).join(', ') || '—'),
          h('dt', {}, 'Kayıt'), h('dd', {}, fmt(a.created_at || u.createdAt || p.created_at)),
          h('dt', {}, 'Son giriş'), h('dd', {}, fmt(a.last_sign_in_at || u.lastSignInAt)),
          h('dt', {}, 'Son aktiflik'), h('dd', {}, fmt(d?.live?.updated_at || insight.last_seen_at)),
          h('dt', {}, 'Şu an'), h('dd', {}, d?.live?.status === 'studying' ? 'Çalışıyor'
            : d?.live?.status === 'onBreak' ? 'Molada' : 'Çevrimdışı'),
          h('dt', {}, 'Askı bitişi'), h('dd', {}, (a.banned_until || u.bannedUntil) ? fmt(a.banned_until || u.bannedUntil) : '—'),
          h('dt', {}, 'Kimlik'), h('dd', { class: 'muted' }, u.id)));
    };
    drawHead(null);

    const drawGroups = (d) => {
      const groups = (d?.groups || []).filter((g) => !g.left_at);
      groupsBox.replaceChildren(groups.length ? stackTable(['Grup', 'Rol', ''], groups.map((g) => [
        g.name + (g.is_owner ? ' (kurucu)' : ''),
        roleSelect(g.group_id, u.id, g.role, () => openUser(u, main)),
        h('button', { class: 'btn danger', onclick: async (e) => {
          const reason = await askReason('Gruptan çıkar', `${g.name}`, { danger: true, okLabel: 'Çıkar' });
          if (!reason) return;
          const ok = await run(e.target, () => fn('admin-operations', {
            action: 'remove_group_member', targetGroupId: g.group_id, targetUserId: u.id, reason,
          }).then(() => true));
          if (ok) { toast('Üye çıkarıldı.'); openUser(u, main); }
        } }, 'Çıkar'),
      ])) : h('p', { class: 'muted' }, 'Aktif grup üyeliği yok.'));
    };

    box.append(
      head,
      h('div', { class: 'section' }, h('h4', {}, 'Gruplar ve roller'), groupsBox),
      h('div', { class: 'section' }, h('h4', {}, 'Şifre'), h('div', { class: 'actions' }, tempBtn, mailBtn),
        h('p', { class: 'muted' }, 'E-posta servisi bağlı değilse sıfırlama postası gitmez; geçici şifre her zaman çalışır.')),
      h('div', { class: 'section' }, h('h4', {}, 'Yaptırımlar'), sanctionsBox,
        h('div', { class: 'actions' }, suspendSel, suspendBtn)),
      h('div', { class: 'section' }, h('h4', {}, 'Diğer'), h('div', { class: 'actions' }, nameBtn, deleteBtn)));

    try {
      const d = await fn('admin-operations', { action: 'user_detail', targetUserId: u.id });
      drawHead(d); drawGroups(d);
    } catch (e) { groupsBox.replaceChildren(h('p', { class: 'err' }, errText(e))); }

    // Aktif yaptırımlar (kaldırılabilir)
    try {
      const { data, error } = await sb.from('moderation_sanctions')
        .select('id, action, reason, state, created_at, expires_at')
        .eq('target_user_id', u.id).order('created_at', { ascending: false }).limit(20);
      if (error) throw error;
      const active = (data || []).filter((s) => s.state === 'applied' && (!s.expires_at || new Date(s.expires_at) > new Date()));
      sanctionsBox.replaceChildren(active.length ? h('div', {}, active.map((s) => h('div', { class: 'msg' },
        h('div', { class: 'meta' }, `${SANCTION_LABELS[s.action] || s.action} · ${fmt(s.created_at)}${s.expires_at ? ' → ' + fmt(s.expires_at) : ''}`),
        s.reason,
        h('div', { class: 'actions', style: 'margin-top:8px' }, h('button', { class: 'btn', onclick: async (e) => {
          const reason = await askReason('Yaptırımı kaldır', SANCTION_LABELS[s.action] || s.action);
          if (!reason) return;
          const ok = await run(e.target, () => fn('admin-user-actions', { action: 'moderation_revoke', sanctionId: s.id, targetUserId: u.id, reason }).then(() => true));
          if (ok) { toast('Kaldırıldı.'); close(); refreshList(); }
        } }, 'Kaldır'))))) : h('p', { class: 'muted' }, 'Aktif yaptırım yok.'));
    } catch (e) { sanctionsBox.replaceChildren(h('p', { class: 'err' }, errText(e))); }

  });
}

// ---------------------------------------------------------------- gruplar

async function renderGroups(main) {
  const { data: groups, error } = await sb.from('groups')
    .select('id, name, invite_code, created_at, visibility, member_limit, created_by')
    .order('created_at', { ascending: false });
  if (error) throw error;
  const search = h('input', { type: 'search', placeholder: 'Grup adı veya davet kodu ara' });
  const tbody = h('tbody');
  const count = h('span', { class: 'muted' });
  const draw = () => {
    const q = search.value.trim().toLocaleLowerCase('tr');
    const list = q ? groups.filter((g) => (g.name || '').toLocaleLowerCase('tr').includes(q)
      || (g.invite_code || '').toLowerCase().includes(q)) : groups;
    count.textContent = `${list.length} grup`;
    tbody.replaceChildren(...list.map((g) => h('tr', { class: 'click', onclick: () => openGroup(g, main) },
      h('td', {}, g.name), h('td', {}, g.invite_code || '—'),
      h('td', {}, g.visibility === 'public' ? 'Açık' : 'Özel'),
      h('td', {}, g.member_limit ?? '—'), h('td', {}, fmtDay(g.created_at)))));
  };
  search.addEventListener('input', draw);
  page(main, 'Gruplar', h('div', { class: 'toolbar' }, search, count),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Ad', 'Davet kodu', 'Tür', 'Üye sınırı', 'Kuruluş'].map((t) => h('th', {}, t)))), tbody)));
  draw();
}

// Rol seçici: değişiklik gerekçe ister, sunucu sahip/son yönetici korumasını
// uygular (0157). Hata ya da vazgeçmede seçim eski değerine döner.
const ROLE_ERRORS = {
  cannot_demote_group_owner: 'Grubun kurucusu üyeliğe düşürülemez.',
  last_group_admin: 'Grubun son yöneticisi düşürülemez.',
};
function roleSelect(groupId, userId, role, onDone) {
  const sel = h('select', { 'aria-label': 'Rol' },
    Object.entries(ROLE_LABELS).map(([v, l]) => h('option', { value: v, selected: v === role }, l)));
  sel.addEventListener('change', async () => {
    const next = sel.value;
    const reason = await askReason('Rolü değiştir', `${ROLE_LABELS[role] || role} → ${ROLE_LABELS[next]}`);
    if (!reason) { sel.value = role; return; }
    sel.disabled = true;
    try {
      await fn('admin-operations', { action: 'set_member_role', targetGroupId: groupId, targetUserId: userId, role: next, reason });
      toast('Rol güncellendi.');
      onDone?.();
    } catch (e) {
      const code = Object.keys(ROLE_ERRORS).find((k) => errText(e).includes(k));
      toast(code ? ROLE_ERRORS[code] : errText(e), true);
      sel.value = role;
    } finally { sel.disabled = false; }
  });
  return sel;
}

// Grup mesajları (WP-974): sunucu her okumayı denetim kaydına yazar.
function groupMessages(groupId) {
  const search = h('input', { type: 'search', placeholder: 'Mesajlarda ara' });
  const list = h('div', {});
  const status = h('p', { class: 'muted' });
  const more = h('button', { class: 'btn' }, 'Daha eski');
  let oldest = null;
  const PAGE = 30;
  const load = async (append) => {
    const rows = await rpc('admin_group_messages', {
      p_group_id: groupId, p_query: search.value.trim() || null,
      p_before: append ? oldest : null, p_limit: PAGE,
    }) || [];
    const items = rows.map((m) => h('div', { class: 'msg' },
      h('div', { class: 'meta' }, `${fmt(m.created_at)} · ${m.display_name}`,
        m.is_quarantined ? h('span', { class: 'tag bad', style: 'margin-left:6px' }, 'Karantinada') : null),
      m.body));
    if (append) list.append(...items); else list.replaceChildren(...items);
    if (rows.length) oldest = rows[rows.length - 1].created_at;
    more.hidden = rows.length < PAGE;
    status.textContent = list.childElementCount ? '' : (search.value.trim() ? 'Eşleşen mesaj yok.' : 'Mesaj yok.');
  };
  more.addEventListener('click', (e) => run(e.target, () => load(true)));
  const doSearch = (btn) => run(btn, () => load(false));
  search.addEventListener('keydown', (e) => { if (e.key === 'Enter') doSearch(null); });
  const box = h('div', {},
    h('div', { class: 'toolbar' }, search, h('button', { class: 'btn', onclick: (e) => doSearch(e.target) }, 'Ara')),
    status, list, h('div', { class: 'actions' }, more));
  more.hidden = true;
  status.textContent = 'Yükleniyor…';
  load(false).catch((e) => { status.textContent = ''; list.replaceChildren(h('p', { class: 'err' }, errText(e))); });
  return box;
}

function openGroup(g, main) {
  drawer(async (box, close) => {
    const groupAction = async (btn, action, title, detail, extra = {}, opts) => {
      const reason = await askReason(title, detail, opts);
      if (!reason) return null;
      return run(btn, () => fn('admin-operations', { action, targetGroupId: g.id, reason, ...extra }).then((r) => r ?? true));
    };
    const membersBox = h('div', {}, h('p', { class: 'muted' }, 'Yükleniyor…'));
    box.append(h('h3', {}, g.name),
      h('dl', {},
        h('dt', {}, 'Davet kodu'), h('dd', {}, g.invite_code || '—'),
        h('dt', {}, 'Tür'), h('dd', {}, g.visibility === 'public' ? 'Açık' : 'Özel'),
        h('dt', {}, 'Üye sınırı'), h('dd', {}, g.member_limit ?? '—'),
        h('dt', {}, 'Kuruluş'), h('dd', {}, fmt(g.created_at))),
      h('div', { class: 'section' }, h('h4', {}, 'Üyeler'), membersBox),
      h('div', { class: 'section' }, h('h4', {}, 'Mesajlar'), groupMessages(g.id)),
      h('div', { class: 'section' }, h('h4', {}, 'İşlemler'), h('div', { class: 'actions' },
        h('button', { class: 'btn', onclick: async (e) => {
          if (await groupAction(e.target, 'reset_group_name', 'Grup adını sıfırla', g.name)) { toast('Ad sıfırlandı.'); close(); renderGroups(main); }
        } }, 'Adı sıfırla'),
        h('button', { class: 'btn danger', onclick: async (e) => {
          if (await groupAction(e.target, 'delete_group', 'Grubu sil', `"${g.name}" ve tüm üyelikleri silinir. Geri alınamaz.`, {}, { danger: true, okLabel: 'Sil' })) {
            toast('Grup silindi.'); close(); renderGroups(main);
          }
        } }, 'Grubu sil'))));
    try {
      const members = await fn('admin-operations', { action: 'list_group_members', targetGroupId: g.id });
      const active = (members || []).filter((m) => m.is_active);
      membersBox.replaceChildren(
        h('p', { class: 'muted' }, `${active.length} aktif üye · ada basınca üye detayı açılır`),
        stackTable(['Ad', 'E-posta', 'Rol', 'Son aktiflik', ''], active.map((m) => [
          h('a', { href: '#', class: 'link', onclick: (e) => {
            e.preventDefault();
            openUser({ id: m.id, displayName: m.display_name, email: m.email }, main);
          } }, m.display_name || '(adsız)'),
          m.email || '—',
          roleSelect(g.id, m.id, m.role, () => openGroup(g, main)),
          fmt(m.last_active_at),
          h('button', { class: 'btn danger', onclick: async (e) => {
            if (await groupAction(e.target, 'remove_group_member', 'Gruptan çıkar', m.display_name, { targetUserId: m.id })) {
              toast('Üye çıkarıldı.'); close(); openGroup(g, main);
            }
          } }, 'Çıkar'),
        ])));
    } catch (e) { membersBox.replaceChildren(h('p', { class: 'err' }, errText(e))); }
  });
}

// ---------------------------------------------------------------- destek

const TICKET_STATUS = { open: 'Açık', in_progress: 'İnceleniyor', closed: 'Kapalı' };
const TICKET_TYPE = { feedback: 'Öneri', question: 'Soru', report: 'Şikâyet' };

async function renderTickets(main) {
  const statusSel = h('select', {}, h('option', { value: '' }, 'Tüm durumlar'),
    Object.entries(TICKET_STATUS).map(([v, l]) => h('option', { value: v }, l)));
  const archived = h('input', { type: 'checkbox' });
  const tbody = h('tbody');
  const load = async () => {
    const rows = await rpc('admin_feedback_tickets', {
      p_status: statusSel.value || null, p_type: null, p_include_archived: archived.checked,
    });
    tbody.replaceChildren(...(rows || []).map((t) => h('tr', { class: 'click', onclick: () => openTicket(t, load) },
      h('td', {}, t.subject), h('td', {}, t.reporter_display_name || '—'),
      h('td', {}, TICKET_TYPE[t.ticket_type] || t.ticket_type || t.kind),
      h('td', {}, h('span', { class: 'tag' + (t.status === 'open' ? ' warn' : t.status === 'closed' ? '' : ' ok') }, TICKET_STATUS[t.status] || t.status)),
      h('td', {}, fmt(t.updated_at || t.created_at)))));
    if (!rows?.length) tbody.replaceChildren(h('tr', {}, h('td', { colspan: 5, class: 'muted' }, 'Kayıt yok.')));
  };
  statusSel.addEventListener('change', () => run(null, load));
  archived.addEventListener('change', () => run(null, load));
  page(main, 'Destek talepleri',
    h('div', { class: 'toolbar' }, statusSel, h('label', {}, archived, ' Arşivdekiler de')),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Konu', 'Gönderen', 'Tür', 'Durum', 'Güncelleme'].map((x) => h('th', {}, x)))), tbody)));
  await load();
}

function openTicket(t, reloadList) {
  drawer(async (box, close) => {
    const thread = h('div', {}, h('p', { class: 'muted' }, 'Yükleniyor…'));
    const reply = h('textarea', { placeholder: 'Yanıtın (kullanıcı uygulamada görür)' });
    const statusSel = h('select', {}, Object.entries(TICKET_STATUS).map(([v, l]) => h('option', { value: v, selected: v === t.status }, l)));
    const loadThread = async () => {
      const { data, error } = await sb.from('feedback_ticket_messages').select('sender_role, message, created_at')
        .eq('ticket_id', t.id).order('message_seq');
      if (error) throw error;
      thread.replaceChildren(
        h('div', { class: 'msg' }, h('div', { class: 'meta' }, `${t.reporter_display_name || 'Kullanıcı'} · ${fmt(t.created_at)}`), t.message),
        ...(data || []).map((m) => h('div', { class: 'msg' + (m.sender_role === 'admin' ? ' admin' : '') },
          h('div', { class: 'meta' }, `${m.sender_role === 'admin' ? 'Yönetim' : 'Kullanıcı'} · ${fmt(m.created_at)}`), m.message)));
    };
    box.append(h('h3', {}, t.subject),
      h('p', { class: 'muted' }, `${TICKET_TYPE[t.ticket_type] || t.kind} · ${t.reporter_display_name || '—'}`),
      h('div', { class: 'section' }, h('h4', {}, 'Yazışma'), thread),
      h('div', { class: 'section' }, h('h4', {}, 'Yanıtla'), reply,
        h('div', { class: 'actions', style: 'margin-top:8px' }, h('button', { class: 'btn primary', onclick: async (e) => {
          const text = reply.value.trim();
          if (!text) return;
          const ok = await run(e.target, () => rpc('send_feedback_ticket_message', {
            p_ticket_id: t.id, p_message: text, p_client_message_id: crypto.randomUUID(), p_attachment_path: null,
          }).then(() => true));
          if (ok) { reply.value = ''; toast('Gönderildi.'); await loadThread(); }
        } }, 'Gönder'))),
      h('div', { class: 'section' }, h('h4', {}, 'Durum'), h('div', { class: 'actions' }, statusSel,
        h('button', { class: 'btn', onclick: async (e) => {
          const ok = await run(e.target, () => rpc('admin_update_feedback_status', { p_ticket_id: t.id, p_status: statusSel.value }).then(() => true));
          if (ok) { toast('Durum güncellendi.'); t.status = statusSel.value; reloadList(); }
        } }, 'Kaydet'),
        h('button', { class: 'btn', onclick: async (e) => {
          const arch = !t.archived_at;
          const ok = await run(e.target, () => rpc('admin_set_feedback_archived', { p_ticket_id: t.id, p_archived: arch }).then(() => true));
          if (ok) { toast(arch ? 'Arşivlendi.' : 'Arşivden çıkarıldı.'); close(); reloadList(); }
        } }, t.archived_at ? 'Arşivden çıkar' : 'Arşivle'))));
    try { await loadThread(); } catch (e) { thread.replaceChildren(h('p', { class: 'err' }, errText(e))); }
  });
}

// ---------------------------------------------------------------- şikâyetler

const REPORT_STATUS = { open: 'Açık', in_review: 'İnceleniyor', resolved: 'Çözüldü', rejected: 'Reddedildi' };
const TARGET_TYPE = { user: 'Kullanıcı', group: 'Grup', message: 'Mesaj', class_message: 'Grup mesajı' };

async function renderReports(main) {
  const rows = await rpc('admin_ugc_report_groups');
  page(main, 'Şikâyetler',
    h('p', { class: 'muted' }, 'Uygulama içinden yapılan şikâyetler. Kişiye işlem uygulamak için Kullanıcılar sayfasını kullan.'),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Hedef', 'Sayı', 'Sebepler', 'Önem', 'Durum', 'Son'].map((x) => h('th', {}, x)))),
      h('tbody', {}, rows?.length ? rows.map((r) => h('tr', {},
        h('td', {}, TARGET_TYPE[r.target_type] || r.target_type, h('div', { class: 'muted' }, r.target_id)),
        h('td', {}, r.report_count),
        h('td', {}, (r.reasons || []).join(', ')),
        h('td', {}, r.severity || '—'),
        h('td', {}, REPORT_STATUS[r.status] || r.status),
        h('td', {}, fmt(r.latest_at))))
        : h('tr', {}, h('td', { colspan: 6, class: 'muted' }, 'Şikâyet yok.'))))));
}

// ---------------------------------------------------------------- duyurular

async function renderAnnouncements(main) {
  const { data, error } = await sb.from('announcements').select('id, title, message, target_type, created_at')
    .order('created_at', { ascending: false }).limit(100);
  if (error) throw error;
  const title = h('input', { type: 'text', placeholder: 'Başlık', maxlength: 80 });
  const message = h('textarea', { placeholder: 'Duyuru metni (tüm kullanıcılar görür)' });
  const send = h('button', { class: 'btn primary', onclick: async (e) => {
    if (!title.value.trim() || !message.value.trim()) { toast('Başlık ve metin gerekli.', true); return; }
    const ok = await run(e.target, async () => {
      const { error: insErr } = await sb.from('announcements').insert({
        title: title.value.trim(), message: message.value.trim(), target_type: 'all', target_id: null, created_by: me.id,
      });
      if (insErr) throw insErr;
      return true;
    });
    if (ok) { toast('Duyuru yayınlandı.'); renderAnnouncements(main); }
  } }, 'Herkese yayınla');
  page(main, 'Duyurular',
    h('div', { class: 'card', style: 'margin-bottom:16px' }, title, h('div', { style: 'height:8px' }), message,
      h('div', { class: 'actions', style: 'margin-top:8px' }, send)),
    h('div', {}, (data || []).map((a) => h('div', { class: 'msg' },
      h('div', { class: 'meta' }, `${fmt(a.created_at)} · ${a.target_type === 'all' ? 'Herkes' : a.target_type}`),
      h('strong', {}, a.title), h('div', {}, a.message),
      h('div', { class: 'actions', style: 'margin-top:8px' }, h('button', { class: 'btn danger', onclick: async (e) => {
        if (!confirm('Bu duyuru silinsin mi?')) return;
        const ok = await run(e.target, async () => {
          const { error: delErr } = await sb.from('announcements').delete().eq('id', a.id);
          if (delErr) throw delErr;
          return true;
        });
        if (ok) { toast('Silindi.'); renderAnnouncements(main); }
      } }, 'Sil'))))));
}

// ---------------------------------------------------------------- denetim

async function renderAudit(main) {
  const { data, error } = await sb.from('admin_audit_logs').select('action, reason, target_user_email, created_at')
    .order('created_at', { ascending: false }).limit(200);
  if (error) throw error;
  page(main, 'Denetim kaydı',
    h('p', { class: 'muted' }, 'Yönetim işlemlerinin son 200 kaydı.'),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Zaman', 'İşlem', 'Hedef', 'Gerekçe'].map((x) => h('th', {}, x)))),
      h('tbody', {}, (data || []).map((r) => h('tr', {},
        h('td', {}, fmt(r.created_at)), h('td', {}, r.action), h('td', {}, r.target_user_email || '—'), h('td', {}, r.reason)))))));
}

start();
