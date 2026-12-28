// Android's side of link_opener.dart.
import 'channel.dart';

Future<bool> openInBrowser(Uri address) async {
  final wasOpened = await platformChannel.invokeMethod<bool>('openLink', {
    'address': address.toString(),
  });
  return wasOpened ?? false;
}
