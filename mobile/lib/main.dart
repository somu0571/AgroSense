import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'data.dart';
import 'dashboard.dart';
import 'ui.dart';
import 'l10n/generated/app_localizations.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => FarmState()..init(),
      child: const AgroSense(),
    ),
  );
}

class AgroSense extends StatefulWidget {
  const AgroSense({super.key});
  @override
  State<AgroSense> createState() => _AgroSenseState();
}

class _AgroSenseState extends State<AgroSense> {
  bool splash = true;
  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final stage = state.user == null
        ? 'auth'
        : state.user!['onboarded'] == true
        ? 'home'
        : 'setup';
    return MaterialApp(
      key: ValueKey(stage),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      locale: Locale(state.language == 'Hindi' ? 'hi' : 'en'),
      title: 'AgroSense AI',
      debugShowCheckedModeBanner: false,
      theme: palette(Brightness.light),
      darkTheme: palette(Brightness.dark),
      themeMode: state.dark ? ThemeMode.dark : ThemeMode.light,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 230),
        child: splash || state.loading
            ? AgroSplash(
                onDone: () {
                  if (mounted && splash) setState(() => splash = false);
                },
              )
            : switch (stage) {
                'auth' => const AuthPage(),
                'setup' => const Welcome(),
                _ => const Dashboard(),
              },
      ),
    );
  }
}
