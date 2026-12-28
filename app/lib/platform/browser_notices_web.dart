import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('Notification')
extension type _Notice._(JSObject _) implements JSObject {
  external _Notice(String title, _NoticeOptions options);
  external set onclick(JSFunction handler);
  external static String get permission;
  external static JSPromise<JSString> requestPermission();
}

extension type _NoticeOptions._(JSObject _) implements JSObject {
  external factory _NoticeOptions({String body, String tag});
}

@JS('window.focus')
external void _focusWindow();

/// Shows a notice of the browser. Returns false when the person didn't allow it.
bool showBrowserNotice(String title, String text, String key) {
  if (browserNoticePermission != 'granted') return false;
  try {
    // The tag keeps two open pages from showing the same one twice.
    final notice = _Notice(title, _NoticeOptions(body: text, tag: key));
    notice.onclick = ((JSObject _) => _focusWindow()).toJS;
    return true;
  } catch (_) {
    // Chrome on Android has the class, but only lets service workers use it.
    return false;
  }
}

/// "granted", "denied" or "default", as the browser says it.
String get browserNoticePermission => _hasNotices ? _Notice.permission : 'denied';

/// Safari on an iPhone has none until the page is on the home screen.
bool get _hasNotices => globalContext.has('Notification');

/// Shows the browser's question. It only comes after a click.
Future<void> askForBrowserNotices() async {
  if (!_hasNotices) return;
  await _Notice.requestPermission().toDart;
}
