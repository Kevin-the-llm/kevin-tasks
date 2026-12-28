import '../data/sealed_box.dart';
import 'channel.dart';

/// Android's SealedBox. SealedBox.kt seals the texts with a key from the Android
/// Keystore.
class AndroidSealedBox implements SealedBox {
  const AndroidSealedBox();

  @override
  Future<String?> read(String name) =>
      platformChannel.invokeMethod<String>('readSealed', {'name': name});

  @override
  Future<void> write(String name, String? text) =>
      platformChannel.invokeMethod<void>('writeSealed', {'name': name, 'text': text});

  @override
  Future<void> clear() => platformChannel.invokeMethod<void>('clearSealed');
}
