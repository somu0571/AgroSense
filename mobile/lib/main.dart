import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'data.dart';
import 'dashboard.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ChangeNotifierProvider(
      create: (_) => FarmState()..init(),
      child: const AgroSense(),
    ),
  );
}

class AgroSense extends StatelessWidget {
  const AgroSense({super.key});
  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final stage = state.loading
        ? 'loading'
        : state.user == null
        ? 'auth'
        : state.user!['onboarded'] == true
        ? 'home'
        : 'setup';
    return MaterialApp(
      key: ValueKey(stage),
      title: 'AgroSense AI',
      debugShowCheckedModeBanner: false,
      theme: palette(Brightness.light),
      darkTheme: palette(Brightness.dark),
      themeMode: state.dark ? ThemeMode.dark : ThemeMode.light,
      home: switch (stage) {
        'loading' => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        'auth' => const AuthPage(),
        'setup' => const Welcome(),
        _ => const Dashboard(),
      },
    );
  }
}
