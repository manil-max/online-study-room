// WP-964 — kodla şifre sıfırlama (WP-959, PC/web/Android "Kodu gir").
//
// `resetPasswordWithCode` önce `verifyOTP(type: recovery)` çağırır. gotrue
// 2.22.0 bu çağrıdan sonra `AuthChangeEvent.passwordRecovery` yayınlar
// (`gotrue_client.dart` verifyOTP sonu). Depo bu olayı
// `passwordRecoveryEvents`e aktarıyordu; AuthGate de buna bakıp İKİNCİ bir
// "yeni şifre" ekranı (RecoveryScreen) açıyordu. Kod ekranı bitince
// `Navigator.pop()` en üstteki rotayı (RecoveryScreen) kapatıyor, kod ekranı
// açık kalıyordu. Öğrenci şifresini değiştirmişken ekranda yine dolu form
// görüyordu; tekrar basınca kod kullanılmış olduğu için "süresi doldu" alıyordu.
//
// İkinci kusur: verifyOTP başarılı, `updateUser` reddedilirse (aynı şifre,
// sızmış şifre) kullanıcı yeni şifreyle yeniden dener. Kod tek kullanımlıktır;
// ikinci deneme yine verifyOTP çağırıp "kod geçersiz" alıyordu.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:online_study_room/data/repositories/auth_repository.dart';
import 'package:online_study_room/data/repositories/supabase/supabase_auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show OtpType, SupabaseClient;

const _email = 'ogrenci@okul.com';

Map<String, dynamic> _user() => {
  'id': 'user-1',
  'email': _email,
  'aud': 'authenticated',
  'created_at': '2026-09-01T10:00:00Z',
  'app_metadata': <String, dynamic>{},
  'user_metadata': {'display_name': 'Ali'},
};

Map<String, dynamic> _session() => {
  'access_token': 'test-access-token',
  'refresh_token': 'test-refresh-token',
  'token_type': 'bearer',
  'expires_in': 3600,
  'user': _user(),
};

class _Server {
  int verifyCalls = 0;
  int writeCalls = 0;

  /// Sıradaki `PUT /user` yanıtları; boşsa başarı.
  final writeFailures = <bool>[];

  Future<http.StreamedResponse> handle(http.BaseRequest request) async {
    final path = request.url.path;
    if (path.endsWith('/verify')) {
      verifyCalls++;
      if (verifyCalls > 1) {
        // Kod tek kullanımlık: ikinci doğrulama reddedilir.
        return _json(request, {
          'error_code': 'otp_expired',
          'msg': 'Token has expired or is invalid',
        }, status: 403);
      }
      return _json(request, _session());
    }
    if (path.contains('/profiles')) return _json(request, <dynamic>[]);
    if (request.method == 'PUT' && path.endsWith('/user')) {
      writeCalls++;
      final fail = writeFailures.isNotEmpty && writeFailures.removeAt(0);
      if (fail) {
        return _json(request, {
          'error_code': 'same_password',
          'msg': 'New password should be different from the old password.',
        }, status: 422);
      }
      return _json(request, _user());
    }
    return _json(request, <String, dynamic>{});
  }
}

Future<(SupabaseAuthRepository, _Server)> _repo() async {
  final server = _Server();
  final client = SupabaseClient(
    'http://localhost:54321',
    'test-anon-key',
    httpClient: _FakeClient(server.handle),
  );
  final repo = SupabaseAuthRepository(client);
  return (repo, server);
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  test(
    '🔴 kodla sıfırlama ikinci bir "yeni şifre" ekranı tetiklemez',
    () async {
      final (repo, _) = await _repo();
      var recoveryEvents = 0;
      final recoverySub = repo.passwordRecoveryEvents.listen(
        (_) => recoveryEvents++,
      );
      // AuthGate gibi oturum akışını dinle (olay döngüsü bu akışta döner).
      final authSub = repo.authStateChanges().listen((_) {}, onError: (_) {});
      addTearDown(recoverySub.cancel);
      addTearDown(authSub.cancel);
      await _settle();

      await repo.resetPasswordWithCode(
        email: _email,
        code: '12345678',
        newPassword: 'yenisifre1',
      );
      await _settle();

      expect(
        recoveryEvents,
        0,
        reason:
            'kod ekranı şifreyi zaten yazdı; RecoveryScreen açılmamalı '
            '(kod ekranının pop() çağrısı onu kapatıp kendisi açık kalıyordu)',
      );
    },
  );

  test('bağlantıdan gelen gerçek recovery olayı hâlâ iletilir', () async {
    final server = _Server();
    final client = SupabaseClient(
      'http://localhost:54321',
      'test-anon-key',
      httpClient: _FakeClient(server.handle),
    );
    final repo = SupabaseAuthRepository(client);
    var recoveryEvents = 0;
    final recoverySub = repo.passwordRecoveryEvents.listen(
      (_) => recoveryEvents++,
    );
    final authSub = repo.authStateChanges().listen((_) {}, onError: (_) {});
    addTearDown(recoverySub.cancel);
    addTearDown(authSub.cancel);
    await _settle();

    // Android bağlantısı / e-postadaki token: depo dışından verifyOTP.
    await client.auth.verifyOTP(
      email: _email,
      token: '12345678',
      type: OtpType.recovery,
    );
    await _settle();

    expect(recoveryEvents, 1);
  });

  test(
    '🔴 şifre reddedilince yeni şifreyle tekrar deneme kodu yeniden istemez',
    () async {
      final (repo, server) = await _repo();
      final authSub = repo.authStateChanges().listen((_) {}, onError: (_) {});
      addTearDown(authSub.cancel);
      await _settle();
      server.writeFailures.add(true); // ilk yazım: "aynı şifre"

      await expectLater(
        repo.resetPasswordWithCode(
          email: _email,
          code: '12345678',
          newPassword: 'eskisifre1',
        ),
        throwsA(isA<AuthException>()),
      );

      await repo.resetPasswordWithCode(
        email: _email,
        code: '12345678',
        newPassword: 'yenisifre1',
      );
      expect(server.verifyCalls, 1, reason: 'kod tek kullanımlık');
      expect(server.writeCalls, 2);
    },
  );
}

http.StreamedResponse _json(
  http.BaseRequest request,
  Object body, {
  int status = 200,
}) {
  return http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode(body))),
    status,
    request: request,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _handler(request);
}
