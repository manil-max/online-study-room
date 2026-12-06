import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_build_manifest.dart';

/// WP-970: Supabase adresini ve anahtarını açılışta küçük bir JSON'dan okur.
///
/// Amaç: sunucu taşınırken (ör. Pi'ye self-host ya da Supabase Free'ye geri
/// dönüş) yeni sürüm çıkarmadan istemciyi yeni adrese yönlendirmek.
///
/// ## Nereden okunur
/// Config adresi derleme anında `--dart-define=REMOTE_CONFIG_URL=...` ile
/// verilir; ortam başına ayrı dosya vardır (kaynak:
/// `tooling/remote-config/{staging,production}.json`).
/// * staging (beta): `https://raw.githubusercontent.com/manil-max/online-study-room/main/tooling/remote-config/staging.json`
///   — `main`'e push = yayın.
/// * production (stable): `https://manil-max.github.io/online-study-room/config/production.json`
///   — GitHub Pages; yalnız lider kararıyla `legal-site.yml` yayınlar. Pages'e
///   ileride özel alan adı bağlanırsa github.io adresi oraya 301 ile yönlenir,
///   eski sürümler de çalışmaya devam eder.
/// `REMOTE_CONFIG_URL` boşsa (varsayılan) özellik kapalıdır: gömülü değerler.
///
/// ## Açılış akışı (asla config yüzünden açılmama olmaz)
/// 1. Geçerli önbellek varsa onunla HEMEN açılır; arka planda tazelenir,
///    değişiklik bir sonraki açılışta etkin olur (açılış süresi uzamaz).
/// 2. Önbellek yoksa JSON [fetchTimeout] (2,5 sn) içinde getirilir; geçerliyse
///    kullanılır ve önbelleğe yazılır.
/// 3. Aksi her durumda (ağ yok, zaman aşımı, 404, bozuk JSON, reddedilen
///    değer) derleme anındaki GÖMÜLÜ değerler kullanılır.
///
/// ## Güvenlik
/// * JSON yalnız public değer taşır: URL + anon/publishable anahtar. Gizli
///   anahtar (`sb_secret_`, `service_role`) içeren config REDDEDİLİR.
/// * Config adresi ve Supabase URL'si yalnız `https`.
/// * Supabase host'u yalnız [allowedHostPatterns] listesindeki bir desene
///   uyarsa kabul edilir: `<20 karakterlik ref>.supabase.co` + kendi alan
///   adımız (henüz yok; eklenince BU SABİT LİSTEYE yazılır ve yeni sürümle
///   gelir). Böylece ele geçirilmiş/bozuk bir JSON istemciyi rastgele bir
///   sunucuya yönlendiremez. Not: `*.supabase.co` herkesin açabileceği bir
///   alandır; asıl güven, JSON'un yalnız bizim yazabildiğimiz yerde
///   (repo/Pages) durmasıdır. Liste ikinci savunma hattıdır.
/// * Kanal koruması (WP-227) korunur: JSON'daki `environment` derlemenin
///   ortamıyla aynı olmalı; staging derlemesi production ref'ine, production
///   derlemesi staging ref'ine yönlendirilemez.
/// * Önbellekteki config her okunuşta aynı kurallarla yeniden doğrulanır.
///
/// ## Şema (v1)
/// ```json
/// {
///   "schemaVersion": 1,
///   "environment": "staging" | "production",
///   "supabaseUrl": "https://<ref>.supabase.co",
///   "supabaseAnonKey": "sb_publishable_...",
///   "minAppVersion": "1.0.40"   // isteğe bağlı
/// }
/// ```
/// `minAppVersion` verilmişse bu sürümden ESKİ uygulamalar config'i yok sayar
/// (önbellek/gömülü değerle devam eder). Bilinmeyen alanlar yok sayılır.
class RemoteServerConfig {
  const RemoteServerConfig._();

  static const String configUrl = String.fromEnvironment('REMOTE_CONFIG_URL');

  static const Duration fetchTimeout = Duration(milliseconds: 2500);

  static const int schemaVersion = 1;

  /// JSON'un yönlendirebileceği tek host'lar. Kendi alan adımız eklenecekse
  /// buraya tam host deseni olarak yazılır (ör. `^api\.odakkampi\.com$`).
  static final List<RegExp> allowedHostPatterns = [
    RegExp(r'^[a-z0-9]{20}\.supabase\.co$'),
  ];

  static const int _maxBodyBytes = 16 * 1024;

  static const String _stagingRef = String.fromEnvironment(
    'STAGING_SUPABASE_PROJECT_REF',
  );
  static const String _productionRef = String.fromEnvironment(
    'PRODUCTION_SUPABASE_PROJECT_REF',
  );

  /// `main()` için: derleme değerleriyle yükleyiciyi kurar ve çözer.
  static Future<ServerEndpoint> resolveForBuild({
    required AppBuildManifest manifest,
    required String embeddedUrl,
    required String embeddedAnonKey,
    required SharedPreferences prefs,
  }) {
    final env = manifest.environment;
    final forbiddenRef = switch (env) {
      AppEnvironment.staging => _productionRef,
      AppEnvironment.production => _stagingRef,
      AppEnvironment.local => '',
    };
    return RemoteServerConfigLoader(
      configUrl: configUrl,
      environment: env,
      appVersion: manifest.versionName,
      embedded: ServerEndpoint(
        url: embeddedUrl,
        anonKey: embeddedAnonKey,
        source: ServerConfigSource.embedded,
      ),
      prefs: prefs,
      forbiddenHosts: {
        if (forbiddenRef.trim().isNotEmpty)
          '${forbiddenRef.trim().toLowerCase()}.supabase.co',
      },
    ).load();
  }

