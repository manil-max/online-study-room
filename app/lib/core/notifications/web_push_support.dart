/// WP-949: tarayici Web Push destekliyor mu? Web disinda hep `false`.
///
/// iPhone'da Safari, Push API'yi YALNIZ "Ana Ekrana Ekle" ile acilmis
/// uygulamaya verir (iOS 16.4+); tarayici sekmesinde `PushManager` yoktur.
/// Bu yuzden ayni cihazda sonuc, uygulamanin nasil acildigina gore degisir.
library;

export 'web_push_support_stub.dart'
    if (dart.library.js_interop) 'web_push_support_web.dart';
