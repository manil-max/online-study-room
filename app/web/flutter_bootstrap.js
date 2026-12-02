{{flutter_js}}
{{flutter_build_config}}

// WP-949: Flutter'ın (kullanımdan kalkan) service worker'ı KAYDEDİLMEZ.
// Varsayılan şablon `flutter_service_worker.js`yi uygulamanın kapsamına
// kaydeder; bildirim worker'ı (`push/sw.js`) ile aynı siteyi paylaşır ve
// Flutter'ın worker'ı kendini silen bir "temizlik" sürümüdür. Önbellek yok:
// her açılış sunucudaki son sürümü yükler (GitHub Pages zaten önbellekler).
_flutter.loader.load();
