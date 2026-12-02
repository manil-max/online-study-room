import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:online_study_room/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/nudge.dart';
import '../config/firebase_push_config.dart';
import '../l10n/system_localizations.dart';
import 'flutter_test_host.dart';
import 'notification_platform.dart';
import 'notification_preferences.dart';
import 'timer_sync_signal.dart';
import 'web_push_support.dart';

/// `initialize()`'ın kuracağı kanal türleri. `_channelFor` bu türleri kanal
/// kimliği + görünen ad/açıklamaya çevirir; liste ile eşleme tek yerde durur.
const kNotificationChannelTypes = <String>[
  'nudge',
  'self_test',
  'update',
  'announcement',
];

const _seenPushEventIdsKey = 'push_seen_event_ids_v1';
const _lastPushEventIdKey = 'push_last_event_id';
const _lastPushTypeKey = 'push_last_type';

/// WP-773: surum bildiriminin cihaz dilindeki icerigi. **Saf.**
///
/// Payload `version_name` tasir (`enqueue_update_push`, 0066); bossa surumsuz
/// govde. Payload'daki `title`/`body` BILEREK okunmaz: ikisi de Turkce sabit.
({String title, String body}) localizedUpdatePush(
  AppLocalizations l10n,
  Map<String, dynamic> data,
) {
  final version = (data['version_name'] ?? '').toString().trim();
  // WP-874: beta bildirimi "Beta" diye söyler; aynı telefonda Play sürümü de
  // olan kişi bildirimi normal sürümden sanmasın.
  final isBeta = (data['target_channel'] ?? '').toString().trim() == 'beta';
  return (
    title: isBeta ? l10n.pushUpdateTitleBeta : l10n.pushUpdateTitle,
    body: version.isEmpty
        ? l10n.pushUpdateBodyGeneric
        : l10n.pushUpdateBody(version),
  );
}

const _lastPushReceivedAtKey = 'push_last_received_at';

enum AppPushPermission { authorized, denied, notDetermined, unsupported }

@immutable
class AppPushSnapshot {
  const AppPushSnapshot({
    required this.supported,
    required this.configStatus,
    required this.initialized,
    required this.permission,
    required this.notificationsEnabled,
    required this.hasToken,
    this.lastReceivedAt,
    this.lastEventId,
    this.lastType,
    this.errorCode,
  });

  final bool supported;
  final FirebasePushConfigStatus configStatus;
  final bool initialized;
  final AppPushPermission permission;
  final bool notificationsEnabled;
  final bool hasToken;
  final DateTime? lastReceivedAt;
  final String? lastEventId;
  final String? lastType;
  final String? errorCode;
}

/// Platform eklentisini uygulama mantığından ayıran local notification sınırı.
///
/// Gerçek Android adapter'ı plugin hatalarını olduğu gibi iletir. Flutter test
/// hostu ise native registrant bulunmadığı için açık bir no-op adapter kullanır.
abstract class AppLocalNotificationsAdapter {
  Future<void> initialize();

  Future<void> createChannels(List<AndroidNotificationChannel> channels);

  Future<bool> notificationsEnabled();

  Future<bool> requestPermission();

  Future<void> show({
    required int id,
    required String? title,
    required String? body,
    required NotificationDetails notificationDetails,
    required String? payload,
  });
}

