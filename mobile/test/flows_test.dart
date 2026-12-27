import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agrosense/data.dart';
import 'package:agrosense/main.dart';
import 'package:agrosense/scan.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

final demoUser = <String, dynamic>{
  '_id': 'demo',
  'email': 'user@example.org',
  'name': 'Sam',
  'language': 'English',
  'notifications': true,
  'onboarded': true,
};
final demoFarm = <String, dynamic>{
  '_id': 'first',
  'name': 'North field',
  'location': '',
  'acres': 4,
  'crops': [
    {'name': 'Tomato'},
  ],
};

class TestCache extends Cache {
  Json? snapshot;
  @override
  Future<void> save(String owner, Json data) async {
    snapshot = jsonDecode(jsonEncode(data));
  }
}

class TestState extends FarmState {
  TestState({Api? client, Cache? storage})
    : super(api: client, cache: storage) {
    loading = false;
  }
  @override
  Future<void> signIn(String path, Json values) async {
    user = {...demoUser, 'onboarded': false};
    notifyListeners();
  }

  @override
  Future<void> profile(Json data) async {
    user!.addAll(data);
    notifyListeners();
  }

  @override
  Future<void> ask(String question) async {
    chat.insert(0, {'question': question, 'answer': 'Check soil moisture.'});
    notifyListeners();
  }

  @override
  Future<void> sync() async {}
}

