import 'dart:convert';
import 'dart:io';

import 'package:agrosense/data.dart';
import 'package:agrosense/farm_map.dart';
import 'package:agrosense/shop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test(
    'MapTiler and one- and two-photo products through authenticated Express',
    () async {
      expect(Uri.parse(apiUrl).host, '127.0.0.1');
      final api = Api();
      addTearDown(api.client.close);
      final account = await api.call(
        '/auth/signup',
        method: 'POST',
        body: {
          'email': 'posting-${submissionId()}@example.org',
          'password': submissionId(),
        },
      );
      api.token = account['token'];
      try {
        final settings = await api.call('/map-config?platform=android');
        expect(settings['geocoding'], true);
        final geo = MapGeocoder(api.client, settings['key']);
        final city = (await geo.find('Kolkata', false)).first;
        expect(city.address, contains('Kolkata'));
        expect(
          (await geo.find(
            'Jayrambati village, West Bengal',
            false,
          )).first.address,
          contains('Jayrambati'),
        );
        expect(
          (await geo.find('221B Baker Street, London', false)).first.address,
          contains('Baker Street'),
        );
        expect(await geo.find('zzxxnrxyptqxkzzzz', false), isEmpty);
        final photos = <ProductPhoto>[];
        for (final size in [192, 512]) {
          photos.add(
            await ProductPhoto.read(XFile('web/icons/Icon-$size.png')),
          );
          final body = {
            'clientId': submissionId(),
            'name': 'Tomatoes $size',
            'category': 'Vegetables',
            'description': 'Local harvest',
            'price': 42.50,
            'quantity': 20,
            'unit': 'kg',
            'condition': 'New',
            'available': true,
            'crops': ['Tomato'],
            'seller': 'Grower',
            'contact': '1234567890',
            'location': city.address,
            'point': [city.point.longitude, city.point.latitude],
          };
          final listed = await api.call(
            '/products',
            body: body,
            photos: photos,
          );
          final id = listed['_id'];
          expect(listed['mine'], true);
          expect(listed['images'], photos.length);
          expect(
            (await api.call('/products', body: body, photos: photos))['_id'],
            id,
          );
          expect((await api.call('/products/$id'))['quantity'], 20);
          for (var i = 0; i < photos.length; i++) {
            final bytes = await api.call('/products/$id/images/$i');
            expect(bytes.length, greaterThan(100));
          }
          for (final filter in [
            {'section': 'new'},
            {'section': 'mine'},
            {'sellerId': listed['sellerId']},
            {'q': body['name'], 'category': body['category']},
          ]) {
            final feed = await api.call(shopPath(filter));
            expect(
              FarmState.rows(feed['items']).where((p) => p['_id'] == id),
              hasLength(1),
            );
          }
          await api.call('/products/$id', method: 'DELETE');
        }
      } finally {
        await api.call('/me', method: 'DELETE');
      }
    },
    skip: !const bool.fromEnvironment('TEST_POSTING'),
    timeout: const Timeout(Duration(minutes: 4)),
  );
  const enabled = bool.fromEnvironment('TEST_INFERENCE');
  test(
    'local Flutter client can sign up, submit a real leaf and retrieve it',
    () async {
      expect(Uri.parse(apiUrl).host, '127.0.0.1');
      final manifest = jsonDecode(
        await File('../artifacts/manifest.json').readAsString(),
      );
      final leaf = XFile('../PlantVillage/${manifest['test'][0][0]}');
      final api = Api();
      addTearDown(() => api.client.close());
      final user = await api.call(
        '/auth/signup',
        method: 'POST',
        body: {
          'email':
              'flutter-${DateTime.now().microsecondsSinceEpoch}@example.org',
          'password': 'only-for-integration-tests',
        },
      );
      api.token = user['token'];
      try {
        final result = await api.call(
          '/scans',
          photo: leaf,
          body: {'crop': 'Bell pepper'},
        );
        expect(manifest['labels'], contains(result['label']));
        expect(result['confidence'], inInclusiveRange(0, 1));
        final records = await api.call('/scans');
        expect(result['label'], manifest['labels'][manifest['test'][0][1]]);
        expect(records.single['modelVersion'], result['modelVersion']);
        expect(records.single['_id'], result['_id']);
      } finally {
        await api.call('/me', method: 'DELETE');
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
