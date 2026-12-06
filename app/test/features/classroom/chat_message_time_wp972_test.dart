// WP-972: sohbet mesajlarında yalnız saat görünüyordu; tarih de gösterilir.
//   bugün → `14:32` · dün → `Dün 14:32` · bu yıl → `3 Ara 14:32`
//   başka yıl → `3 Ara 2025 14:32`. Gün sınırı cihazın yerel saat dilimidir.
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:online_study_room/features/classroom/widgets/chat_message_time.dart';

String _tr(DateTime sentAt, DateTime now) =>
    formatChatMessageTime(sentAt, now: now, locale: 'tr', yesterday: 'Dün');

String _en(DateTime sentAt, DateTime now) => formatChatMessageTime(
  sentAt,
  now: now,
  locale: 'en',
  yesterday: 'Yesterday',
);

void main() {
  setUpAll(initializeDateFormatting);

  // Yerel (cihaz) saatle kurulur; makinenin saat diliminden bağımsızdır.
  final now = DateTime(2026, 12, 6, 18, 0);

  group('TR', () {
    test('bugün: yalnız saat', () {
      expect(_tr(DateTime(2026, 12, 6, 14, 32), now), '14:32');
    });

    test('dün: "Dün HH:mm"', () {
      expect(_tr(DateTime(2026, 12, 5, 14, 32), now), 'Dün 14:32');
    });

    test('aynı yıl: gün + kısa ay (intl), yıl yok', () {
      expect(_tr(DateTime(2026, 12, 3, 14, 32), now), '3 Ara 14:32');
      expect(_tr(DateTime(2026, 1, 3, 9, 5), now), '3 Oca 09:05');
    });

    test('farklı yıl: yıl da yazılır', () {
      expect(_tr(DateTime(2025, 12, 3, 14, 32), now), '3 Ara 2025 14:32');
    });

    test('yılbaşı: 31 Aralık mesajı 1 Ocak\'ta "Dün" olur', () {
      final newYear = DateTime(2027, 1, 1, 0, 10);
      expect(_tr(DateTime(2026, 12, 31, 23, 50), newYear), 'Dün 23:50');
      expect(_tr(DateTime(2026, 12, 30, 23, 50), newYear), '30 Ara 2026 23:50');
    });
  });

  group('gece yarısı sınırı (yerel)', () {
    test('00:00 bugündür, 23:59 dündür', () {
      final justAfter = DateTime(2026, 12, 6, 0, 1);
      expect(_tr(DateTime(2026, 12, 6, 0, 0), justAfter), '00:00');
      expect(_tr(DateTime(2026, 12, 5, 23, 59), justAfter), 'Dün 23:59');
    });

    test('dünden önceki gece yarısı tarihe döner', () {
      expect(_tr(DateTime(2026, 12, 4, 23, 59), now), '4 Ara 23:59');
      expect(_tr(DateTime(2026, 12, 5, 0, 0), now), 'Dün 00:00');
    });
  });

  group('saat dilimi', () {
    test('UTC damgası cihaz yerel saatine çevrilir', () {
      final utc = DateTime.utc(2026, 12, 6, 11, 32);
      final local = utc.toLocal();
      final out = _tr(utc, local.add(const Duration(minutes: 1)));
      expect(out, DateFormat.Hm('tr').format(local));
      if (local.timeZoneOffset != Duration.zero) {
        expect(out, isNot('11:32'), reason: 'ham UTC saati gösterilmemeli');
      }
    });

    test('gün, UTC değil yerel takvime göre belirlenir', () {
      // Yerel gece yarısından 1 dk önce, UTC damgası olarak gelir (DB biçimi).
      final todayLocal = DateTime(2026, 12, 6, 12);
      final lastMinuteYesterday = DateTime(2026, 12, 5, 23, 59).toUtc();
      expect(lastMinuteYesterday.isUtc, isTrue);
      expect(_tr(lastMinuteYesterday, todayLocal), 'Dün 23:59');
      final firstMinuteToday = DateTime(2026, 12, 6, 0, 0).toUtc();
      expect(_tr(firstMinuteToday, todayLocal), '00:00');
    });

    test('now UTC verilse de karşılaştırma yerel güne göre yapılır', () {
      final sent = DateTime(2026, 12, 6, 0, 30);
      final nowUtc = DateTime(2026, 12, 6, 0, 45).toUtc();
      expect(_tr(sent, nowUtc), '00:30');
    });
  });

  group('EN', () {
    test('bugün / dün / aynı yıl / farklı yıl', () {
      expect(_en(DateTime(2026, 12, 6, 14, 32), now), '14:32');
      expect(_en(DateTime(2026, 12, 5, 14, 32), now), 'Yesterday 14:32');
      expect(_en(DateTime(2026, 12, 3, 14, 32), now), 'Dec 3 14:32');
      expect(_en(DateTime(2025, 12, 3, 14, 32), now), 'Dec 3, 2025 14:32');
    });
  });
}
