import 'package:intl/intl.dart';

/// WP-972: sohbet balonundaki zaman damgası.
///
/// - bugün: `14:32`
/// - dün: `Dün 14:32` ([yesterday] katalogdan gelir)
/// - bu yıl: `3 Ara 14:32`
/// - başka yıl: `3 Ara 2025 14:32`
///
/// Gün ve saat **cihazın yerel saat dilimine** göre hesaplanır: [sentAt] DB'den
/// UTC gelir (WP-254), `toLocal()` ile duvar saatine çevrilir. Ay adı elle
/// yazılmaz; `intl` CLDR verisinden [locale] ile üretilir (WP-294).
String formatChatMessageTime(
  DateTime sentAt, {
  required DateTime now,
  required String locale,
  required String yesterday,
}) {
  final local = sentAt.toLocal();
  final today = now.toLocal();
  final time = DateFormat.Hm(locale).format(local);
  final day = DateTime(local.year, local.month, local.day);
  if (day == DateTime(today.year, today.month, today.day)) return time;
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return '$yesterday $time';
  }
  final date = local.year == today.year
      ? DateFormat.MMMd(locale)
      : DateFormat.yMMMd(locale);
  return '${date.format(local)} $time';
}
