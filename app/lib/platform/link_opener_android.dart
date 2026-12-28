// Android's side of link_opener.dart.
import 'package:flutter/services.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevintasks/links');

Future<bool> openInBrowser(Uri address) async {
  final wasOpened = await _channel.invokeMethod<bool>('open', address.toString());
  return wasOpened ?? false;
}
