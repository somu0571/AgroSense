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

class _AgroSenseState extends State<AgroSense> with WidgetsBindingObserver {
  final dashboard = GlobalKey<DashboardState>();
  int startTab = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    startTab =
        destination(
          Uri.tryParse(
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
        ) ??
        0;
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation route) async {
    final target = destination(route.uri);
    if (target == null) return false;
    final home = dashboard.currentState;
    if (home != null) {
      Navigator.of(home.context).popUntil((route) => route.isFirst);
      home.tab(target);
    } else {
      setState(() => startTab = target);
    }
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool splash = true;
  @override
  Widget build(BuildContext c) {
    final (stage, language, dark, loading) = c
        .select<FarmState, (String, String, bool, bool)>(
          (s) => (
            s.user == null
                ? 'auth'
                : s.user!['onboarded'] == true
                ? 'home'
                : 'setup',
            s.language,
            s.dark,
            s.loading,
          ),
        );
    return MaterialApp(
      key: ValueKey(stage),
      initialRoute: '/',
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      locale: Locale(language == 'Hindi' ? 'hi' : 'en'),
      title: 'AgroSense AI',
      debugShowCheckedModeBanner: false,
      theme: palette(Brightness.light),
      darkTheme: palette(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 230),
        child: splash || loading
            ? AgroSplash(
                onDone: () {
                  if (mounted && splash) setState(() => splash = false);
                },
              )
            : switch (stage) {
                'auth' => const AuthPage(),
                'setup' => const Welcome(),
                _ => Dashboard(key: dashboard, initialTab: startTab),
              },
      ),
    );
  }
}

int? destination(Uri? link) {
  if (link == null ||
      link.scheme != 'agrosense' ||
      link.host != 'app' ||
      link.pathSegments.length != 1) {
    return null;
  }
  return switch (link.pathSegments.single) {
    'home' => 0,
    'detect' => 1,
    'history' => 2,
    'insights' => 3,
    'profile' => 4,
    'assistant' || 'chat' => 5,
    'marketplace' => 6,
    'maps' => 7,
    _ => null,
  };
}
