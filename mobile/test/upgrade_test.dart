import 'dart:async';
import 'dart:convert';

import 'package:agrosense/assistant.dart';
import 'package:agrosense/data.dart';
import 'package:agrosense/main.dart';
import 'package:agrosense/scan.dart';
import 'package:agrosense/shop.dart';
import 'package:agrosense/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'features_test.dart' show screen;
import 'flows_test.dart' show TestCache, demoUser;

void main() {
  test('new links retain existing destination indexes', () {
    for (final entry in {
      'history': 2,
      'profile': 4,
      'chat': 5,
      'marketplace': 6,
      'maps': 7,
    }.entries) {
      expect(
        destination(Uri.parse('agrosense://app/${entry.key}')),
        entry.value,
      );
    }
  });
  testWidgets('uncertain photos show candidates without enabling comparisons', (
    t,
  ) async {
    final s = FarmState(cache: TestCache())..user = {...demoUser};
    addTearDown(s.dispose);
    await screen(
      t,
      s,
      const ResultPage({
        '_id': 'scan',
        'status': 'uncertain_disease',
        'crop': 'Tomato',
        'reason': 'ambiguous',
        'candidates': [
          {'label': 'Tomato_Early_blight', 'confidence': .48},
        ],
        'qualityHints': ['background'],
      }),
      width: 320,
    );
    expect(find.text('48.0%'), findsOneWidget);
    expect(find.byIcon(Icons.compare_outlined), findsNothing);
    expect(find.text('Early blight'), findsOneWidget);
  });
  testWidgets(
    'catalog loads without searching, listing, filters, and wishlist fit a narrow phone',
    (t) async {
      final calls = <String>[];
      final item = {
        '_id': 'item',
        'name': 'Test packet',
        'price': 80,
        'original': 100,
        'discount': 20,
        'rating': 4.5,
        'reviews': 2,
        'category': 'Seeds',
        'seller': 'Fixture',
        'sellerId': 'seller',
        'contact': '1234567890',
        'location': 'Test town',
        'available': true,
        'condition': 'New',
        'brand': 'Fixture',
        'description': 'Testing',
        'images': 1,
        'crops': ['Rice'],
      };
      final s = FarmState(
        cache: TestCache(),
        api: Api(
          MockClient((req) async {
            calls.add(req.url.path);
            if (req.url.path.contains('/images/')) {
              return http.Response('{}', 503);
            }
            if (req.method == 'PUT') return http.Response('', 204);
            if (req.url.path.endsWith('reviews')) {
              return http.Response('[]', 200);
            }
            if (req.url.path == '/products/item') {
              return http.Response(jsonEncode(item), 200);
            }
            return http.Response(
              jsonEncode({
                'items': [item],
                'more': false,
              }),
              200,
            );
          }),
        ),
      )..user = {...demoUser};
      addTearDown(s.dispose);
      await screen(t, s, const Shop(), width: 320);
      expect(calls.first, '/products');
      expect(find.text('Test packet'), findsOneWidget);
      await t.tap(find.byTooltip('Wishlist'));
      await t.pumpAndSettle();
      expect(s.user!['wishlist'], ['item']);
      await t.tap(find.byTooltip('Filter and sort'));
      await t.pumpAndSettle();
      await t.tap(find.text('Price ↑'));
      await t.ensureVisible(find.text('Show products'));
      await t.tap(find.text('Show products'));
      await t.pumpAndSettle();
      await t.tap(find.text('Test packet').first);
      await t.pumpAndSettle();
      expect(find.text('Contact seller'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'chat shows real waiting state, formatted answer, clear and new thread actions',
    (t) async {
      final pending = Completer<http.Response>();
      final s =
          FarmState(
              cache: TestCache(),
              api: Api(
                MockClient((req) async {
                  if (req.method == 'DELETE') return http.Response('', 204);
                  return pending.future;
                }),
              ),
            )
            ..user = {
              ...demoUser,
              'preferredCrops': ['Rice'],
            };
      addTearDown(s.dispose);
      await screen(t, s, const Scaffold(body: Assistant()), width: 320);
      await t.tap(find.textContaining('Rice').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Send'));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.byType(AnswerLoading), findsOneWidget);
      pending.complete(
        http.Response(
          jsonEncode({
            '_id': '1',
            'question': 'Rice',
            'thread': s.activeThread,
            'answer': '## Gemini\n\n- **Review**',
          }),
          201,
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Gemini', findRichText: true), findsNothing);
      expect(find.byTooltip('Copy'), findsOneWidget);
      expect(find.byTooltip('Regenerate response'), findsOneWidget);
      await t.tap(find.byTooltip('Clear conversation'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(s.chat, isEmpty);
      expect(find.byTooltip('New chat'), findsOneWidget);
    },
  );
}
