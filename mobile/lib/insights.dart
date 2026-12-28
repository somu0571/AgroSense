import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

import 'calendar.dart';
import 'field.dart';
import 'scan.dart';

List<Json> accepted(FarmState s, String crop) =>
    s.scans
        .where(
          (a) =>
              s.farmId != null &&
              a['farm'] == s.farmId &&
              a['cropId'] != null &&
              (crop.isEmpty || a['cropId'] == crop) &&
              a['status'] == 'supported' &&
              a['label'] != null,
        )
        .toList()
      ..sort((a, b) => b['createdAt'].compareTo(a['createdAt']));
List<Json> records(FarmState s, String crop) =>
    s.activities
        .where(
          (a) => a['farm'] == s.farmId && (crop.isEmpty || a['cropId'] == crop),
        )
        .toList()
      ..sort((a, b) => b['date'].compareTo(a['date']));
Json? plantFor(FarmState s, String crop) =>
    FarmState.rows(s.farm?['crops']).where((v) => v['_id'] == crop).firstOrNull;
int? healthScore(List<Json> recent, DateTime at) {
  final rows = recent
      .where((r) {
        final stamp = local(r['createdAt']);
        return !stamp.isAfter(at) &&
            stamp.isAfter(at.subtract(const Duration(days: 30)));
      })
      .take(5)
      .toList();
  if (rows.length < 3 ||
      rows.map((r) => dayKey(local(r['createdAt']))).toSet().length < 2) {
    return null;
  }
  return (100 *
          rows.where((r) => r['label'].endsWith('healthy')).length /
          rows.length)
      .round();
}

List<(DateTime, int)> healthTrend(List<Json> rows) {
  final points = <(DateTime, int)>[];
  for (var i = 0; i < rows.length; i++) {
    final day = local(rows[i]['createdAt']);
    if (points.isNotEmpty && DateUtils.isSameDay(points.last.$1, day)) continue;
    final value = healthScore(
      rows.sublist(i, (i + 5).clamp(0, rows.length)),
      day,
    );
    if (value != null) points.add((day, value));
  }
  return points;
}

class HealthCard extends StatelessWidget {
  final String crop;
  final bool compact;
  const HealthCard({this.crop = '', this.compact = false, super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final scans = accepted(s, crop);
    final now = DateTime.now();
    final current = healthScore(scans, now);
    final sample = scans
        .where(
          (r) =>
              local(r['createdAt'])
                  .isAfter(now.subtract(const Duration(days: 30))),
        )
        .take(5);
    final checks = records(s, crop).where((r) => r['completed'] == true);
    final latest = checks.where((r) => r['kind'] == 'inspection').firstOrNull;
    final water = checks.where((r) => r['kind'] == 'irrigation').firstOrNull;
    final prev = current == null
        ? null
        : healthScore(scans.skip(1).toList(), DateTime.now());
    final color = current == null
        ? primary(c)
        : current >= 80
        ? fresh
        : current >= 50
        ? const Color(0xffce8522)
        : Theme.of(c).colorScheme.error;
    return Sheet(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (current != null)
                TweenAnimationBuilder<double>(
                  duration: motion(c, 620),
                  tween: Tween(begin: 0, end: current.toDouble()),
                  builder: (c, v, _) => SizedBox.square(
                    dimension: 76,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: v / 100,
                          color: color,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                          backgroundColor: Theme.of(c)
                              .colorScheme
                              .surfaceContainerHighest,
                        ),
                        Center(
                          child: Text(
                            '${v.round()}',
                            style: Theme.of(c).textTheme.headlineSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                const Mark(Icons.monitor_heart_outlined),
              wide,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.l.health, style: Theme.of(c).textTheme.titleMedium),
                    small,
                    Text(
                      current == null
                          ? c.l.noHealth
                          : prev == null || prev == current
                          ? c.l.steady
                          : prev < current
                          ? c.l.rise
                          : c.l.fall,
                    ),
                  ],
                ),
              ),
              if (compact) const Icon(Icons.chevron_right),
            ],
          ),
          if (!compact) ...[
            gap,
            Text(c.l.healthRule, style: TextStyle(color: muted(c))),
            small,
            if (current != null)
              Text(
                '${c.l.healthy} · ${sample.where((r) => r['label'].endsWith('healthy')).length} / ${sample.length}',
              ),
            if (latest != null)
              Text('${c.l.inspection} · ${c.date(latest['date'])}'),
            if (water != null)
              Text('${c.l.irrigation} · ${c.date(water['date'])}'),
            if (current == null) Text(c.l.steady),
          ],
        ],
      ),
      onTap: compact ? () => open(c, const AnalyticsPage()) : null,
    );
  }
}

