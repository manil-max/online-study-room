import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../prefs/app_prefs.dart';

/// Bildirim Merkezi tercihleri (§WP-36). Tüm türler ve sessiz saatler tek
/// yerden yönetilir; değerler cihazda `SharedPreferences` ile kalıcıdır.
class NotificationPreferences {
  const NotificationPreferences({
    required this.nudgeNotificationsEnabled,
    required this.announcementsEnabled,
    required this.updatesEnabled,
    required this.quietHoursEnabled,
    required this.quietStartMinutes,
    required this.quietEndMinutes,
    this.smartStreakReminderEnabled = false,
    this.smartWeeklySummaryEnabled = false,
    this.nudgeHourlyLimitEnabled = false,
  });

  final bool nudgeNotificationsEnabled;
  final bool announcementsEnabled;
  final bool updatesEnabled;
  final bool quietHoursEnabled;

  /// WP-153: seri koruma (varsayılan kapalı). WP-923: kullanıcı bildirim
  /// iznini verince, anahtara hiç dokunmamışsa açılır
  /// ([NotificationPreferencesNotifier.enableSmartRemindersAfterPermissionGrant]).
  final bool smartStreakReminderEnabled;

  /// WP-153: haftalık özet (varsayılan kapalı). WP-923: seri koruma ile aynı.
  final bool smartWeeklySummaryEnabled;

  /// WP-947: "dürtmeleri seyrek göster" — açıkken cihaz saatte en fazla bir
  /// dürtme bildirimi gösterir; diğerleri Bildirim Merkezi'nde durur.
  /// Varsayılan kapalı (sunucu zaten alıcı başına saatte 3 ile sınırlar).
  final bool nudgeHourlyLimitEnabled;

  /// Gün içi dakika cinsinden (0–1439) sessiz saat başlangıcı ve bitişi.
  final int quietStartMinutes;
  final int quietEndMinutes;

  /// Verilen an sessiz saat aralığında mı? Gece yarısını saran aralıkları
  /// (ör. 22:00–07:00) da doğru değerlendirir.
  bool isWithinQuietHours(DateTime now) {
    if (!quietHoursEnabled) return false;
    if (quietStartMinutes == quietEndMinutes) return false;
    final m = now.hour * 60 + now.minute;
    if (quietStartMinutes < quietEndMinutes) {
      return m >= quietStartMinutes && m < quietEndMinutes;
    }
    // Gece yarısını saran aralık.
    return m >= quietStartMinutes || m < quietEndMinutes;
  }

  NotificationPreferences copyWith({
    bool? nudgeNotificationsEnabled,
    bool? announcementsEnabled,
    bool? updatesEnabled,
    bool? quietHoursEnabled,
    int? quietStartMinutes,
    int? quietEndMinutes,
    bool? smartStreakReminderEnabled,
    bool? smartWeeklySummaryEnabled,
    bool? nudgeHourlyLimitEnabled,
  }) {
    return NotificationPreferences(
      nudgeNotificationsEnabled:
          nudgeNotificationsEnabled ?? this.nudgeNotificationsEnabled,
      announcementsEnabled: announcementsEnabled ?? this.announcementsEnabled,
      updatesEnabled: updatesEnabled ?? this.updatesEnabled,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartMinutes: quietStartMinutes ?? this.quietStartMinutes,
      quietEndMinutes: quietEndMinutes ?? this.quietEndMinutes,
      smartStreakReminderEnabled:
          smartStreakReminderEnabled ?? this.smartStreakReminderEnabled,
      smartWeeklySummaryEnabled:
          smartWeeklySummaryEnabled ?? this.smartWeeklySummaryEnabled,
      nudgeHourlyLimitEnabled:
          nudgeHourlyLimitEnabled ?? this.nudgeHourlyLimitEnabled,
    );
  }
}

