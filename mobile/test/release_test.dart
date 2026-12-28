import 'dart:convert';
import 'dart:ui' as ui;

import 'package:agrosense/crop.dart';
import 'package:agrosense/data.dart';
import 'package:agrosense/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'flows_test.dart'
    show demoUser, start, TestCache, TestState, capture, loadPreviewFonts;

class _Storage extends TestCache {
  @override
  Future<Json?> load(String owner) async => snapshot;
  @override
  Future<void> clear(String owner) async => snapshot = null;
}

class _Accounts extends GoogleAccountPicker {
  String? client;
  bool canceled = false, signedOut = false;
  @override
  Future<String> authenticate(String audience) async {
    client = audience;
    if (canceled) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
    }
    return 'test-id-token';
  }

  @override
  Future<void> clear() async {
    signedOut = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPreviewFonts);
  test('server URLs reject public HTTP and embedded credentials', () {
    expect(
      validatedEndpoint('https://api.example.org/v1/'),
      'https://api.example.org/v1',
    );
    expect(validatedEndpoint('http://127.0.0.1:3000'), 'http://127.0.0.1:3000');
    for (final value in [
      'http://example.org',
      'https://user:pw@host',
      'file:///tmp',
      'https://host?x',
      'https://host#fragment',
    ]) {
      expect(() => validatedEndpoint(value), throwsA(isA<ApiError>()));
    }
  });
  test('Android routes allow only the application tabs', () {
    expect(destination(Uri.parse('agrosense://app/history')), 2);
    expect(destination(Uri.parse('agrosense://app/detect')), 1);
    expect(destination(Uri.parse('agrosense://app/logout')), isNull);
    expect(destination(Uri.parse('https://app/history')), isNull);
  });
  test(
    'Google cancel, token exchange, secure restore, logout and revoked session',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final storage = _Storage();
      final accounts = _Accounts()..canceled = true;
      var logins = 0;
      bool revoked = false;
      FarmState app() => FarmState(
        cache: storage,
        identity: accounts,
        api: Api(
          MockClient((request) async {
            if (request.url.path == '/auth/config') {
              return http.Response(
                '{"googleWebClientId":"test.apps.googleusercontent.com"}',
                200,
              );
            }
            if (request.url.path == '/auth/google') {
              logins++;
              expect(jsonDecode(request.body), {'idToken': 'test-id-token'});
              return http.Response(
                jsonEncode({'token': 'test-session', 'user': demoUser}),
                200,
              );
            }
            expect(request.headers['Authorization'], 'Bearer test-session');
            if (request.url.path == '/logout') return http.Response('', 204);
            if (revoked) {
              return http.Response(
                '{"error":"Session expired. Sign in again."}',
                401,
              );
            }
            if (request.url.path == '/me') {
              return http.Response(jsonEncode(demoUser), 200);
            }
            return http.Response('[]', 200);
          }),
        ),
      );
      final first = app();
      await first.init();
      await expectLater(
        first.google(),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            contains('canceled'),
          ),
        ),
      );
      expect(logins, 0);
      accounts.canceled = false;
      await first.google();
      expect(
        accounts.client,
        googleId.isEmpty ? 'test.apps.googleusercontent.com' : googleId,
      );
      expect(logins, 1);
      expect(first.user?['onboarded'], true);
      first.dispose();
      final second = app();
      await second.init();
      expect(second.user?['_id'], demoUser['_id']);
      await second.signOut();
      expect(accounts.signedOut, true);
      expect(second.user, isNull);
      expect(await storage.secure.read(key: 'session'), isNull);
      await second.google();
      revoked = true;
      await second.sync();
      expect(second.api.token, isNull);
      expect(await storage.secure.read(key: 'session'), isNull);
      second.dispose();
    },
  );
  test(
    'crop exports exactly the selected pixels from a landscape image',
    () async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(Colors.white, BlendMode.src);
      canvas.drawRect(
        const Rect.fromLTWH(16, 0, 16, 16),
        Paint()..color = const Color(0xff008000),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(32, 16);
      final bytes = await cropPixels(image, const Rect.fromLTWH(16, 0, 16, 16));
      final codec = await ui.instantiateImageCodec(bytes);
      final output = (await codec.getNextFrame()).image;
      expect(output.width, 16);
      expect(output.height, 16);
      final pixels = await output.toByteData();
      expect(pixels!.getUint32(0), 0x008000ff);
      output.dispose();
      codec.dispose();
      image.dispose();
      picture.dispose();
    },
  );
  testWidgets(
    'history keeps filters across tabs and confirms a real API deletion',
    (t) async {
      var removed = false;
      final api = Api(
        MockClient((request) async {
          expect(request.url.path, '/scans/b');
          expect(request.method, 'DELETE');
          removed = true;
          return http.Response('', 204);
        }),
      );
      final state = TestState(client: api, storage: TestCache())
        ..user = {...demoUser}
        ..scans = [
          {
            '_id': 'a',
            'label': 'Tomato_healthy',
            'confidence': .92,
            'createdAt': '2026-01-02T10:00:00Z',
          },
          {
            '_id': 'b',
            'label': 'Potato___Late_blight',
            'confidence': .89,
            'createdAt': '2026-01-01T10:00:00Z',
          },
        ];
      addTearDown(state.dispose);
      await start(t, state, width: 360);
      Future<void> tap(String label) async {
        if (['History', 'Insights'].contains(label)) {
          await t.tap(find.text('More'));
          await t.pumpAndSettle();
        }
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await tap('History');
      await capture(t, 'history-release');
      await tap('Disease patterns');
      expect(find.text('Healthy pattern'), findsNothing);
      await t.enterText(find.byType(TextField), 'potato');
      await tap('Insights');
      await capture(t, 'insights-release');
      await tap('History');
      expect(find.text('potato'), findsOneWidget);
      await tap('Late blight');
      await capture(t, 'result-release');
      await t.tap(find.byTooltip('Remove'));
      await t.pumpAndSettle();
      expect(removed, isFalse);
      await tap('Delete');
      expect(removed, isTrue);
      expect(state.scans.single['_id'], 'a');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Start a scan'), findsOneWidget);
    },
  );
}