({double mean, double low, double high})? yieldRange(
  List<Json> entries,
  num? acres,
) {
  if (acres == null || acres <= 0) return null;
  final rows = entries
      .where(
        (r) =>
            r['kind'] == 'harvest' &&
            r['completed'] == true &&
            r['kg'] != null &&
            (r['area'] ?? 0) > 0,
      )
      .toList();
  if (rows.map((r) => dayKey(local(r['date']))).toSet().length < 2) return null;
  final values =
      rows.map((r) => (r['kg'] as num) / (r['area'] as num) * acres).toList()
        ..sort();
  return (
    mean: values.reduce((a, b) => a + b) / values.length,
    low: values.first,
    high: values.last,
  );
}

class AnalyticsPage extends StatefulWidget {
  final bool embedded;
  const AnalyticsPage({super.key, this.embedded = false});
  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  String crop = '';
  int range = 30;
  DateTimeRange? dates;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final today = DateUtils.dateOnly(DateTime.now());
    final from = range == 0
        ? dates!.start
        : range > 30
        ? DateUtils.addMonthsToMonthDate(today, -(range ~/ 30))
        : today.subtract(Duration(days: range - 1));
    final start = range > 30
        ? DateTime(
            from.year,
            from.month,
            today.day.clamp(1, DateUtils.getDaysInMonth(from.year, from.month)),
          )
        : from;
    final end = (range == 0 ? dates!.end : today).add(const Duration(days: 1));
    bool inside(DateTime date) => !date.isBefore(start) && date.isBefore(end);
    final scans = accepted(s, crop);
    final rows = records(
      s,
      crop,
    ).where((a) => inside(local(a['date']))).toList();
    final trend = healthTrend(scans).where((r) => inside(r.$1)).toList();
    final diagnoses = <String, int>{};
    final days = <String, int>{};
    for (final row in scans.where((a) => inside(local(a['createdAt'])))) {
      final label = row['label'];
      diagnoses[label] = (diagnoses[label] ?? 0) + 1;
      final day = dayKey(local(row['createdAt']));
      days[day] = (days[day] ?? 0) + 1;
    }
    final harvests = rows
        .where(
          (r) =>
              r['kind'] == 'harvest' &&
              r['completed'] == true &&
              r['kg'] != null,
        )
        .toList();
    final estimate = yieldRange(harvests, plantFor(s, crop)?['area']);
    final stage = plantFor(s, crop)?['stage'];
    final counts = <String, int>{};
    for (final item in s.scans) {
      final String? label = item['label'];
      if (label == null) continue;
      final name = c.crop(cropOf(label));
      counts[name] = (counts[name] ?? 0) + 1;
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.embedded ? c.l.insights : c.l.analytics),
        actions: [
          IconButton(
            tooltip: c.l.refresh,
            onPressed: s.busy ? null : s.sync,
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (widget.embedded) ...[
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      c.l.cropBreakdown,
                      style: Theme.of(c).textTheme.titleLarge,
                    ),
                    gap,
                    if (counts.isEmpty)
                      Text(c.l.emptyChecksHint)
                    else
                      Bars([for (final e in counts.entries) (e.key, e.value)]),
                    if (s.scans.any((i) => i['label'] == null))
                      Text(
                        '${c.l.unresolved} · ${s.scans.where((i) => i['label'] == null).length}',
                        style: TextStyle(color: muted(c)),
                      ),
                  ],
                ),
              ),
              Section(c.l.overview),
            ],
            FieldSelector(crop, (v) => setState(() => crop = v)),
            if (s.busy)
              const DashboardSkeleton()
            else if (s.farm != null) ...[
              HealthCard(crop: crop),
              small,
              if (stage != null) Text('${c.l.stage} · ${fieldLabel(c, stage)}'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.water_drop_outlined),
                title: Text(waterAdvice(c, s, crop)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, IrrigationPage(initial: crop)),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in {
                    7: c.l.rangeWeek,
                    30: c.l.rangeMonth,
                    90: c.l.rangeQuarter,
                    180: c.l.rangeHalf,
                    0: c.l.rangeCustom,
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: range == entry.key,
                      onSelected: (_) async {
                        if (entry.key == 0) {
                          final v = await showDateRangePicker(
                            context: c,
                            firstDate: DateTime(1900),
                            lastDate: today,
                            initialDateRange: dates,
                          );
                          if (!mounted || v == null) return;
                          dates = v;
                        }
                        setState(() => range = entry.key);
                      },
                    ),
                ],
              ),
              small,
              Text(
                '${c.date(dayKey(start))} – ${c.date(dayKey(end.subtract(const Duration(days: 1))))}',
                style: TextStyle(color: muted(c)),
              ),
              Section(c.l.trends),
              Sheet(
                trend.isEmpty
                    ? Text(c.l.noHealth)
                    : Bars([
                        for (final p in trend.take(12).toList().reversed)
                          (c.date(dayKey(p.$1)), p.$2),
                      ], ceiling: 100),
              ),
              Section(c.l.scanHistory),
              Sheet(
                days.isEmpty
                    ? Text(c.l.emptyScans)
                    : Bars([
                        for (final e in days.entries.take(12).toList().reversed)
                          (c.date(e.key), e.value),
                      ]),
              ),
              Section(c.l.frequency),
              Sheet(
                diagnoses.isEmpty
                    ? Text(c.l.emptyScans)
                    : Bars([
                        for (final e in diagnoses.entries)
                          (
                            '${c.crop(cropOf(e.key))} · ${diseaseName(c, e.key)}',
                            e.value,
                          ),
                      ]),
              ),
              Section(c.l.journal),
              Sheet(
                Bars([
                  for (final kind in kinds)
                    if (rows.any((a) => (a['kind'] ?? 'note') == kind))
                      (
                        fieldLabel(c, kind),
                        rows.where((a) => (a['kind'] ?? 'note') == kind).length,
                      ),
                ]),
              ),
              Section(c.l.harvestLog),
              Sheet(
                Bars([
                  for (final r in harvests)
                    ('${c.date(r['date'])} · ${c.l.kgUnit}', r['kg'] as num),
                ]),
              ),
              Section(c.l.estimate),
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (estimate == null)
                      Text(c.l.noEstimate)
                    else ...[
                      Text(
                        '${estimate.mean.toStringAsFixed(1)} ${c.l.kgUnit}',
                        style: Theme.of(c).textTheme.headlineMedium,
                      ),
                      Text(
                        '${estimate.low.toStringAsFixed(1)} – ${estimate.high.toStringAsFixed(1)} ${c.l.kgUnit}',
                      ),
                    ],
                    small,
                    Text(c.l.estimateRule),
                  ],
                ),
              ),
              gap,
            ],
          ],
        ),
      ),
    );
  }
}