class _FlutterAppLocalNotificationsAdapter
    implements AppLocalNotificationsAdapter {
  _FlutterAppLocalNotificationsAdapter(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> initialize() =>
      _plugin.initialize(settings: kLocalNotificationInitSettings);

  @override
  Future<void> createChannels(List<AndroidNotificationChannel> channels) async {
    final android = _android;
    for (final channel in channels) {
      await android?.createNotificationChannel(channel);
    }
  }

  @override
  Future<bool> notificationsEnabled() async {
    // WP-901: iOS'ta Android eklentisi yok; `?? false` iOS'u kalıcı olarak
    // "bildirim kapalı" gösterirdi.
    if (isIosTarget) return await darwinNotificationsEnabled(_plugin) ?? false;
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    if (isIosTarget) return requestDarwinNotificationPermission(_plugin);
    return await _android?.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> show({
    required int id,
    required String? title,
    required String? body,
    required NotificationDetails notificationDetails,
    required String? payload,
  }) => _plugin.show(
    id: id,
    title: title,
    body: body,
    notificationDetails: notificationDetails,
    payload: payload,
  );
}

class _NoopAppLocalNotificationsAdapter
    implements AppLocalNotificationsAdapter {
  const _NoopAppLocalNotificationsAdapter();

  @override
  Future<void> initialize() async {}

  @override
  Future<void> createChannels(
    List<AndroidNotificationChannel> channels,
  ) async {}

  @override
  Future<bool> notificationsEnabled() async => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> show({
    required int id,
    required String? title,
    required String? body,
    required NotificationDetails notificationDetails,
    required String? payload,
  }) async {}
}

/// Sosyal/remote bildirimlerin tek local presentation koordinatörü.
/// Alarm full-screen ve native timer FGS bilinçli olarak ayrı kalır.
///
/// WP-901: iOS'ta da çalışır. Dispatcher yalnız `data` mesajı gönderir (bkz.
/// `dispatch-push` — `notification` bloğu bilerek yok); iOS'ta bu mesaj
/// uygulama ÖNDEYKEN `onMessage`a düşer ve burada yerel bildirim olarak
/// gösterilir. Android kanal kurulumu iOS'ta no-op'tur (Android eklentisi
/// çözülmez).
class AppNotificationCoordinator {
  AppNotificationCoordinator._(this._adapter) : _isAndroidOverride = null;

  @visibleForTesting
  AppNotificationCoordinator.forTesting(this._adapter, {bool isAndroid = true})
    : _isAndroidOverride = isAndroid;

  static final instance = AppNotificationCoordinator._(
    isFlutterTestHost
        ? const _NoopAppLocalNotificationsAdapter()
        : _FlutterAppLocalNotificationsAdapter(
            FlutterLocalNotificationsPlugin(),
          ),
  );

  final AppLocalNotificationsAdapter _adapter;
  final bool? _isAndroidOverride;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized || !_isAndroid) return;
    await _adapter.initialize();
    final l10n = await loadSystemLocalizations();
    final channels = <AndroidNotificationChannel>[
      for (final type in kNotificationChannelTypes)
        _androidChannel(_channelFor(type, l10n)),
    ];
    await _adapter.createChannels(channels);
    _initialized = true;
  }

  Future<bool> notificationsEnabled() async {
    if (!_isAndroid) return false;
    await initialize();
    return _adapter.notificationsEnabled();
  }

  Future<bool> requestPermission() async {
    if (!_isAndroid) return false;
    await initialize();
    return _adapter.requestPermission();
  }

  Future<void> showLocalTest() async {
    if (!_isAndroid) return;
    await initialize();
    final l10n = await loadSystemLocalizations();
    final channel = _channelFor('self_test', l10n);
    await _adapter.show(
      id: 266001,
      title: l10n.appTitle,
      body: l10n.notificationsYerelTestGovdesi,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
        ),
      ),
      payload: 'notification_center:local_test',
    );
  }

  Future<void> showRemote(RemoteMessage message) async {
    if (!_isAndroid) return;
    final eventId = _eventId(message.data, fallback: message.messageId);
    final type = (message.data['notification_type'] ?? 'announcement').trim();
    if (type == 'timer_sync') {
      // Data-only timer sinyali görünür bildirim değildir; state asla payload'dan
      // uygulanmaz. Sadece foreground/app-open reconcile'ı uyandırır.
      await TimerSyncSignal.record(message.data, eventId: eventId);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await _markReceivedOnce(prefs, eventId: eventId, type: type)) return;
    if (type == 'nudge' && !await nudgeHourlyLimitAllows(prefs)) return;

    var title =
        message.notification?.title ??
        (message.data['title'] ?? '').toString().trim();
    var body =
        message.notification?.body ??
        (message.data['body'] ?? '').toString().trim();
    // 🔴 WP-779: `loadSystemLocalizations()` DEGIL. O, `activeAppLocale` adli
    // degisken bir global'i okur ve arka plan isolate'i AYRI bir bellek
    // alanidir: orada global hic tohumlanmaz, cihazin dilinde kalir. Surum
    // bildirimi tam da uygulama KAPALIYKEN duser, yani her zaman o yoldan
    // gecer. Sonuc: uygulamasini Ingilizce yapmis ama cihazi Turkce olan
    // kullanici bildirimi Turkce alirdi -- WP-773'un kapatmak istedigi
    // kusurun ta kendisi, yalniz baska bir kapidan.
    //
    // `prefs` iki satir yukarida zaten elde; kullanicinin DISKTEKI tercihi
    // oradan okunur ve global de ayni turda tohumlanir.
    final l10n = await loadAppLocalizations(prefs);
    if (type == 'update') {
      // WP-773 (sahip, cihazda): uygulama Ingilizceyken surum bildirimi
      // Turkce geliyordu. Sunucu payload'i `release.yml`den SABIT Turkce
      // metin tasir ve dispatcher `update` tipini yerellestirmez. Metin
      // cihazda, cihazin diliyle yeniden kurulur; payload metni yalniz eski
      // surumlerin gordugu yedektir.
      final content = localizedUpdatePush(l10n, message.data);
      title = content.title;
      body = content.body;
    }
    if (title.isEmpty && body.isEmpty) return;
    await initialize();
    final channel = _channelFor(type, l10n);
    await _adapter.show(
      id: eventId.hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          category: type == 'nudge'
              ? AndroidNotificationCategory.message
              : null,
          visibility: NotificationVisibility.public,
        ),
      ),
      payload: '${message.data['route'] ?? 'notification_center'}:$eventId',
    );
  }

  Future<void> showNudge(Nudge nudge) async {
    if (!_isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    final eventId = 'nudge:${nudge.id}';
    if (!await _markReceivedOnce(prefs, eventId: eventId, type: 'nudge')) {
      return;
    }
    if (!await nudgeHourlyLimitAllows(prefs)) return;
    await initialize();
    final l10n = await loadSystemLocalizations();
    final sender = (nudge.senderDisplayName?.trim().isNotEmpty ?? false)
        ? nudge.senderDisplayName!.trim()
        : l10n.coreBirArkadasin;
    final body = nudge.message?.trim().isNotEmpty == true
        ? nudge.message!.trim()
        : l10n.coreSeniCalismayaCagiriyor;
    final channel = _channelFor('nudge', l10n);
    await _adapter.show(
      id: nudge.id.hashCode & 0x7fffffff,
      title: l10n.coreSenderDurttu(sender),
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
          visibility: NotificationVisibility.public,
          ticker: l10n.coreYeniDurtme,
        ),
      ),
      payload: eventId,
    );
  }

  /// Kanal kimliği + Android ayarlarında **görünen** ad/açıklama, tek yerde.
  ///
  /// 🔴 WP-294: eskiden iki ayrı tanım vardı ve ayrışmıştı. `initialize()`
  /// kanalları katalogdan kuruyor, `_channelFor` ise **Türkçe sabit** taşıyordu;
  /// üstelik `description` alanı adın kopyasıydı. Kanal adı/açıklaması Android'de
  /// sistem ayarlarında görünür, yani gerçek bir kullanıcı yüzeyidir.
  ({String id, String name, String description}) _channelFor(
    String type,
    AppLocalizations l10n,
  ) {
    return switch (type) {
      'nudge' => (
        id: 'social_nudges',
        name: l10n.coreDurtmeler,
        description: l10n.notificationsDurtmeKanaliAciklamasi,
      ),
      'self_test' => (
        id: 'push_system_test',
        name: l10n.notificationsHealthTitle,
        description: l10n.notificationsTestKanaliAciklamasi,
      ),
      'update' => (
        id: 'app_updates',
        name: l10n.notificationsGuncellemeBildirimleri,
        description: l10n.notificationsGuncellemeKanaliAciklamasi,
      ),
      _ => (
        id: 'announcements',
        name: l10n.notificationsDuyurular,
        description: l10n.notificationsDuyuruKanaliAciklamasi,
      ),
    };
  }

  AndroidNotificationChannel _androidChannel(
    ({String id, String name, String description}) channel,
  ) {
    return AndroidNotificationChannel(
      channel.id,
      channel.name,
      description: channel.description,
      importance: Importance.high,
    );
  }

  /// Tarihsel ad: artık "yerel sunum destekli platform" demektir (Android +
  /// WP-901 iOS). Test tohumu `isAndroid` adını korur.
  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));
}

