import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';

const appTitle = 'Kevin Tasks';

/// What the sign-in has to know about this app. Kevin's server lists the
/// address of this app's own server under the name in serviceName.
const signInSettings = SignInSettings(appName: appTitle, serviceName: 'tasks');

/// The whole app: its theme, light and dark, and its first screen.
class KevinApp extends StatelessWidget {
  const KevinApp({super.key, required this.signIn});

  final KevinSignIn signIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      theme: _themeFor(Brightness.light),
      darkTheme: _themeFor(Brightness.dark),
      home: SignInGate(
        signIn: signIn,
        buildApp: (context, session) => HomeScreen(title: appTitle, signIn: signIn),
        buildDemo: (context) => HomeScreen(title: appTitle, signIn: signIn),
      ),
    );
  }

  ThemeData _themeFor(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF1D6B58),
        brightness: brightness,
      ),
      fontFamily: 'Nunito',
    );
  }
}
