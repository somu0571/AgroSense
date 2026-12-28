import 'package:flutter/services.dart';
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
import 'farm_map.dart';
import 'insights.dart';
import 'markets.dart';
import 'shop.dart';
import 'media.dart';

class Dashboard extends StatefulWidget {
  final int initialTab;
  const Dashboard({super.key, this.initialTab = 0});
  @override
  State<Dashboard> createState() => DashboardState();
}

class DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  late int index = widget.initialTab == 7 ? 0 : widget.initialTab;
  late final visited = <int>{index};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialTab == 7) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) tab(7);
      });
    }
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

  Future<void> more() async {
    final c = context;
    final target = await showModalBottomSheet<int>(
      context: c,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (id, icon, title) in [
                (7, Icons.map_outlined, c.l.farmMap),
                (2, Icons.history, c.l.history),
                (3, Icons.insights_outlined, c.l.insights),
                (4, Icons.person_outline, c.l.profile),
                (8, Icons.storefront_outlined, c.l.marketTitle),
              ])
                ListTile(
                  leading: Mark(icon, size: 36),
                  title: Text(title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(c, id),
                ),
            ],
          ),
        ),
      ),
    );
    if (target != null && mounted) tab(target);
  }

  void tab(int value) {
    if (value == 7 || value == 8) {
      open(context, value == 7 ? const FarmMap() : const MarketsPage());
      return;
    }
    if (index == value) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      index = value;
      visited.add(value);
    });
  }

  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    if (state.user == null) return const SizedBox.shrink();
    final pages = [
      Home(tab),
      Scanner(onHistory: () => tab(2)),
      History(onDetect: () => tab(1)),
      const AnalyticsPage(embedded: true),
      const Settings(),
      const Assistant(),
      const Shop(),
    ];
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && index != 0) tab(0);
      },
      child: Scaffold(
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
                  IndexedStack(
                    index: index,
                    sizing: StackFit.expand,
                    children: [
                      for (int i = 0; i < pages.length; i++)
                        TickerMode(
                          enabled: index == i,
                          child: ExcludeFocus(
                            excluding: index != i,
                            child: AnimatedSlide(
                              offset: index == i
                                  ? Offset.zero
                                  : const Offset(0, .025),
                              curve: Curves.easeOut,
                              duration: motion(c, 240),
                              child: AnimatedOpacity(
                                opacity: index == i ? 1 : 0,
                                duration: motion(c, 200),
                                child: visited.contains(i)
                                    ? pages[i]
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: MediaQuery.viewInsetsOf(c).bottom > 0
            ? null
            : NavigationBar(
                selectedIndex: switch (index) {
                  5 => 2,
                  6 => 3,
                  0 || 1 => index,
                  _ => 4,
                },
                onDestinationSelected: (i) =>
                    i == 4 ? more() : tab([0, 1, 5, 6][i]),
                destinations: [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: c.l.home,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.center_focus_weak_rounded),
                    selectedIcon: const Icon(Icons.center_focus_strong_rounded),
                    label: c.l.detect,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.auto_awesome_outlined),
                    selectedIcon: const Icon(Icons.auto_awesome),
                    label: c.tr('AI Chat', 'चैट'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.storefront_outlined),
                    selectedIcon: const Icon(Icons.storefront),
                    label: c.tr('Shop', 'बाज़ार'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.grid_view_outlined),
                    selectedIcon: const Icon(Icons.grid_view_rounded),
                    label: c.tr('More', 'और'),
                  ),
                ],
              ),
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
    void farms() => open(
      c,
      Scaffold(
        appBar: AppBar(title: Text(c.l.farms)),
        body: const SafeArea(child: Frame(Farms())),
      ),
    );
    void ask() => tab(5);
    final healthy = s.scans
        .where((a) => a['label']?.endsWith('healthy') == true)
        .length;
    final last = s.scans.firstOrNull;
    final recentCrops = <String, Json>{};
    for (final scan in s.scans) {
      final String? crop = scan['label'] == null ? null : cropOf(scan['label']);
      if (crop != null) recentCrops.putIfAbsent(crop, () => scan);
      if (recentCrops.length == 3) break;
    }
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
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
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
                        Flexible(
                          child: Text(
                            'AgroSense AI',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: primary(c),
                              letterSpacing: .35,
                            ),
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
                  label: Text(s.unread.toString()),
                  backgroundColor: lime,
                  textColor: forest,
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              ),
              IconButton(
                tooltip: c.l.profile,
                onPressed: () => tab(4),
                icon: ProfilePhoto(s.user!, size: 38),
              ),
            ],
          ),
          gap,
          if (s.busy && farm == null && s.scans.isEmpty)
            const DashboardSkeleton()
          else ...[
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 34),
                  child: WeatherCard(farms),
                ),
                Positioned(
                  bottom: 4,
                  right: 14,
                  child: FloatingActionButton.extended(
                    elevation: 2,
                    backgroundColor: lime,
                    foregroundColor: const Color(0xff102f1b),
                    onPressed: () => tab(1),
                    icon: const Icon(Icons.document_scanner_rounded),
                    label: Text(
                      c.l.startScan,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
            gap,
            Sheet(
              Row(
                children: [
                  Expanded(child: Stat(s.scans.length, c.l.scanCount)),
                  const SizedBox(height: 34, child: VerticalDivider(width: 25)),
                  Expanded(child: Stat(healthy, c.l.healthyCount)),
                  const SizedBox(height: 34, child: VerticalDivider(width: 25)),
                  Expanded(child: Stat(reminders.length, c.l.reminder)),
                ],
              ),
              onTap: () => tab(3),
            ),
            Section(c.l.shortcuts, action: c.l.insights, onTap: () => tab(3)),
            LayoutBuilder(
              builder: (c, box) {
                final width = (box.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (icon, title, action)
                        in <(IconData, String, VoidCallback)>[
                          (Icons.grass_rounded, c.l.farms, farms),
                          (Icons.auto_awesome_rounded, c.l.ask, ask),
                          (
                            Icons.calendar_month_rounded,
                            c.l.calendar,
                            () => open(c, const CropCalendar()),
                          ),
                          (
                            Icons.menu_book_rounded,
                            c.l.guide,
                            () => open(c, const Guide()),
                          ),
                          (
                            Icons.storefront_outlined,
                            sectionName(c, 'all'),
                            () => tab(6),
                          ),
                          (
                            Icons.near_me_outlined,
                            c.tr('Nearby services', 'आस-पास सेवाएँ'),
                            () => open(c, const FarmMap(nearby: true)),
                          ),
                        ])
                      SizedBox(
                        width: width,
                        child: _Shortcut(icon, title, action),
                      ),
                  ],
                );
              },
            ),
            Section(
              c.l.recentScans,
              action: c.l.scanHistory,
              onTap: () => tab(2),
            ),
            if (s.scans.isEmpty)
              Empty(Icons.eco_outlined, c.l.emptyChecks, c.l.emptyChecksHint)
            else ...[
              if (recentCrops.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final e in recentCrops.entries)
                      ActionChip(
                        avatar: Icon(
                          Icons.spa_outlined,
                          color: primary(c),
                          size: 17,
                        ),
                        label: Text(c.crop(e.key)),
                        onPressed: () => open(c, ResultPage(e.value)),
                      ),
                  ],
                ),
              for (final row in s.scans.take(3)) ScanRow(row),
            ],
            if (s.api.token != null) Highlights(key: ValueKey(s.lastSync)),
            Section(c.l.tip),
            Sheet(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline_rounded, color: primary(c)),
                  wide,
                  Expanded(
                    child: Text(
                      last == null
                          ? c.l.photoTips
                          : last['label'] == null
                          ? guidance(c, last)
                          : last['label'].endsWith('healthy')
                          ? c.l.healthyNote
                          : c.l.noticeScanBody,
                    ),
                  ),
                  if (last != null)
                    const Icon(Icons.arrow_outward_rounded, size: 18),
                ],
              ),
              color: theme.colorScheme.primaryContainer,
              onTap: last == null ? null : () => open(c, ResultPage(last)),
            ),
            Section(
              c.l.overview,
              action: farm == null ? c.l.addFarm : c.l.manage,
              onTap: farms,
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
                onTap: farms,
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
            gap,
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.map_outlined),
                  label: Text(c.l.farmMap),
                  onPressed: () => open(c, const FarmMap()),
                ),
                ActionChip(
                  avatar: const Icon(Icons.water_drop_outlined),
                  label: Text(c.l.irrigation),
                  onPressed: () => open(c, const IrrigationPage()),
                ),
                ActionChip(
                  avatar: const Icon(Icons.storefront_outlined),
                  label: Text(c.l.marketTitle),
                  onPressed: () => open(c, const MarketsPage()),
                ),
              ],
            ),
            small,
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
  Widget build(BuildContext c) => Sheet(
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Mark(icon, size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: Theme.of(c).textTheme.labelLarge!
                  .copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
    padding: 12,
    onTap: action,
  );
}
