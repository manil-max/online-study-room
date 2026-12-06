import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:online_study_room/core/config/app_build_manifest.dart';
import 'package:online_study_room/core/config/remote_server_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WP-970: uzak sunucu config'i — önbellek + gömülü fallback + izinli host.
const _stagingRef = 'rskiuyjabyzelqododpa';
const _otherRef = 'abcdefghijklmnopqrst';
const _prodRef = 'jiphfrpzvkpzubbkhrwb';
const _configUrl = 'https://example.github.io/config/staging.json';

const _embedded = ServerEndpoint(
  url: 'https://$_stagingRef.supabase.co',
  anonKey: 'sb_publishable_embedded',
  source: ServerConfigSource.embedded,
);

String _json({
  Object? schemaVersion = 1,
  Object? environment = 'staging',
  Object? url = 'https://$_otherRef.supabase.co',
  Object? key = 'sb_publishable_remote',
  Object? minAppVersion,
}) => jsonEncode({
  'schemaVersion': ?schemaVersion,
  'environment': ?environment,
  'supabaseUrl': ?url,
  'supabaseAnonKey': ?key,
  'minAppVersion': ?minAppVersion,
});

Future<(RemoteServerConfigLoader, SharedPreferences, List<Uri>)> _loader({
  required FutureOr<http.Response> Function(http.Request) handler,
  Map<String, Object> initialPrefs = const {},
  String configUrl = _configUrl,
  AppEnvironment environment = AppEnvironment.staging,
  String appVersion = '1.0.42-beta.1',
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();
  final calls = <Uri>[];
  final loader = RemoteServerConfigLoader(
    configUrl: configUrl,
    environment: environment,
    appVersion: appVersion,
    embedded: _embedded,
    prefs: prefs,
    client: MockClient((req) async {
      calls.add(req.url);
      return handler(req);
    }),
    forbiddenHosts: const {'$_prodRef.supabase.co'},
    timeout: const Duration(milliseconds: 200),
  );
  return (loader, prefs, calls);
}

const _cacheKey = 'remote_server_config.v1.staging';

void main() {
  group('açılış akışı', () {
    test('başarılı JSON: uzak değer kullanılır ve önbelleğe yazılır', () async {
      final (loader, prefs, calls) = await _loader(
        handler: (_) => http.Response(_json(), 200),
      );
      final result = await loader.load();
      expect(result.source, ServerConfigSource.remote);
      expect(result.url, 'https://$_otherRef.supabase.co');
      expect(result.anonKey, 'sb_publishable_remote');
      expect(prefs.getString(_cacheKey), _json());
      expect(calls.single.toString(), _configUrl);
    });

    test('zaman aşımı: gömülü değere düşer, önbellek yazılmaz', () async {
      final (loader, prefs, _) = await _loader(
        handler: (_) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response(_json(), 200);
        },
      );
      final sw = Stopwatch()..start();
      final result = await loader.load();
      expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
      expect(result.source, ServerConfigSource.embedded);
      expect(result.url, _embedded.url);
      expect(prefs.getString(_cacheKey), isNull);
    });

    test('ağ hatası ve HTTP 404: gömülü değer', () async {
      for (final handler in <FutureOr<http.Response> Function(http.Request)>[
        (_) => throw const SocketException('offline'),
        (_) => http.Response('not found', 404),
      ]) {
        final (loader, _, _) = await _loader(handler: handler);
        expect((await loader.load()).source, ServerConfigSource.embedded);
      }
    });

    test('bozuk JSON: gömülü değer', () async {
      final (loader, prefs, _) = await _loader(
        handler: (_) => http.Response('{"schemaVersion": 1, ', 200),
      );
      expect((await loader.load()).source, ServerConfigSource.embedded);
      expect(prefs.getString(_cacheKey), isNull);
    });

    test('izinsiz host: reddedilir, gömülü değer', () async {
      final (loader, _, _) = await _loader(
        handler: (_) => http.Response(_json(url: 'https://evil.example.com'), 200),
      );
      expect((await loader.load()).source, ServerConfigSource.embedded);
    });

    test('önbellek varsa hemen onunla açılır, arka planda tazelenir', () async {
      final cached = _json(url: 'https://$_otherRef.supabase.co');
      const newRef = 'zzzzzzzzzzzzzzzzzzzz';
      final fresh = _json(url: 'https://$newRef.supabase.co');
      final gate = Completer<void>();
      final (loader, prefs, calls) = await _loader(
        initialPrefs: {_cacheKey: cached},
        handler: (_) async {
          await gate.future;
          return http.Response(fresh, 200);
        },
      );
      final result = await loader.load();
      // Ağ cevabı beklenmeden önbellekle döndü.
      expect(result.source, ServerConfigSource.cache);
      expect(result.url, 'https://$_otherRef.supabase.co');
      gate.complete();
      await loader.backgroundRefresh;
      expect(calls, hasLength(1));
      // Yeni değer bir sonraki açılışta etkin.
      expect(prefs.getString(_cacheKey), fresh);
    });

    test('ağ yok + önbellek var: önbelleğe düşer, önbellek korunur', () async {
      final cached = _json();
      final (loader, prefs, _) = await _loader(
        initialPrefs: {_cacheKey: cached},
        handler: (_) => throw const SocketException('offline'),
      );
      final result = await loader.load();
      expect(result.source, ServerConfigSource.cache);
      await loader.backgroundRefresh;
      expect(prefs.getString(_cacheKey), cached);
    });

    test('bozuk önbellek yok sayılır, uzaktan getirilir', () async {
      final (loader, _, _) = await _loader(
        initialPrefs: {_cacheKey: _json(url: 'https://evil.example.com')},
        handler: (_) => http.Response(_json(), 200),
      );
      expect((await loader.load()).source, ServerConfigSource.remote);
    });

    test('config adresi yok / https değil / local ortam: ağa çıkılmaz', () async {
      for (final (url, env) in [
        ('', AppEnvironment.staging),
        ('http://example.com/c.json', AppEnvironment.staging),
        (_configUrl, AppEnvironment.local),
      ]) {
        final (loader, _, calls) = await _loader(
          configUrl: url,
          environment: env,
          handler: (_) => http.Response(_json(), 200),
        );
        expect((await loader.load()).source, ServerConfigSource.embedded);
        expect(calls, isEmpty);
      }
    });
  });

  group('doğrulama', () {
    ServerEndpoint parse(String body, {String appVersion = '1.0.42'}) =>
        RemoteServerConfig.parse(
          body,
          environment: AppEnvironment.staging,
          appVersion: appVersion,
          forbiddenHosts: const {'$_prodRef.supabase.co'},
        );

    void rejects(String body, String code, {String appVersion = '1.0.42'}) {
      expect(
        () => parse(body, appVersion: appVersion),
        throwsA(
          isA<RemoteConfigRejected>().having((e) => e.code, 'code', code),
        ),
      );
    }

    test('şema ve alanlar', () {
      rejects('[]', 'not_an_object');
      rejects('not json', 'malformed_json');
      rejects(_json(schemaVersion: 2), 'schema_version');
      rejects(_json(environment: 'production'), 'environment_mismatch');
      rejects(_json(key: null), 'missing_fields');
      rejects(_json(url: 42), 'missing_fields');
      rejects(jsonEncode({'x': 'y' * 20000}), 'too_large');
    });

    test('yalnız https ve düz kök URL', () {
      rejects(_json(url: 'http://$_otherRef.supabase.co'), 'not_https');
      rejects(_json(url: 'https://$_otherRef.supabase.co:8443'), 'invalid_url_shape');
      rejects(_json(url: 'https://u:p@$_otherRef.supabase.co'), 'invalid_url_shape');
      rejects(_json(url: 'https://$_otherRef.supabase.co/x'), 'invalid_url_shape');
      rejects(_json(url: 'https://$_otherRef.supabase.co/?a=1'), 'invalid_url_shape');
    });

    test('izinli host listesi', () {
      rejects(_json(url: 'https://evil.example.com'), 'host_not_allowed');
      rejects(_json(url: 'https://supabase.co.evil.com'), 'host_not_allowed');
      rejects(_json(url: 'https://a.b.supabase.co'), 'host_not_allowed');
      rejects(_json(url: 'https://short.supabase.co'), 'host_not_allowed');
      expect(parse(_json()).url, 'https://$_otherRef.supabase.co');
    });

    test('kanal koruması: staging derlemesi production ref\'ine gidemez', () {
      rejects(_json(url: 'https://$_prodRef.supabase.co'), 'cross_environment_host');
    });

    test('gizli anahtar reddedilir', () {
      rejects(_json(key: 'sb_secret_abc'), 'unsafe_key');
      rejects(_json(key: 'not-a-key'), 'unsafe_key');
    });

    test('minAppVersion', () {
      expect(parse(_json(minAppVersion: '1.0.42')).anonKey, isNotEmpty);
      expect(
        parse(_json(minAppVersion: '1.0.40'), appVersion: '1.0.42-beta.3').url,
        isNotEmpty,
      );
      rejects(_json(minAppVersion: '1.0.43'), 'app_too_old');
      rejects(_json(minAppVersion: 'yeni'), 'invalid_min_version');
      rejects(_json(minAppVersion: 7), 'invalid_min_version');
    });
  });

  group('repodaki config kaynakları', () {
    for (final (file, env, ref) in [
      ('staging.json', AppEnvironment.staging, _stagingRef),
      ('production.json', AppEnvironment.production, _prodRef),
    ]) {
      test('$file geçerli ve doğru projeyi gösteriyor', () {
        final body = File('../tooling/remote-config/$file').readAsStringSync();
        final endpoint = RemoteServerConfig.parse(
          body,
          environment: env,
          appVersion: '1.0.0',
        );
        expect(endpoint.url, 'https://$ref.supabase.co');
        expect(endpoint.anonKey, startsWith('sb_publishable_'));
      });
    }
  });
}