class NotificationPreferencesNotifier
    extends Notifier<NotificationPreferences> {
  static const kNudgeNotifications = 'notification_nudges_enabled';
  static const kAnnouncements = 'notification_announcements_enabled';
  static const kUpdates = 'notification_updates_enabled';
  static const kQuietEnabled = 'notification_quiet_enabled';
  static const kQuietStart = 'notification_quiet_start';
  static const kQuietEnd = 'notification_quiet_end';
  static const kSmartStreak = 'notification_smart_streak_enabled';
  static const kSmartWeekly = 'notification_smart_weekly_enabled';
  static const kNudgeHourlyLimit = 'notification_nudge_hourly_limit_enabled';

  static const _defaultQuietStart = 22 * 60; // 22:00
  static const _defaultQuietEnd = 7 * 60; // 07:00

  @override
  NotificationPreferences build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return NotificationPreferences(
      nudgeNotificationsEnabled: prefs.getBool(kNudgeNotifications) ?? true,
      announcementsEnabled: prefs.getBool(kAnnouncements) ?? true,
      updatesEnabled: prefs.getBool(kUpdates) ?? true,
      quietHoursEnabled: prefs.getBool(kQuietEnabled) ?? false,
      quietStartMinutes: prefs.getInt(kQuietStart) ?? _defaultQuietStart,
      quietEndMinutes: prefs.getInt(kQuietEnd) ?? _defaultQuietEnd,
      // WP-153: opt-in only
      smartStreakReminderEnabled: prefs.getBool(kSmartStreak) ?? false,
      smartWeeklySummaryEnabled: prefs.getBool(kSmartWeekly) ?? false,
      nudgeHourlyLimitEnabled: prefs.getBool(kNudgeHourlyLimit) ?? false,
    );
  }

  Future<void> setNudgeNotificationsEnabled(bool value) => _setBool(
    kNudgeNotifications,
    value,
    () => state = state.copyWith(nudgeNotificationsEnabled: value),
  );

  Future<void> setNudgeHourlyLimitEnabled(bool value) => _setBool(
    kNudgeHourlyLimit,
    value,
    () => state = state.copyWith(nudgeHourlyLimitEnabled: value),
  );

  Future<void> setAnnouncementsEnabled(bool value) => _setBool(
    kAnnouncements,
    value,
    () => state = state.copyWith(announcementsEnabled: value),
  );

  Future<void> setUpdatesEnabled(bool value) => _setBool(
    kUpdates,
    value,
    () => state = state.copyWith(updatesEnabled: value),
  );

  Future<void> setQuietHoursEnabled(bool value) => _setBool(
    kQuietEnabled,
    value,
    () => state = state.copyWith(quietHoursEnabled: value),
  );

  Future<void> setSmartStreakReminderEnabled(bool value) => _setBool(
    kSmartStreak,
    value,
    () => state = state.copyWith(smartStreakReminderEnabled: value),
  );

  Future<void> setSmartWeeklySummaryEnabled(bool value) => _setBool(
    kSmartWeekly,
    value,
    () => state = state.copyWith(smartWeeklySummaryEnabled: value),
  );

  /// WP-923: onboarding "İstersen günlük hatırlatma al" diyordu ama izin
  /// verildiğinde hiçbir hatırlatma açılmıyordu — seri koruma ve haftalık özet
  /// opt-in olarak kapalı kalıyordu. Kullanıcı sistem bildirim iznini
  /// **verdiği** anda çağrılır ve ikisini açar.
  ///
  /// 🔴 Yalnız anahtar hiç yazılmamışsa: Bildirim Merkezi'nde bilerek
  /// kapatılmış bir tercih (anahtar `false` olarak kayıtlı) ezilmez. Açılan
  /// değer de yazıldığı için ikinci bir izin olayı artık hiçbir şeyi değiştirmez.
  /// İzin reddedilirse çağrılmaz; varsayılanlar kapalı kalır.
  Future<void> enableSmartRemindersAfterPermissionGrant() async {
    final prefs = ref.read(sharedPreferencesProvider);
    var next = state;
    if (!prefs.containsKey(kSmartStreak)) {
      await prefs.setBool(kSmartStreak, true);
      next = next.copyWith(smartStreakReminderEnabled: true);
    }
    if (!prefs.containsKey(kSmartWeekly)) {
      await prefs.setBool(kSmartWeekly, true);
      next = next.copyWith(smartWeeklySummaryEnabled: true);
    }
    state = next;
  }

  Future<void> setQuietHours({
    required int startMinutes,
    required int endMinutes,
  }) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(kQuietStart, startMinutes);
    await prefs.setInt(kQuietEnd, endMinutes);
    state = state.copyWith(
      quietStartMinutes: startMinutes,
      quietEndMinutes: endMinutes,
    );
  }

  Future<void> _setBool(String key, bool value, void Function() apply) async {
    await ref.read(sharedPreferencesProvider).setBool(key, value);
    apply();
  }
}

final notificationPreferencesProvider =
    NotifierProvider<NotificationPreferencesNotifier, NotificationPreferences>(
      NotificationPreferencesNotifier.new,
    );
