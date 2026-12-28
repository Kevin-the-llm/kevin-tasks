import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/app.dart';

/// Without it a screen reader finds an empty page, with a button to turn it on. It
/// is held while the page is open. The QA test has to let go of it.
SemanticsHandle? webSemantics;

/// Another Kevin app can start this without a screen, to ask for the login.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) webSemantics = SemanticsBinding.instance.ensureSemantics();
  final signIn = await KevinSignIn.start(signInSettings);
  runApp(KevinApp(signIn: signIn));
}
