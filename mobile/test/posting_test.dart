import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agrosense/data.dart';
import 'package:agrosense/farm_map.dart';
import 'package:agrosense/shop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'features_test.dart' show example, screen;
import 'flows_test.dart' show TestCache, demoUser;

class _Gallery extends ImagePicker {
  final Uint8List png;
  _Gallery(this.png);
  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async => [XFile.fromData(png), if (limit != 1) XFile.fromData(png)];
}

void main() {
  testWidgets(
    'rapid typing, stale replies, selection, clear, outside tap and errors',
    (t) async {
      final state = example();
      addTearDown(state.dispose);
      final calls = <String>[];
      final first = Completer<http.Response>();
      final client = MockClient((request) async {
        final term = request.url.pathSegments.last;
        calls.add(term);
        if (term == 'Kol.json') return first.future;
        if (term == 'none.json') return http.Response('{"features":[]}', 200);
        if (term == 'offline.json') throw http.ClientException('offline');
        if (term == 'slow.json') throw TimeoutException('slow');
        if (term == 'quota.json') return http.Response('', 429);
        return http.Response(
          jsonEncode({
            'features': [
              {
                'place_name': 'bad',
                'center': [300, 200],
              },
              {
                'place_name': 'Kolkata, West Bengal, India',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [88.363895, 22.572646],
                },
              },
            ],
          }),
          200,
        );
      });
      String? selected;
      await screen(
        t,
        state,
        Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: LocationSearch(
              geocoder: MapGeocoder(client, 'test'),
              onSelect: (point, label) =>
                  selected = '$label / ${pointText(point)}',
            ),
          ),
        ),
        width: 320,
      );
      t.view.viewInsets = const FakeViewPadding(bottom: 570);
      addTearDown(t.view.resetViewInsets);
      final input = find.byType(TextField);
      Future<void> type(String s) async {
        await t.enterText(input, s);
        await t.pump(const Duration(milliseconds: 451));
        await t.pump(const Duration(milliseconds: 210));
      }

      await t.enterText(input, 'Ko');
      await t.pump(const Duration(milliseconds: 400));
      expect(calls, isEmpty);
      await type('Kol');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      expect(calls, ['Kol.json']);
      await type('Kolkata');
      first.complete(http.Response('{"features":[]}', 200));
      await t.pumpAndSettle();
      expect(find.text('West Bengal, India'), findsOneWidget);
      await t.enterText(input, 'Kolkata ');
      await t.pump(const Duration(milliseconds: 500));
      expect(calls.length, 2);
      await t.tap(find.text('West Bengal, India'));
      await t.pumpAndSettle();
      expect(selected, 'Kolkata, West Bengal, India / 22.572646, 88.363895');
      await t.tap(find.byTooltip('Clear search'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await type('none');
      expect(find.textContaining('Location not found'), findsOneWidget);
      await t.tapAt(const Offset(3, 224));
      await t.pumpAndSettle();
      expect(find.textContaining('Location not found'), findsNothing);
      await type('offline');
      expect(find.textContaining('internet connection'), findsOneWidget);
      await type('slow');
      expect(find.byType(TextButton), findsOneWidget);
      await type('quota');
      expect(find.textContaining('Search limit'), findsOneWidget);
      await type('new query');
      expect(calls.last, 'quota.json');
      expect(t.takeException(), isNull);
    },
  );

  test(
    'unrecognized and oversized gallery selections fail before upload',
    () async {
      for (final size in [22, 6 * 1024 * 1024 + 1]) {
        await expectLater(
          ProductPhoto.read(XFile.fromData(Uint8List(size))),
          throwsA(
            isA<ApiError>().having(
              (e) => e.status,
              'status',
              size == 22 ? 422 : 413,
            ),
          ),
        );
      }
    },
  );

  testWidgets(
    'publish from gallery with empty crops and configured HTTPS path',
    (t) async {
      final png = File('web/icons/Icon-192.png').readAsBytesSync();
      final requests = <http.Request>[];
      final api =
          Api(
              MockClient((request) async {
                requests.add(request);
                return http.Response(
                  jsonEncode({
                    '_id': 'published',
                    'mine': true,
                    'name': 'Tomatoes',
                    'price': 42,
                    'location': 'Kolkata',
                  }),
                  201,
                );
              }),
            )
            ..token = 'session'
            ..endpoint = 'https://api.example.org/v1/';
      final state = FarmState(api: api, cache: TestCache())
        ..user = {...demoUser, 'name': 'Grower'};
      addTearDown(state.dispose);
      await screen(t, state, ListingEditor(picker: _Gallery(png)), width: 320);
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
      }

      Future<void> enter(String key, String value) async {
        final target = find.byKey(ValueKey(key));
        await t.ensureVisible(target);
        await t.enterText(target, value);
        await t.pump();
      }

      await tap(find.text('Publish product'));
      expect(requests, isEmpty);
      expect(find.text('Add a product photograph.'), findsOneWidget);
      await tap(find.text('Add photos'));
      expect(find.text('2 / 5'), findsOneWidget);
      await tap(find.byTooltip('Replace photo'));
      await tap(find.byTooltip('Clear photo'));
      expect(find.text('1 / 5'), findsOneWidget);
      await enter('name', 'Tomatoes');
      await tap(find.text('Vegetables'));
      await enter('price', '-1');
      await enter('quantity', '10');
      await enter('description', 'Local harvest');
      await enter('contact', '1234567890');
      await enter('location', 'Kolkata');
      await tap(find.text('Publish product'));
      expect(requests, isEmpty);
      expect(find.textContaining('positive price'), findsOneWidget);
      await enter('price', '42');
      await t.ensureVisible(find.text('Publish product'));
      await t.tap(find.text('Publish product'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final request = requests.single;
      expect(request.url.toString(), 'https://api.example.org/v1/products');
      expect(request.headers['authorization'], 'Bearer session');
      expect(
        request.headers['content-type'],
        contains('multipart/form-data; boundary='),
      );
      final body = latin1.decode(request.bodyBytes);
      expect(body, contains('name="image"'));
      expect(body, contains('image/png'));
      expect(body, contains('"crops":[]'));
      expect(body, contains('"quantity":10'));
      expect(find.text('Product published'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