List<Json> watered(FarmState s, String crop) => records(
  s,
  crop,
).where((a) => a['kind'] == 'irrigation' && a['completed'] == true).toList();
Json? outlook(FarmState s) {
  final stamp = s.forecast?['updatedAt'];
  if (stamp == null ||
      s.forecast?['farmId'] != s.farmId ||
      s.offline ||
      s.weatherError != null ||
      DateTime.now().difference(local(stamp)).inMinutes > 180) {
    return null;
  }
  return FarmState.rows(s.forecast?['days']).firstOrNull;
}

String waterAdvice(BuildContext c, FarmState s, String crop) {
  final day = outlook(s);
  if (day == null) return c.l.noCurrent;
  if ((day['rain'] ?? 0) >= 70 || day['storm'] == true) return c.l.rainSoon;
  if ((day['high'] ?? 0) >= 35) return c.l.waterHeat;
  final last = watered(s, crop).firstOrNull;
  if (last != null &&
      DateTime.now().difference(local(last['date'])).inHours < 24) {
    return c.l.waterRecent;
  }
  return c.l.waterNow;
}

class IrrigationPage extends StatefulWidget {
  final String initial;
  const IrrigationPage({super.key, this.initial = ''});
  @override
  State<IrrigationPage> createState() => _IrrigationPageState();
}

