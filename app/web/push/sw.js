'use strict';

// WP-949: Odak Kampı web bildirimleri.
//
// Token Firebase JS SDK ile bu worker'ın kaydına alınır
// (`AppPushNotificationService.webServiceWorkerPath`), mesajı ise doğrudan bu
// dosya gösterir; Firebase SDK'sı burada YÜKLENMEZ.
//
// Neden kendi worker'ımız: dispatcher Android için data-only mesaj yollar
// (`supabase/functions/dispatch-push`, WP-303). Firebase'in hazır worker'ı
// data-only mesajı göstermez, sayfa öndeyken de göstermez. iPhone'daki Safari
// ise her push'ta bildirim gösterilmesini ister; göstermeyen sitenin
// aboneliğini düşürebilir. Bu worker her görünür türü HER ZAMAN gösterir.
//
// Kapsam `push/`: Flutter'ın kendi service worker'ıyla çakışmaz.

const APP_URL = new URL('../', self.location.href).href;

function isTurkish() {
  const lang = (self.navigator && self.navigator.language) || '';
  return lang.toLowerCase().startsWith('tr');
}

// Saf: push yükünden gösterilecek bildirimi çıkarır; gösterilmeyecekse null.
function notificationFor(payload) {
  const data = (payload && payload.data) || {};
  const shown = (payload && payload.notification) || {};
  const type = String(data.notification_type || '').trim();
  // Sessiz sayaç sinyali: yalnız başka cihazdaki uygulamayı uyandırır.
  if (type === 'timer_sync') return null;
  const tr = isTurkish();
  let title = String(shown.title || data.title || '').trim();
  let body = String(shown.body || data.body || '').trim();
  if (type === 'update') {
    // Web kendini günceller; "indir" metni burada yanlış olurdu.
    title = tr ? 'Odak Kampı güncellendi' : 'Focus Camp updated';
    body = tr
      ? 'Yeni sürüm uygulamayı bir sonraki açışında yüklenir.'
      : 'The new version loads the next time you open the app.';
  }
  if (!title) title = tr ? 'Odak Kampı' : 'Focus Camp';
  if (!body) body = tr ? 'Yeni bir bildirimin var.' : 'You have a new notification.';
  const tag = String(data.event_id || data.outbox_id || '') || undefined;
  return {
    title,
    options: {
      body,
      tag,
      icon: APP_URL + 'icons/Icon-192.png',
      badge: APP_URL + 'icons/Icon-192.png',
      data: { url: APP_URL },
    },
  };
}

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  let payload = {};
  try {
    payload = event.data ? event.data.json() : {};
  } catch (_) {
    payload = {};
  }
  const shown = notificationFor(payload);
  if (!shown) return;
  event.waitUntil(self.registration.showNotification(shown.title, shown.options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = (event.notification.data && event.notification.data.url) || APP_URL;
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if (client.url.startsWith(APP_URL) && 'focus' in client) return client.focus();
    }
    if (self.clients.openWindow) return self.clients.openWindow(target);
    return undefined;
  })());
});

// Test için (Node): `module` yalnız orada vardır.
if (typeof module !== 'undefined') module.exports = { notificationFor };
