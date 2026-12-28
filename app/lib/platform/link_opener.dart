// Opens a link of a task: in the phone's browser (LinkOpener.kt), or in a new
// tab of the website.
import 'link_opener_android.dart' if (dart.library.js_interop) 'link_opener_web.dart' as platform;

/// Opens [address] outside the app. False when nothing could open it. Tests put a
/// fake here.
Future<bool> Function(Uri address) openInBrowser = platform.openInBrowser;

/// The address of a link that may be opened, or null. Another kind of address
/// could start any app on the phone, or run a script in the page.
Uri? readWebAddress(String text) {
  final address = Uri.tryParse(text);
  if (address == null || address.host.isEmpty) return null;
  return address.isScheme('https') || address.isScheme('http') ? address : null;
}
