// The browser's side of link_opener.dart.
import 'dart:js_interop';

@JS('window.open')
external JSAny? _openWindow(String address, String target, String features);

Future<bool> openInBrowser(Uri address) async {
  // The site can't reach this page then, or learn its address. The browser never
  // says whether the tab opened.
  _openWindow(address.toString(), '_blank', 'noopener,noreferrer');
  return true;
}
