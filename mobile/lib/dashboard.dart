import 'package:material_ui/material_ui.dart';

import 'package:provider/provider.dart';

import 'data.dart';
import 'weather.dart';
import 'ui.dart';
import 'scan.dart';
import 'farms.dart';
import 'assistant.dart';
import 'settings.dart';
import 'calendar.dart';
import 'field.dart';
import 'farm_map.dart';
import 'insights.dart';
import 'markets.dart';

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
            if (state.offline ||
                state.pending.isNotEmpty ||
                state.conflicts.isNotEmpty)
              Material(
                color: Theme.of(c).colorScheme.primaryContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    state.offline ? Icons.cloud_off_outlined : Icons.sync,
                  ),
                  title: Text(
                    state.conflicts.isNotEmpty
                        ? c.l.conflict
                        : state.offline
                        ? c.l.offline
                        : c.l.pending(state.pending.length),
                  ),
                  trailing: TextButton(
                    onPressed: state.busy
                        ? null
                        : state.conflicts.isNotEmpty
                        ? () => open(c, const CropCalendar())
                        : state.sync,
                    child: Text(c.l.retry),
                  ),
                ),
              ),
            if (state.saving || (state.busy && state.farms.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SyncLeaf(),
                    wide,
                    Flexible(child: Text(c.l.syncing)),
                  ],
                ),
              ),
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
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: c.l.home,
          ),
          NavigationDestination(
            icon: Icon(Icons.grass_outlined),
            label: c.l.farms,
          ),
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner_rounded),
            label: c.l.scan,
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: c.l.ask,
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: c.l.profile,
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
        ? c.l.morning
        : hour < 17
        ? c.l.afternoon
        : c.l.evening;
    final latest = s.notices.where((n) => n['read'] == false).firstOrNull;
    final farm = s.farm;
    final reminders =
        [...s.pending, ...s.activities]
            .where(
              (a) =>
                  a['farm'] == s.farmId &&
                  a['completed'] != true &&
                  (a['remindAt'] != null ||
                      DateTime.parse(a['date']).isAfter(DateTime.now())) &&
                  a['reminded'] != true,
            )
            .toList()
          ..sort(
            (a, b) => (a['remindAt'] ?? a['date']).compareTo(
              b['remindAt'] ?? b['date'],
            ),
          );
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
                        const AgroMark(size: 28),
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
                      '$greeting, ${name.isEmpty ? c.l.farmer : name}',
                      style: theme.textTheme.headlineMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: c.l.notifications,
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
          if (s.busy && farm == null && s.scans.isEmpty)
            const DashboardSkeleton()
          else ...[
            WeatherCard(() => tab(1)),
            gap,
            FilledButton.icon(
              onPressed: () => tab(2),
              icon: Icon(
                Icons.document_scanner_outlined,
                color: s.dark ? forest : lime,
              ),
              label: Text(c.l.startScan),
            ),
            small,
            Row(
              children: [
                Expanded(
                  child: _Shortcut(
                    Icons.auto_awesome_outlined,
                    c.l.ask,
                    () => tab(3),
                  ),
                ),
                Expanded(
                  child: _Shortcut(
                    Icons.menu_book_outlined,
                    c.l.guide,
                    () => open(c, const Guide()),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final (icon, title, page) in <(IconData, String, Widget)>[
                  (
                    Icons.calendar_month_outlined,
                    c.l.calendar,
                    const CropCalendar(),
                  ),
                  (Icons.query_stats, c.l.analytics, const AnalyticsPage()),
                  (Icons.map_outlined, c.l.farmMap, const FarmMap()),
                  (
                    Icons.water_drop_outlined,
                    c.l.irrigation,
                    const IrrigationPage(),
                  ),
                  (
                    Icons.storefront_outlined,
                    c.l.marketTitle,
                    const MarketsPage(),
                  ),
                ])
                  ActionChip(
                    avatar: Icon(icon, size: 18, color: primary(c)),
                    label: Text(title),
                    onPressed: () => open(c, page),
                  ),
              ],
            ),
            small,
            const Divider(height: 1),
            Section(
              c.l.overview,
              action: farm == null ? c.l.addFarm : c.l.manage,
              onTap: () => tab(1),
            ),
            if (farm == null)
              Empty(Icons.grass, c.l.firstField, c.l.firstHint)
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
                                    c.l.acreCount(farm['acres']),
                                  c.l.cropCount(farm['crops'].length),
                                  c.l.noteCount(
                                    s.activities
                                        .where((a) => a['farm'] == farm['_id'])
                                        .length,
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
                              label: Text(c.crop(crop['name'])),
                              visualDensity: VisualDensity.compact,
                              side: BorderSide.none,
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
                onTap: () => tab(1),
              ),
            if (farm != null) ...[
              small,
              const HealthCard(compact: true),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Mark(Icons.water_drop_outlined),
                title: Text(c.l.irrigation),
                subtitle: Text(waterAdvice(c, s, '')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const IrrigationPage()),
              ),
            ],
            if (reminders.isNotEmpty) ...[
              Section(c.l.reminders),
              for (final task in reminders.take(2))
                ListTile(
                  leading: const Icon(Icons.alarm),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    task['text'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    c.date(task['remindAt'] ?? task['date'], time: true),
                  ),
                  onTap: () => open(c, const CropCalendar()),
                ),
            ],
            if (latest != null) ...[
              Section(c.l.latest),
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
                            c.noticeTitle(latest),
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            c.noticeBody(latest),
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
              c.l.recentScans,
              action: c.l.history,
              onTap: () => open(c, const History()),
            ),
            if (s.scans.isEmpty)
              Empty(Icons.eco_outlined, c.l.emptyChecks, c.l.emptyChecksHint),
            for (final row in s.scans.take(3)) ScanRow(row),
            gap,
            const MarketSummary(),
            if (s.lastSync != null) ...[
              small,
              AnimatedSwitcher(
                duration: motion(c),
                child: Text(
                  '${c.l.lastSync} · ${c.date(s.lastSync, time: true)}',
                  key: ValueKey(s.lastSync),
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ),
            ],
          ],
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
  Widget build(BuildContext c) => TextButton.icon(
    onPressed: action,
    icon: Icon(icon, size: 20),
    label: Text(label, textAlign: TextAlign.center),
  );
}