/// Firebase/FCM platform köprüsü. Config yoksa hiçbir plugin çağrısı yapmaz.
class AppPushNotificationService {
  AppPushNotificationService._({
    AppNotificationCoordinator? notificationCoordinator,
  }) : _notificationCoordinator =
           notificationCoordinator ?? AppNotificationCoordinator.instance;

  static final instance = AppPushNotificationService._();

  final AppNotificationCoordinator _notificationCoordinator;
  SharedPreferences? _prefs;
  FirebaseMessaging? _messaging;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  bool _initialized = false;
  String? _errorCode;

  /// WP-901: iOS da desteklenir; iOS değerleri eksikse
  /// [FirebasePushConfig.isConfigured] false döner ve push Android'deki gibi
  /// fail-closed kapanır.
  ///
  /// WP-949: web'de tarayıcı Web Push destekliyorsa (iPhone'da yalnız ana
  /// ekrana eklenmiş uygulama) desteklenir.
  bool get isSupported => kIsWeb
      ? webPushAvailable()
      : (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
  bool get isInitialized => _initialized;

  Stream<String> get tokenRefresh =>
      _messaging?.onTokenRefresh ?? const Stream<String>.empty();

  /// WP-949: web'de token'ı alan service worker (`app/web/push/sw.js`).
  /// Kapsamı `push/` olur; Flutter'ın kendi worker'ıyla çakışmaz. Bildirimi
  /// uygulama açık olsa da kapalı olsa da bu worker gösterir.
  @visibleForTesting
  static const webServiceWorkerPath = 'push/sw.js';

  Future<void> bootstrap(SharedPreferences prefs) async {
    _prefs = prefs;
    if (!isSupported || !FirebasePushConfig.isConfigured || _initialized) {
      return;
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebasePushConfig.currentPlatformOptions,
        );
      }
      if (kIsWeb) {
        // WP-949: web'de arka plan isolate'i, yerel kanal ve açılış mesajı
        // yok; bildirimi service worker çizer. Yalnız izin + token gerekir.
        _messaging = FirebaseMessaging.instance;
        _initialized = true;
        _errorCode = null;
        return;
      }
      FirebaseMessaging.onBackgroundMessage(firebasePushBackgroundHandler);
      _messaging = FirebaseMessaging.instance;
      await _messaging!.setAutoInitEnabled(true);
      await _notificationCoordinator.initialize();
      _foregroundSub = FirebaseMessaging.onMessage.listen(
        _notificationCoordinator.showRemote,
      );
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(_markOpened);
      final initial = await _messaging!.getInitialMessage();
      if (initial != null) await _markOpened(initial);
      _initialized = true;
      _errorCode = null;
    } catch (_) {
      _errorCode = 'firebase_initialization_failed';
      _initialized = false;
    }
  }

  Future<AppPushPermission> requestPermission() async {
    if (!isSupported || _messaging == null) {
      return AppPushPermission.unsupported;
    }
    try {
      // WP-949: web'de tarayıcı penceresi yalnız kullanıcı dokunuşunun
      // içinden açılır (Safari); bu yüzden ilk `await` doğrudan izin isteğidir.
      if (!kIsWeb) await _notificationCoordinator.requestPermission();
      final settings = await _messaging!.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      return _permission(settings.authorizationStatus);
    } catch (_) {
      _errorCode = 'notification_permission_failed';
      return AppPushPermission.denied;
    }
  }

  Future<String?> token() async {
    if (!_initialized || _messaging == null) return null;
    try {
      if (kIsWeb) {
        final vapid = FirebasePushConfig.webVapidKey.trim();
        return await _messaging!.getToken(
          vapidKey: vapid.isEmpty ? null : vapid,
          serviceWorkerScriptPath: webServiceWorkerPath,
        );
      }
      return await _messaging!.getToken();
    } catch (_) {
      _errorCode = 'fcm_token_failed';
      return null;
    }
  }

  Future<AppPushSnapshot> snapshot() async {
    final prefs = _prefs;
    if (!isSupported) {
      return const AppPushSnapshot(
        supported: false,
        configStatus: FirebasePushConfigStatus.notConfigured,
        initialized: false,
        permission: AppPushPermission.unsupported,
        notificationsEnabled: false,
        hasToken: false,
      );
    }
    if (!FirebasePushConfig.isConfigured) {
      final rawReceived = prefs?.getString(_lastPushReceivedAtKey);
      return AppPushSnapshot(
        supported: true,
        configStatus: FirebasePushConfig.status,
        initialized: false,
        permission: AppPushPermission.notDetermined,
        notificationsEnabled: false,
        hasToken: false,
        lastReceivedAt: rawReceived == null
            ? null
            : DateTime.tryParse(rawReceived),
        lastEventId: prefs?.getString(_lastPushEventIdKey),
        lastType: prefs?.getString(_lastPushTypeKey),
      );
    }
    AppPushPermission permission = AppPushPermission.notDetermined;
    if (_messaging != null) {
      try {
        final settings = await _messaging!.getNotificationSettings();
        permission = _permission(settings.authorizationStatus);
      } catch (_) {
        _errorCode ??= 'notification_settings_failed';
      }
    }
    final rawReceived = prefs?.getString(_lastPushReceivedAtKey);
    var notificationsEnabled = false;
    if (kIsWeb) {
      // WP-949: web'de ayrı bir "yerel bildirim" anahtarı yok; tarayıcı izni
      // tek kaynaktır.
      notificationsEnabled = permission == AppPushPermission.authorized;
    } else {
      try {
        notificationsEnabled = await _notificationCoordinator
            .notificationsEnabled();
      } catch (_) {
        _errorCode ??= 'local_notification_status_failed';
      }
    }
    return AppPushSnapshot(
      supported: true,
      configStatus: FirebasePushConfig.status,
      initialized: _initialized,
      permission: permission,
      notificationsEnabled: notificationsEnabled,
      hasToken: (await token())?.trim().isNotEmpty ?? false,
      lastReceivedAt: rawReceived == null
          ? null
          : DateTime.tryParse(rawReceived),
      lastEventId: prefs?.getString(_lastPushEventIdKey),
      lastType: prefs?.getString(_lastPushTypeKey),
      errorCode: _errorCode,
    );
  }

  Future<void> _markOpened(RemoteMessage message) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await _markReceivedOnce(
      prefs,
      eventId: _eventId(message.data, fallback: message.messageId),
      type: message.data['notification_type'] ?? 'unknown',
    );
  }

  AppPushPermission _permission(AuthorizationStatus status) => switch (status) {
    AuthorizationStatus.authorized ||
    AuthorizationStatus.provisional => AppPushPermission.authorized,
    AuthorizationStatus.denied => AppPushPermission.denied,
    AuthorizationStatus.notDetermined => AppPushPermission.notDetermined,
  };

  Future<void> dispose() async {
    await _foregroundSub?.cancel();
    await _openedSub?.cancel();
  }
}

