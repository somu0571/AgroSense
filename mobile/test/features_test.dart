import 'dart:convert';

import 'package:agrosense/dashboard.dart';
import 'package:agrosense/data.dart';
import 'package:agrosense/farm_map.dart';
import 'package:agrosense/field.dart';
import 'package:agrosense/insights.dart';
import 'package:agrosense/l10n/generated/app_localizations.dart';
import 'package:agrosense/markets.dart';
import 'package:agrosense/progress.dart';
import 'package:agrosense/scan.dart';
import 'package:agrosense/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Storage extends Cache {
  @override
  Future<void> save(String owner, Json data) async {}
}

FarmState example() {
  final now = DateTime.now().toUtc();
  String daysAgo(int d) => now.subtract(Duration(days: d)).toIso8601String();
  return FarmState(
      cache: _Storage(),
      api: Api(
        MockClient(
          (r) async =>
              http.Response(jsonEncode({'error': 'Maps unavailable.'}), 503),
        ),
      ),
    )
    ..user = {'_id': 'person', 'name': 'Sam', 'favorites': <String>[]}
    ..farms = [
      {
        '_id': 'f',
        'name': 'Green Farm',
        'location': '',
        'soil': 'Loam',
        'acres': 3,
        'crops': [
          {
            'name': 'Potato',
            '_id': 'p',
            'area': 2,
            'stage': 'seedling',
            'harvest': dayKey(now),
          },
        ],
      },
    ]
    ..scans = [
      for (var i = 0; i < 4; i++)
        {
          '_id': 'scan$i',
          'farm': 'f',
          'cropId': 'p',
          'createdAt': daysAgo(i),
          'status': 'supported',
          'label': i == 0 ? 'Potato___Early_blight' : 'Potato___healthy',
          'confidence': .95,
          'modelVersion': 'model',
        },
    ]
    ..activities = [
      for (var i = 1; i <= 2; i++)
        {
          '_id': 'task$i',
          'text': 'record $i',
          'kind': 'harvest',
          'farm': 'f',
          'cropId': 'p',
          'date': daysAgo(i),
          'kg': i * 100,
          'area': 1,
          'completed': true,
        },
    ]
    ..market = {
      'source': 'AGMARKNET',
      'cached': true,
      'prices': [
        {
          'state': 'Odisha',
          'district': 'Puri',
          'market': 'Town',
          'commodity': 'Potato',
          'min': 10,
          'max': 30,
          'modal': 20,
          'day': '2025-12-01',
          'checked': daysAgo(1),
        },
      ],
    };
}

Future<void> screen(
  WidgetTester t,
  FarmState s,
  Widget page, {
  String locale = 'en',
  double width = 360,
}) async {
  t.view.physicalSize = Size(width, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        theme: palette(locale == 'hi' ? Brightness.dark : Brightness.light),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        locale: Locale(locale),
        home: page,
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test(
    'health excludes rejected and unlinked records, requires dates and expires',
    () {
      final s = example();
      addTearDown(s.dispose);
      final now = DateTime.now();
      s.scans.add({...s.scans.first, 'status': 'inconclusive'});
      s.scans.add({...s.scans.first, 'cropId': null});
      final rows = accepted(s, 'p');
      expect(rows.length, 4);
      expect(healthScore(rows, now), 75);
      expect(healthScore(List.filled(3, rows.first), now), isNull);
      expect(healthScore(rows, now.add(const Duration(days: 31))), isNull);
      expect(healthTrend(rows).first.$2, 75);
      expect(yieldRange(s.activities, 2), (
        mean: 300.0,
        low: 200.0,
        high: 400.0,
      ));
      expect(yieldRange([s.activities.first], 2), isNull);
      expect(yieldRange(s.activities, null), isNull);
    },
  );
  test('map coordinates and geocoding use MapTiler only', () {
    final p = coordinates('22.57, 88.36')!;
    expect(coordinates(pointText(p))!.latitude, 22.57);
    expect(coordinates('NaN, 3'), isNull);
    expect(coordinates('91,20'), isNull);
    final url = geocodeUri('पुणे', 'test', true);
    expect(
      geocodeUri(
        '88.36,22.57',
        'test',
        false,
        reverse: true,
      ).queryParameters.containsKey('limit'),
      isFalse,
    );
    expect(url.host, 'api.maptiler.com');
    expect(url.queryParameters['language'], 'hi');
    expect(url.pathSegments.last, 'पुणे.json');
  });
  testWidgets(
    'map failure retains coordinate picker and platform-specific configuration',
    (t) async {
      final s = example();
      addTearDown(s.dispose);
      await screen(t, s, const FarmMap(picker: true), width: 320);
      expect(find.textContaining('Map unavailable'), findsOneWidget);
      await t.enterText(find.byType(TextField), '22.57,88.36');
      await t.tap(find.byIcon(Icons.search));
      await t.pumpAndSettle();
      expect(find.text('Use location'), findsOneWidget);
    },
  );
  testWidgets('home to calendar, planning form and timeline', (t) async {
    final s = example();
    addTearDown(s.dispose);
    await screen(t, s, const Dashboard());
    await t.ensureVisible(find.text('Crop calendar'));
    await t.tap(find.text('Crop calendar'));
    await t.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    await t.tap(find.text('Timeline'));
    await t.pumpAndSettle();
    expect(find.text('record 1'), findsOneWidget);
    await t.tap(find.byIcon(Icons.add));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Hindi charts, irrigation and progress fit narrow dark screen', (
    t,
  ) async {
    final s = example();
    addTearDown(s.dispose);
    for (final body in [
      const AnalyticsPage(),
      const IrrigationPage(),
      ProgressPage(s.scans.first),
      const MarketsPage(),
    ]) {
      await screen(t, s, body, locale: 'hi', width: 320);
      final list = find.byType(ListView).first;
      for (var i = 0; i < 4; i++) {
        await t.drag(list, const Offset(0, -400));
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('rice never shows a label or diagnosis details', (t) async {
    final s = example();
    addTearDown(s.dispose);
    await screen(
      t,
      s,
      const ResultPage({
        'label': null,
        'confidence': null,
        'status': 'unsupported_crop',
        'reason': 'rice',
      }),
    );
    expect(find.textContaining('Rice crop identification'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Ask about this result'), findsNothing);
  });
  testWidgets('cached prices survive unavailable network with no fake quote', (
    t,
  ) async {
    final s = example();
    addTearDown(s.dispose);
    await screen(t, s, const MarketsPage());
    expect(find.textContaining('Cached report'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Tomato');
    await t.tap(find.byIcon(Icons.search));
    await t.pumpAndSettle();
    expect(find.textContaining('Prices unavailable'), findsOneWidget);
    expect(find.textContaining('Potato · Town'), findsNothing);
  });
  testWidgets('stale weather excluded from irrigation guidance', (t) async {
    final s = example();
    addTearDown(s.dispose);
    s.forecast = {
      'updatedAt': DateTime.now().toIso8601String(),
      'farmId': 'f',
      'days': [
        {'rain': 80, 'date': '2026-01-01'},
      ],
    };
    await screen(t, s, const IrrigationPage());
    expect(find.textContaining('Rain is likely'), findsOneWidget);
    s.forecast!['updatedAt'] = '2025-01-01';
    expect(outlook(s), isNull);
  });
}
