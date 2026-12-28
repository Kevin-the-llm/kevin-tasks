import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_log.dart';
import 'data/sealed_box.dart';
import 'data/tasks_cache.dart';
import 'platform/android_sealed_box.dart';
import 'platform/channel.dart';
import 'ui/app.dart';

/// Without it a screen reader finds an empty page, with a button to turn it on. It
/// is held while the page is open. The QA test has to let go of it.
SemanticsHandle? webSemantics;

/// Another Kevin app can start this without a screen, to ask for the login.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) webSemantics = SemanticsBinding.instance.ensureSemantics();
  // The website keeps things only as long as its page is open.
  final box = onAndroid ? const AndroidSealedBox() : MemorySealedBox();
  await AppLog.instance.keepIn(box);
  logEvent('started');
  final cache = TasksCache(box);
  final signIn = await KevinSignIn.start(makeSignInSettings(cache));
  runApp(KevinApp(signIn: signIn, cache: cache));
}