@pragma('vm:entry-point')
Future<void> firebasePushBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Firebase.apps.isEmpty && FirebasePushConfig.isConfigured) {
    await Firebase.initializeApp(
      options: FirebasePushConfig.currentPlatformOptions,
    );
  }
  await AppNotificationCoordinator.instance.showRemote(message);
}

String _eventId(Map<String, dynamic> data, {String? fallback}) {
  final type = (data['notification_type'] ?? 'remote').toString();
  final explicit =
      (type == 'self_test'
              ? data['outbox_id'] ?? data['event_id'] ?? fallback
              : data['event_id'] ?? data['outbox_id'] ?? fallback)
          ?.toString()
          .trim();
  return explicit == null || explicit.isEmpty
      ? '$type:${DateTime.now().microsecondsSinceEpoch}'
      : '$type:$explicit';
}

/// WP-947: "dürtmeleri seyrek göster" açıksa saatte en fazla bir dürtme
/// bildirimi gösterilir. Dürtme kaybolmaz; Bildirim Merkezi'nde listelenir.
/// Arka plan isolate'inden de çağrıldığı için tercih diskten okunur.
@visibleForTesting
Future<bool> nudgeHourlyLimitAllows(
  SharedPreferences prefs, {
  DateTime? now,
}) async {
  if (prefs.getBool(NotificationPreferencesNotifier.kNudgeHourlyLimit) !=
      true) {
    return true;
  }
  final at = (now ?? DateTime.now()).toUtc();
  final last = DateTime.tryParse(prefs.getString(_lastNudgeShownAtKey) ?? '');
  if (last != null && at.difference(last) < const Duration(hours: 1)) {
    return false;
  }
  await prefs.setString(_lastNudgeShownAtKey, at.toIso8601String());
  return true;
}

const _lastNudgeShownAtKey = 'notification_last_nudge_shown_at';

Future<bool> _markReceivedOnce(
  SharedPreferences prefs, {
  required String eventId,
  required String type,
}) async {
  final seen = (prefs.getStringList(_seenPushEventIdsKey) ?? const <String>[])
      .toList();
  if (seen.contains(eventId)) return false;
  seen.add(eventId);
  if (seen.length > 100) seen.removeRange(0, seen.length - 100);
  final now = DateTime.now().toUtc();
  await Future.wait([
    prefs.setStringList(_seenPushEventIdsKey, seen),
    prefs.setString(_lastPushEventIdKey, eventId),
    prefs.setString(_lastPushTypeKey, type),
    prefs.setString(_lastPushReceivedAtKey, now.toIso8601String()),
  ]);
  return true;
}
