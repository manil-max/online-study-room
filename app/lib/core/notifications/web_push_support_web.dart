import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// WP-949: `navigator.serviceWorker`, `PushManager` ve `Notification` uclusu
/// varsa tarayici Web Push alabilir. Biri eksikse (iPhone Safari sekmesi,
/// gizli pencere, eski tarayici) push fail-closed kapali kalir.
bool webPushAvailable() {
  try {
    final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
    return navigator != null &&
        navigator.has('serviceWorker') &&
        globalContext.has('PushManager') &&
        globalContext.has('Notification');
  } catch (_) {
    return false;
  }
}
