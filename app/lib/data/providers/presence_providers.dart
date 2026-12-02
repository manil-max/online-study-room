import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../../core/config/rollout_config.dart';
import '../../core/config/supabase_config.dart';
import '../models/presence.dart';
import '../repositories/offline/offline_first_presence_repository.dart';
import '../repositories/presence_repository.dart';
import '../repositories/in_memory/in_memory_presence_repository.dart';
import '../repositories/supabase/supabase_presence_repository.dart';
import 'offline_providers.dart';
import 'group_providers.dart';

/// Presence kademesi artık **sabit kod değil**, tek bir rollout yapılandırma
/// noktasından gelir (WP-365). [PresenceProjectionMode.shadow] iki kaynaktan
/// okuyup server-derived yazımı da yapar; [PresenceProjectionMode.projection]
/// tam geçiştir. Provider override edilebildiği için testler ve kill switch
/// uygulamayı veya timer sıcak yolunu değiştirmeden kademe değiştirebilir.
final presenceProjectionModeProvider = Provider<PresenceProjectionMode>(
  (ref) => RolloutConfig.presenceMode,
);

SupabaseClient? _supabaseClientOrNull() {
  if (!SupabaseConfig.isConfigured) return null;
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

/// Heartbeat aralığı: yerel kullanıcı çalışırken presence satırı bu sıklıkta
/// yeniden yazılır (sunucu `updated_at`'i tazelenir). Bkz. [presence_lifecycle].
///
/// WP-953: 20 → 45 sn. Heartbeat artık realtime'a yayınlanmıyor (`0150`):
/// kanonik lease `now + 100 sn`, fan-out satırı ufku daralınca `now + 200 sn`.
/// 45 sn, eski v88 okuyucularının 70 sn'lik eşiğinin altında kalır; projeksiyonu
/// olmayan eski akışta legacy `updated_at` onlar için de taze görünür.
const Duration kPresenceHeartbeatInterval = Duration(seconds: 45);

/// Bir presence satırının "canlı" sayılması için son yazımdan bu yana geçebilecek
/// azami süre. Heartbeat aralığının iki katı + pay (sunucudaki kanonik lease ile
/// aynı, `0150`); uygulama öldürülünce/çökünce heartbeat durur, satır bu süre
/// sonra bayatlar ve çevrimdışı gösterilir. Lease'li (projeksiyon) satırlarda
/// karar `lease_expires_at`'tedir; bu eşik yalnız lease'siz legacy satırlar için.
const Duration kPresenceStaleThreshold = Duration(seconds: 100);

/// Aktif PresenceRepository. Remote katman Supabase veya bellek-içi olabilir;
/// ikisinin üstüne offline-first cache sarılır.
final presenceRepositoryProvider = Provider<PresenceRepository>((ref) {
  final cache = ref.watch(offlineCacheStoreProvider);
  final mode = ref.watch(presenceProjectionModeProvider);
  final client = _supabaseClientOrNull();
  if (client != null) {
    return OfflineFirstPresenceRepository(
      remote: SupabasePresenceRepository(client, mode: mode),
      cache: cache,
    );
  }
  final remote = InMemoryPresenceRepository();
  ref.onDispose(remote.dispose);
  return OfflineFirstPresenceRepository(remote: remote, cache: cache);
});

/// Kuyruk yaşını/son hatayı UI ve destek tanıları için görünür yapar. Timer
/// kontrol akışı bu provider'ı beklemez.
final presenceSyncStatusProvider = FutureProvider<PresenceSyncStatus>((ref) {
  return ref.watch(presenceRepositoryProvider).readSyncStatus();
});

/// Bayat presence satırlarını çevrimdışına çeker (§WP-5 çevrimdışı tespiti).
///
/// `updated_at`'i [kPresenceStaleThreshold]'dan eski olan `studying`/`onBreak`
/// satırlar, uygulaması artık heartbeat atmayan (kapanmış/çökmüş) kullanıcıları
/// temsil eder ve çevrimdışı gösterilir.
///
/// WP-104: Yerel yazımlar `updatedAt` damgalar (`OfflineCacheStore` /
/// `_publishPresence`). Eski cache'te `updatedAt==null` kalmış **aktif**
/// satırlar bayat kabul edilir (yanlış "hâlâ çalışıyor" kilidi önlenir).
/// Sunucudan gelen satırlarda `updated_at` her zaman vardır ve kazanır.
List<Presence> applyPresenceStaleness(
  List<Presence> rows, {
  required DateTime now,
  Duration threshold = kPresenceStaleThreshold,
}) {
  return [
    for (final p in rows)
      if (p.status == PresenceStatus.offline)
        p
      else if (p.leaseExpiresAt != null)
        now.isBefore(p.leaseExpiresAt!)
            ? p
            : p.copyWith(status: PresenceStatus.offline)
      else if (p.updatedAt == null)
        // Eski null cache: aktif durumu kilitleme — offline göster.
        p.copyWith(status: PresenceStatus.offline)
      else if (now.difference(p.updatedAt!) <= threshold)
        p
      else
        p.copyWith(status: PresenceStatus.offline),
  ];
}

/// Kullanıcının sınıfındaki tüm üyelerin canlı durumu; bayat satırlar (heartbeat
/// atmayan, kapanmış uygulamalar) çevrimdışı olarak gösterilir (§WP-5).
///
/// Bayatlama zaman-tabanlıdır: DB değişmese bile liste [kPresenceHeartbeatInterval]
/// aralığıyla yeniden değerlendirilir; böylece eşik dolan bir üye, başka bir DB
/// olayı beklenmeden çevrimdışına düşer. `StreamProvider` olarak kalır → mevcut
/// `.value` kullanan tüketiciler ve `overrideWith((ref) => Stream...)` testleri
/// aynen çalışır.
final groupPresenceProvider = StreamProvider<List<Presence>>((ref) {
  final group = ref.watch(userGroupProvider).value;
  if (group == null) return Stream.value(const []);

  final repo = ref.watch(presenceRepositoryProvider);
  final controller = StreamController<List<Presence>>();
  var latest = const <Presence>[];

  final sub = repo.watchGroupPresence(group.id).listen((rows) {
    latest = rows;
    controller.add(rows);
  }, onError: controller.addError);
  // Periyodik yeniden değerlendirme (bayatlama için); en son satırları tekrar iter.
  final ticker = Timer.periodic(
    kPresenceHeartbeatInterval,
    (_) => controller.add(latest),
  );
  ref.onDispose(() {
    sub.cancel();
    ticker.cancel();
    controller.close();
  });

  return controller.stream.map(
    (rows) => applyPresenceStaleness(rows, now: DateTime.now()),
  );
});
