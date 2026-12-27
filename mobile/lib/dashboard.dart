import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';
import 'scan.dart';
import 'farms.dart';
import 'assistant.dart';
import 'settings.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  int index = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) context.read<FarmState>().sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void tab(int value) => setState(() => index = value);
  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    if (state.user == null) return const SizedBox.shrink();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (state.offline || state.pending.isNotEmpty)
              Material(
                color: Theme.of(c).colorScheme.primaryContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    state.offline ? Icons.cloud_off_outlined : Icons.sync,
                  ),
                  title: Text(
                    state.offline
                        ? 'Offline · showing saved data'
                        : '${state.pending.length} activity notes pending',
                  ),
                  trailing: TextButton(
                    onPressed: state.busy ? null : state.sync,
                    child: const Text('Retry'),
                  ),
                ),
              ),
            if (state.busy)
              const LinearProgressIndicator(minHeight: 2, color: fresh),
            Expanded(
              child: Frame(
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 230),
                  child: KeyedSubtree(
                    key: ValueKey(index),
                    child: [
                      Home(tab),
                      const Farms(),
                      const Scanner(),
                      const Assistant(),
                      const Settings(),
                    ][index],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: tab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.grass_outlined),
            label: 'Farms',
          ),
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner_rounded),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'Ask AI',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class Home extends StatelessWidget {
  final ValueChanged<int> tab;
  const Home(this.tab, {super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final theme = Theme.of(c);
    final name = (s.user?['name'] as String? ?? '').trim().split(' ').first;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Morning'
        : hour < 17
        ? 'Afternoon'
        : 'Evening';
    final latest = s.notices.where((n) => n['read'] == false).firstOrNull;
    final farm = s.farm;
    return RefreshIndicator(
      onRefresh: s.sync,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.eco_rounded, size: 18, color: primary(c)),
                        const SizedBox(width: 5),
                        Text(
                          'AgroSense AI',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: primary(c),
                            letterSpacing: .35,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '$greeting, ${name.isEmpty ? 'Farmer' : name}',
                      style: theme.textTheme.headlineMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Notifications',
                onPressed: () => open(c, const Inbox()),
                icon: Badge(
                  isLabelVisible: s.unread > 0,
                  backgroundColor: fresh,
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              ),
            ],
          ),
          gap,
          WeatherCard(() => tab(1)),
          gap,
          Sheet(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: lime,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      padding: const EdgeInsets.all(13),
                      child: const Icon(
                        Icons.filter_center_focus_rounded,
                        color: forest,
                        size: 27,
                      ),
                    ),
                    wide,
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Check a leaf',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: -.6,
                            ),
                          ),
                          Text(
                            'Look for signs of disease',
                            style: TextStyle(
                              color: Color(0xffbee6c6),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                gap,
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: forest,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: () => tab(2),
                  label: const Text('Start a scan'),
                ),
              ],
            ),
            color: forest,
          ),
          gap,
          Row(
            children: [
              Expanded(
                child: _Shortcut(
                  Icons.auto_awesome_rounded,
                  'Ask AI',
                  () => tab(3),
                ),
              ),
              wide,
              Expanded(
                child: _Shortcut(
                  Icons.menu_book_outlined,
                  'Disease guide',
                  () => open(c, const Guide()),
                ),
              ),
            ],
          ),
          Section(
            'Farm overview',
            action: farm == null ? 'Add farm' : 'Manage',
            onTap: () => tab(1),
          ),
          if (farm == null)
            const Empty(
              Icons.grass,
              'Your field starts here',
              'Add a farm to track crops and local weather.',
            )
          else
            Sheet(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Mark(Icons.cottage_outlined),
                      wide,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              farm['name'],
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              [
                                if (farm['acres'] != null)
                                  counted(farm['acres'], 'acre'),
                                counted(farm['crops'].length, 'crop'),
                                counted(
                                  s.activities
                                      .where((a) => a['farm'] == farm['_id'])
                                      .length,
                                  'recent note',
                                ),
                              ].join('  ·  '),
                              style: TextStyle(color: muted(c)),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  if ((farm['crops'] as List).isNotEmpty) ...[
                    small,
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final crop in farm['crops'].take(5))
                          Chip(
                            label: Text(crop['name']),
                            visualDensity: VisualDensity.compact,
                            side: BorderSide.none,
                            backgroundColor: theme.colorScheme.primaryContainer,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
              onTap: () => tab(1),
            ),
          if (latest != null) ...[
            const Section('Latest update'),
            Sheet(
              Row(
                children: [
                  const Mark(Icons.notifications_outlined),
                  wide,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          latest['title'],
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          latest['body'],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              onTap: () => open(c, const Inbox()),
            ),
          ],
          Section(
            'Recent leaf checks',
            action: 'History',
            onTap: () => open(c, const History()),
          ),
          if (s.scans.isEmpty)
            const Empty(
              Icons.eco_outlined,
              'No leaf checks yet',
              'Scan a leaf to see a possible match here.',
            ),
          for (final row in s.scans.take(3)) ScanRow(row),
        ],
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback action;
  const _Shortcut(this.icon, this.label, this.action);
  @override
  Widget build(BuildContext c) => Sheet(
    Row(
      children: [
        Icon(icon, color: primary(c), size: 22),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ),
      ],
    ),
    padding: 14,
    onTap: action,
  );
}