final frame = GlobalKey();
Future<void> start(
  WidgetTester t,
  TestState state, {
  double width = 390,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    RepaintBoundary(
      key: frame,
      child: ChangeNotifierProvider<FarmState>.value(
        value: state,
        child: const AgroSense(),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> capture(WidgetTester t, String name) async {
  if (kIsWeb || !Platform.environment.containsKey('AGROSENSE_PREVIEW')) return;
  final boundary =
      frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('../artifacts/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'API defaults keep the Android emulator address off web and desktop',
    () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const override = String.fromEnvironment('API_URL');
      if (override.isNotEmpty) {
        expect(apiUrl, override.replaceFirst(RegExp(r'/+$'), ''));
        return;
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(apiUrl, 'http://localhost:3000');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(apiUrl, kIsWeb ? 'http://localhost:3000' : 'http://10.0.2.2:3000');
    },
  );
  setUpAll(() async {
    if (kIsWeb || !Platform.environment.containsKey('AGROSENSE_PREVIEW')) {
      return;
    }
    final sdk = Platform.environment['FLUTTER_ROOT']!;
    for (final (name, files) in [
      (
        'Roboto',
        [
          'roboto-regular.ttf',
          'roboto-medium.ttf',
          'roboto-bold.ttf',
          'roboto-black.ttf',
        ],
      ),
      ('MaterialIcons', ['materialicons-regular.otf']),
    ]) {
      final loader = FontLoader(name);
      for (final file in files) {
        loader.addFont(
          File('$sdk/bin/cache/artifacts/material_fonts/$file')
              .readAsBytes()
              .then((b) => ByteData.sublistView(b)),
        );
      }
      await loader.load();
    }
  });
  testWidgets('sign up and complete optional onboarding', (t) async {
    final state = TestState();
    await start(t, state);
    await capture(t, 'login');
    await t.tap(find.text('New to AgroSense? Create account'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'user@example.org');
    await t.enterText(find.byType(TextField).last, 'test-login-password');
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect(find.text('Let’s get acquainted'), findsOneWidget);
    await capture(t, 'welcome');
    await t.enterText(find.byType(TextField).first, 'Sam');
    for (int i = 0; i < 2; i++) {
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Open my dashboard'));
    await t.pumpAndSettle();
    expect(find.text('Start a scan'), findsOneWidget);
    expect(state.user!['onboarded'], isTrue);
  });
  testWidgets('dashboard navigation, disease guide and assistant', (t) async {
    final s = TestState()
      ..user = {...demoUser}
      ..farms = [demoFarm];
    await start(t, s);
    await capture(t, 'home');
    await t.tap(find.text('Start a scan'));
    await t.pumpAndSettle();
    expect(find.text('Take a photo'), findsOneWidget);
    await capture(t, 'scan');
    await t.drag(find.byType(ListView), const Offset(0, -580));
    await t.pumpAndSettle();
    await t.tap(find.text('Disease guide'));
    await t.pumpAndSettle();
    expect(find.text('Early blight'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'spider');
    await t.pumpAndSettle();
    expect(find.text('Early blight'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byType(NavigationDestination).at(3));
    await t.pumpAndSettle();
    await capture(t, 'assistant');
    await t.enterText(find.byType(TextField), 'How often should I water?');
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.text('Check soil moisture.'), findsOneWidget);
  });
  testWidgets('compact dark layout, farms and result warning', (t) async {
    final s = TestState()
      ..user = {...demoUser}
      ..farms = [demoFarm]
      ..dark = true;
    await start(t, s, width: 320);
    await t.tap(find.text('Farms'));
    await t.pumpAndSettle();
    expect(find.text('North field'), findsOneWidget);
    await t.tap(find.text('Profile'));
    await t.pumpAndSettle();
    expect(find.text('Dark mode'), findsOneWidget);
    await t.pumpWidget(
      const MaterialApp(
        home: ResultPage({'label': 'Tomato_Early_blight', 'confidence': .54}),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    expect(find.textContaining('Uncertain match'), findsOneWidget);
  });
  test('leaf upload uses the authenticated multipart contract and caches its result', () async {
    final cache = TestCache();
    final api = Api(
      MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/scans');
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(
          request.headers['Content-Type'],
          startsWith('multipart/form-data'),
        );
        expect(request.body, contains('name="image"'));
        expect(request.body, contains('image/jpeg'));
        return http.Response(
          jsonEncode({'label': 'Potato___Early_blight', 'confidence': .48}),
          201,
        );
      }),
    )..token = 'test-token';
    final state = FarmState(api: api, cache: cache)..user = demoUser;
    final picture = XFile.fromData(
      Uint8List.fromList([1, 2, 3, 4]),
      mimeType: 'image/jpeg',
    );
    final result = await state.scan(picture);
    expect(state.scans.single, result);
    expect(cache.snapshot!['scans'].first['label'], 'Potato___Early_blight');
    state.dispose();
  });
  testWidgets(
    'scan discussion starts with an editable draft and waits for send',
    (t) async {
      final s = TestState()..user = {...demoUser};
      await t.pumpWidget(
        ChangeNotifierProvider<FarmState>.value(
          value: s,
          child: const MaterialApp(
            home: ResultPage({
              'label': 'Tomato_Early_blight',
              'confidence': .54,
            }),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Ask about this result'));
      await t.tap(find.text('Ask about this result'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        contains('Early blight'),
      );
      expect(s.chat, isEmpty);
    },
  );
  test(
    'offline note survives cache, retries once with same id and authorization',
    () async {
      var connected = false;
      final saved = <Json>[];
      final cache = TestCache();
      final api = Api(
        MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer test-token');
          if (!connected) throw const SocketException('offline');
          final path = request.url.path;
          if (path == '/me') return http.Response(jsonEncode(demoUser), 200);
          if (path == '/farms') {
            return http.Response(jsonEncode([demoFarm]), 200);
          }
          if (path == '/farms/first/activities') {
            saved.add(jsonDecode(request.body));
            return http.Response(request.body, 201);
          }
          return http.Response('[]', 200);
        }),
      )..token = 'test-token';
      final state = FarmState(api: api, cache: cache)
        ..user = demoUser
        ..farms = [demoFarm];
      await state.log('Watered', null);
      expect(state.offline, isTrue);
      final id = cache.snapshot!['pending'][0]['clientId'];
      connected = true;
      await state.sync();
      await state.sync();
      expect(saved.single['clientId'], id);
      expect(state.pending, isEmpty);
      expect(state.offline, isFalse);
      state.dispose();
    },
  );
}