  /// JSON gövdesini doğrular. Geçersizse [RemoteConfigRejected] fırlatır.
  static ServerEndpoint parse(
    String body, {
    required AppEnvironment environment,
    required String appVersion,
    Set<String> forbiddenHosts = const {},
    ServerConfigSource source = ServerConfigSource.remote,
  }) {
    if (utf8.encode(body).length > _maxBodyBytes) {
      throw const RemoteConfigRejected('too_large');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const RemoteConfigRejected('malformed_json');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const RemoteConfigRejected('not_an_object');
    }
    if (decoded['schemaVersion'] != schemaVersion) {
      throw const RemoteConfigRejected('schema_version');
    }
    if (decoded['environment'] != environment.name) {
      throw const RemoteConfigRejected('environment_mismatch');
    }
    final url = decoded['supabaseUrl'];
    final key = decoded['supabaseAnonKey'];
    if (url is! String || key is! String || url.isEmpty || key.isEmpty) {
      throw const RemoteConfigRejected('missing_fields');
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https') {
      throw const RemoteConfigRejected('not_https');
    }
    if (uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.path.isEmpty || uri.path == '/')) {
      throw const RemoteConfigRejected('invalid_url_shape');
    }
    final host = uri.host.toLowerCase();
    if (!allowedHostPatterns.any((p) => p.hasMatch(host))) {
      throw const RemoteConfigRejected('host_not_allowed');
    }
    if (forbiddenHosts.contains(host)) {
      throw const RemoteConfigRejected('cross_environment_host');
    }
    if (!AppBuildManifest.isClientSafeKey(key)) {
      throw const RemoteConfigRejected('unsafe_key');
    }
    final minVersion = decoded['minAppVersion'];
    if (minVersion != null) {
      final min = minVersion is String ? _parseVersion(minVersion) : null;
      if (min == null) {
        throw const RemoteConfigRejected('invalid_min_version');
      }
      final current = _parseVersion(appVersion) ?? const [0, 0, 0];
      if (_compare(current, min) < 0) {
        throw const RemoteConfigRejected('app_too_old');
      }
    }
    return ServerEndpoint(
      url: 'https://$host',
      anonKey: key.trim(),
      source: source,
    );
  }

  static List<int>? _parseVersion(String raw) {
    final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(raw.trim());
    if (m == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
  }

  static int _compare(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}

enum ServerConfigSource { remote, cache, embedded }

class ServerEndpoint {
  const ServerEndpoint({
    required this.url,
    required this.anonKey,
    required this.source,
  });

  final String url;
  final String anonKey;
  final ServerConfigSource source;
}

class RemoteConfigRejected implements Exception {
  const RemoteConfigRejected(this.code);

  final String code;

  @override
  String toString() => 'RemoteConfigRejected($code)';
}

/// Akışın kendisi; bağımlılıklar enjekte edilir (birim testleri için).
class RemoteServerConfigLoader {
  RemoteServerConfigLoader({
    required this.configUrl,
    required this.environment,
    required this.appVersion,
    required this.embedded,
    required this.prefs,
    this.client,
    this.forbiddenHosts = const {},
    this.timeout = RemoteServerConfig.fetchTimeout,
  });

  final String configUrl;
  final AppEnvironment environment;
  final String appVersion;
  final ServerEndpoint embedded;
  final SharedPreferences prefs;
  final Set<String> forbiddenHosts;
  final Duration timeout;

  /// Verilmezse her istek için açılıp kapatılan bir istemci kullanılır.
  final http.Client? client;

  /// Arka plan tazelemesi (önbellekten açılınca). Testler bekleyebilsin diye.
  @visibleForTesting
  Future<void>? backgroundRefresh;

  String get cacheKey => 'remote_server_config.v1.${environment.name}';

  Future<ServerEndpoint> load() async {
    final uri = Uri.tryParse(configUrl.trim());
    if (environment == AppEnvironment.local ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty) {
      return embedded;
    }
    final cached = _readCache();
    if (cached != null) {
      final refresh = _fetchAndCache(uri);
      backgroundRefresh = refresh;
      unawaited(refresh);
      _log('cache');
      return cached;
    }
    final fresh = await _fetchAndCache(uri);
    _log(fresh == null ? 'embedded' : 'remote');
    return fresh ?? embedded;
  }

  ServerEndpoint? _readCache() {
    try {
      final body = prefs.getString(cacheKey);
      if (body == null) return null;
      return _parse(body, ServerConfigSource.cache);
    } catch (_) {
      return null;
    }
  }

  /// Hiçbir koşulda fırlatmaz; başarısızlıkta `null`.
  Future<ServerEndpoint?> _fetchAndCache(Uri uri) async {
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient.get(uri).timeout(timeout);
      if (response.statusCode != 200) {
        _log('fetch_http_${response.statusCode}');
        return null;
      }
      final body = response.body;
      final endpoint = _parse(body, ServerConfigSource.remote);
      await prefs.setString(cacheKey, body);
      return endpoint;
    } on RemoteConfigRejected catch (e) {
      _log('rejected_${e.code}');
      return null;
    } catch (e) {
      _log('fetch_failed_${e.runtimeType}');
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  ServerEndpoint _parse(String body, ServerConfigSource source) =>
      RemoteServerConfig.parse(
        body,
        environment: environment,
        appVersion: appVersion,
        forbiddenHosts: forbiddenHosts,
        source: source,
      );

  void _log(String event) => debugPrint('[remote-server-config] $event');
}