(String, IconData) conditions(int? code) => switch (code ?? -1) {
  0 => ('Clear', Icons.wb_sunny_outlined),
  1 || 2 => ('Partly cloudy', Icons.wb_cloudy_outlined),
  3 => ('Overcast', Icons.cloud_outlined),
  45 || 48 => ('Fog', Icons.foggy),
  >= 51 && <= 57 => ('Drizzle', Icons.grain),
  >= 61 && <= 67 || >= 80 && <= 82 => ('Rain', Icons.water_drop_outlined),
  >= 71 && <= 77 || 85 || 86 => ('Snow', Icons.ac_unit),
  >= 95 => ('Storms', Icons.thunderstorm_outlined),
  _ => ('Unavailable', Icons.cloud_off_outlined),
};
String unit(dynamic value, String suffix) =>
    value == null ? '—' : '${(value as num).round()}$suffix';

class WeatherCard extends StatelessWidget {
  final VoidCallback farms;
  const WeatherCard(this.farms, {super.key});
  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final w = state.forecast;
    final noTown = (state.farm?['location'] ?? '').isEmpty;
    if (w == null) {
      return FarmArt(
        height: 168,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              noTown ? 'Local weather' : 'Farm forecast',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            small,
            Text(
              noTown
                  ? 'Add a town to see your forecast.'
                  : state.busy
                  ? 'Getting the latest forecast…'
                  : state.weatherError ?? 'Forecast unavailable.',
            ),
            small,
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white60),
                minimumSize: const Size(40, 38),
              ),
              onPressed: noTown ? farms : state.weather,
              child: Text(noTown ? 'Set location' : 'Refresh'),
            ),
          ],
        ),
      );
    }
    final (name, icon) = conditions(w['code']);
    return GestureDetector(
      onTap: () => open(c, const WeatherPage()),
      child: FarmArt(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 16),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    w['place'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.arrow_outward),
              ],
            ),
            Row(
              children: [
                Text(
                  unit(w['temperature'], '°'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 52,
                    letterSpacing: -2,
                  ),
                ),
                wide,
                Icon(icon, size: 31),
              ],
            ),
            Text(
              '$name · ${unit(w['days'][0]['rain'], '%')} rain today',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            small,
            Text(
              '${state.offline || state.weatherError != null ? 'Saved · ' : ''}${w['time'].replaceFirst('T', ' ')} · Open-Meteo',
              style: const TextStyle(fontSize: 11),
            ),
            if (w['alerts'].isNotEmpty)
              Text(
                w['alerts'].join(' · '),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: lime,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class WeatherPage extends StatelessWidget {
  const WeatherPage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final w = s.forecast;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Farm weather'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: s.weather,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: w == null
          ? const Center(child: Text('No saved forecast'))
          : Frame(
              ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(w['place'], style: Theme.of(c).textTheme.headlineMedium),
                  small,
                  Text(
                    'Open-Meteo · ${w['time'].replaceFirst('T', ' ')} local time',
                  ),
                  if (s.weatherError != null || s.offline)
                    const Text('Saved forecast. Live updates unavailable.'),
                  gap,
                  Sheet(
                    Column(
                      children: [
                        for (final (name, value) in [
                          ('Temperature', unit(w['temperature'], '°C')),
                          ('Humidity', unit(w['humidity'], '%')),
                          ('Wind speed', unit(w['wind'], ' km/h')),
                          (
                            'Rain chance today',
                            unit(w['days'][0]['rain'], '%'),
                          ),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                Expanded(child: Text(name)),
                                Text(
                                  value,
                                  style: Theme.of(c).textTheme.titleMedium,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (w['alerts'].isNotEmpty) ...[
                    const Section('Forecast alerts'),
                    Text(w['alerts'].join('\n')),
                    const Text(
                      'Based on forecast thresholds. Check local authorities for official warnings.',
                    ),
                  ],
                  const Section('Five-day outlook'),
                  Sheet(
                    Column(
                      children: [
                        for (final day in w['days'])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                Icon(
                                  conditions(day['code']).$2,
                                  color: primary(c),
                                ),
                                wide,
                                Expanded(
                                  child: Text(
                                    DateFormat('EEE d')
                                        .format(DateTime.parse(day['date'])),
                                  ),
                                ),
                                Text('${unit(day['rain'], '%')} rain'),
                                wide,
                                Text(
                                  '${unit(day['low'], '°')} / ${unit(day['high'], '°')}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
