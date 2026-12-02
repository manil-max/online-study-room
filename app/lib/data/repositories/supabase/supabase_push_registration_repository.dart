import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/push_notification.dart';
import '../push_registration_repository.dart';

/// WP-906: `register_push_device`'in `p_platform` degeri (`0144`).
///
/// Sunucu yalniz `android`/`ios` kabul eder; iOS disindaki her sey `android`
/// gider (0144 oncesi davranis, eski surumler de parametresiz 'android' yazar).
/// Dispatcher bu degere bakip iOS mesajina `apns` blogu ekler; yanlis platform
/// iOS'ta uygulama kapaliyken bildirimin hic gorunmemesi demektir.
///
/// WP-949: web (iPhone'da ana ekrana eklenmis uygulama dahil) `android`
/// yazilir. Web token'i FCM'de Android gibi data-only mesaj alir ve bildirimi
/// service worker cizer; `ios` yazilsaydi dispatcher anlamsiz bir `apns`
/// blogu eklerdi. Sunucu henuz yalniz `android`/`ios` kabul eder.
String pushPlatformName(TargetPlatform platform, {bool isWeb = kIsWeb}) =>
    !isWeb && platform == TargetPlatform.iOS ? 'ios' : 'android';

class SupabasePushRegistrationRepository implements PushRegistrationRepository {
  SupabasePushRegistrationRepository(
    this._client, {
    TargetPlatform Function()? targetPlatform,
  }) : _targetPlatform = targetPlatform ?? (() => defaultTargetPlatform);

  final SupabaseClient _client;
  final TargetPlatform Function() _targetPlatform;

  @override
  Future<String?> registerDevice(PushDeviceRegistration registration) async {
    try {
      final raw = await _client.rpc(
        'register_push_device',
        params: {
          ...registration.toRpcParams(),
          'p_platform': pushPlatformName(_targetPlatform()),
        },
      );
      final rows = raw as List;
      if (rows.isEmpty) return null;
      return (rows.single as Map)['device_id']?.toString();
    } catch (_) {
      // FCM tokenı veya backend ayrıntısı exception metniyle üst katmana taşınmaz.
      throw const PushRegistrationException('device_registration_failed');
    }
  }

  @override
  Future<void> unregisterDevice(String installationId) async {
    try {
      await _client.rpc(
        'unregister_push_device',
        params: {'p_installation_id': installationId},
      );
    } catch (_) {
      throw const PushRegistrationException('device_unregistration_failed');
    }
  }

  @override
  Future<PushSelfTestRequest> requestSelfTest(String deviceId) async {
    try {
      final response = await _client.rpc(
        'request_push_self_test',
        params: {'p_device_id': deviceId},
      );
      final rows = (response as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) throw const FormatException('missing_self_test');
      return PushSelfTestRequest.fromMap(rows.single);
    } on PostgrestException catch (error) {
      if (error.message.contains('push_test_cooldown')) {
        throw const PushRegistrationException('push_test_cooldown');
      }
      if (error.message.contains('push_test_target_device_required')) {
        throw const PushRegistrationException('device_not_registered');
      }
      throw const PushRegistrationException('push_test_request_failed');
    } catch (_) {
      throw const PushRegistrationException('push_test_request_failed');
    }
  }

  @override
  Future<PushSelfTestStatus?> fetchSelfTestStatus(String outboxId) async {
    try {
      final response = await _client.rpc(
        'get_push_self_test_status',
        params: {'p_outbox_id': outboxId},
      );
      final rows = (response as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) return null;
      return PushSelfTestStatus.fromMap(rows.single);
    } catch (_) {
      throw const PushRegistrationException('push_test_status_failed');
    }
  }
}
