import 'dart:convert';
import 'dart:io';

import 'package:agrosense/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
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