class _IrrigationPageState extends State<IrrigationPage> {
  late String crop = widget.initial;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final days = outlook(s);
    final stage = plantFor(s, crop)?['stage'];
    final soil = s.farm?['soil'] ?? '';
    final quickDrain = RegExp(
      'sand|रेत|बलुई',
      caseSensitive: false,
    ).hasMatch(soil);
    final plant = plantFor(s, crop)?['name']?.toString().toLowerCase();
    final moistureSensitive =
        [
          'tomato',
          'potato',
          'bell pepper',
          'capsicum',
          'टमाटर',
          'आलू',
          'शिमला मिर्च',
        ].contains(plant) &&
        ['flowering', 'fruiting'].contains(stage);
    final wateredRows = watered(s, crop);
    final recent =
        wateredRows.isNotEmpty &&
        DateTime.now().difference(local(wateredRows.first['date'])).inHours <
            24;
    final review = DateTime.now().add(
      Duration(
        days:
            recent &&
                days != null &&
                (days['high'] ?? 35) < 35 &&
                !quickDrain &&
                !moistureSensitive &&
                !['seedling', 'flowering'].contains(stage)
            ? 1
            : 0,
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.irrigation),
        actions: [
          IconButton(
            tooltip: c.l.refresh,
            onPressed: s.fetchingWeather ? null : s.weather,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(18),
          children: [
            FieldSelector(crop, (v) => setState(() => crop = v)),
            if (s.farm != null) ...[
              if (s.fetchingWeather)
                const DashboardSkeleton()
              else
                Sheet(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TweenAnimationBuilder<double>(
                        duration: motion(c, 620),
                        tween: Tween(begin: .5, end: 1),
                        builder: (c, v, _) => Transform.scale(
                          scale: v,
                          child: const Icon(
                            Icons.water_drop_rounded,
                            color: Color(0xff388ac2),
                            size: 42,
                          ),
                        ),
                      ),
                      small,
                      Text(
                        waterAdvice(c, s, crop),
                        style: Theme.of(c).textTheme.titleLarge,
                      ),
                      gap,
                      Text(
                        [
                          s.farm!['name'],
                          if ((s.farm!['location'] ?? '').isNotEmpty)
                            s.farm!['location'],
                          if (stage != null) fieldLabel(c, stage),
                          if (soil.isNotEmpty) soil,
                        ].join(' · '),
                      ),
                      if (days != null)
                        Text(
                          [
                            c.date(days['date']),
                            if (days['high'] != null) '${days['high']} °C',
                            if (days['rain'] != null)
                              '${c.l.rain} ${days['rain']}%',
                          ].join(' · '),
                        ),
                      if (days != null)
                        Text(
                          '${c.l.checked} · ${c.date(s.forecast!['updatedAt'], time: true)}',
                        ),
                      gap,
                      Text(
                        '${c.l.reviewWater} · ${c.date(dayKey(review))}',
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      if (['seedling', 'flowering'].contains(stage))
                        Text(c.l.waterStage),
                      small,
                      Text(c.l.waterSoil),
                      if (wateredRows.isNotEmpty)
                        Text(
                          '${c.l.irrigation} · ${c.date(wateredRows.first['date'], time: true)}',
                        ),
                      small,
                      Text(c.l.waterBasis, style: TextStyle(color: muted(c))),
                    ],
                  ),
                ),
              gap,
              FilledButton.icon(
                onPressed: () => editActivity(
                  c,
                  crop: crop,
                  kind: 'irrigation',
                  day: review,
                ),
                icon: const Icon(Icons.add_alarm),
                label: Text(c.l.addTask),
              ),
              Section(c.l.waterHistory),
              if (wateredRows.isEmpty) Text(c.l.noTasks),
              for (final r in wateredRows)
                ListTile(
                  leading: const Mark(Icons.water_drop_outlined),
                  title: Text(r['text']),
                  subtitle: Text(c.date(r['date'], time: true)),
                  onTap: () => editActivity(c, task: r),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
