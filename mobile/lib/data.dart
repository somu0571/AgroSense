import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:sqflite/sqflite.dart';

typedef Json = Map<String, dynamic>;
const languages = [
  'English',
  'Hindi',
  'Bengali',
  'Spanish',
  'Tamil',
  'Marathi',
];
const googleId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
const usePush = bool.fromEnvironment('ENABLE_FCM');
const _configuredApiUrl = String.fromEnvironment('API_URL');
String get apiUrl {
  if (_configuredApiUrl.isNotEmpty) {
    return _configuredApiUrl.replaceFirst(RegExp(r'/+$'), '');
  }
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2:3000'
      : 'http://localhost:3000';
}

class ApiError implements Exception {
  final String message;
  final int status;
  ApiError(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

class Api {
  String? token;
  final http.Client client;
  Api([http.Client? client]) : client = client ?? http.Client();
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? body,
    XFile? photo,
  }) async {
    final uri = Uri.parse('$apiUrl$path');
    try {
      final http.BaseRequest req;
      if (photo != null) {
        final data = await photo.readAsBytes();
        if (data.length > 6 * 1024 * 1024) {
          throw ApiError('Choose an image under 6 MB.', 413);
        }
        final kind = data.length > 12 && data[0] == 137
            ? 'png'
            : data.length > 12 && data[0] == 82
            ? 'webp'
            : 'jpeg';
        req = http.MultipartRequest('POST', uri)
          ..files.add(
            http.MultipartFile.fromBytes(
              'image',
              data,
              filename: 'leaf.$kind',
              contentType: http.MediaType('image', kind),
            ),
          );
      } else {
        final request = http.Request(method, uri);
        if (body != null) {
          request.headers['Content-Type'] = 'application/json';
          request.body = jsonEncode(body);
        }
        req = request;
      }
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(
            Duration(seconds: photo == null && path != '/chat' ? 18 : 55),
          );
      if (response.statusCode == 204) return null;
      final result = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode >= 400) {
        throw ApiError(
          result['error'] ?? 'Request failed',
          response.statusCode,
        );
      }
      return result;
    } on ApiError {
      rethrow;
    } on FormatException {
      throw ApiError('Unexpected server response.', 502);
    } on TimeoutException {
      throw ApiError('Connection timed out. Try again.');
    } on IOException {
      throw ApiError('Cannot reach AgroSense. Check your connection.');
    } on http.ClientException {
      throw ApiError('Cannot reach AgroSense. Check your connection.');
    }
  }
}

class Cache {
  final FlutterSecureStorage secure = const FlutterSecureStorage();
  late final Database db;
  Future<void> open() async {
    // sqflite has no browser database factory. Reuse the web storage plugin.
    if (kIsWeb) return;
    db = await openDatabase(
      'agrosense.db',
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE cache (owner TEXT PRIMARY KEY, payload TEXT NOT NULL)',
        );
      },
    );
  }

  Future<Json?> load(String owner) async {
    if (kIsWeb) {
      final payload = await secure.read(key: 'cache.$owner');
      return payload == null ? null : jsonDecode(payload);
    }
    final rows = await db.query('cache', where: 'owner=?', whereArgs: [owner]);
    return rows.isEmpty ? null : jsonDecode(rows.first['payload'] as String);
  }

  Future<void> save(String owner, Json data) async {
    final payload = jsonEncode(data);
    if (kIsWeb) return secure.write(key: 'cache.$owner', value: payload);
    await db.insert('cache', {
      'owner': owner,
      'payload': payload,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clear(String owner) async {
    if (kIsWeb) return secure.delete(key: 'cache.$owner');
    await db.delete('cache', where: 'owner=?', whereArgs: [owner]);
  }
}

class FarmState extends ChangeNotifier {
  FarmState({Api? api, Cache? cache})
    : api = api ?? Api(),
      cache = cache ?? Cache();
  final Api api;
  final Cache cache;
  bool loading = true, dark = false, offline = false, busy = false;
  Json? user, forecast;
  List<Json> farms = [],
      scans = [],
      chat = [],
      activities = [],
      notices = [],
      pending = [];
  String? selected, weatherError, pushToken, problem;
  Timer? _sync;
  StreamSubscription<String>? _tokens;
  StreamSubscription<RemoteMessage>? _messages;
  Future<void>? _googleInit;
  int _generation = 0;
  Json? get farm =>
      farms.where((f) => f['_id'] == selected).firstOrNull ?? farms.firstOrNull;
  String? get farmId => farm?['_id'];
  int get unread => notices.where((n) => n['read'] == false).length;
  static List<Json> rows(dynamic list) => List<Json>.from(list ?? []);
  Future<void> init() async {
    try {
      await cache.open();
      dark = await cache.secure.read(key: 'theme') == 'dark';
      final session = await cache.secure.read(key: 'session');
      if (session != null) {
        final saved = jsonDecode(session);
        final data = await cache.load(saved['id']);
        if (data != null) {
          api.token = saved['token'];
          user = data['user'];
          farms = rows(data['farms']);
          selected = data['selected'];
          scans = rows(data['scans']);
          chat = rows(data['chat']);
          notices = rows(data['notices']);
          activities = rows(data['activities']);
          pending = rows(data['pending']);
          forecast = data['forecast'];
          offline = true;
        }
      }
    } catch (_) {
      problem = 'Local storage unavailable. Restart the app to try again.';
    }
    loading = false;
    notifyListeners();
    _sync = Timer.periodic(const Duration(seconds: 40), (_) {
      if (user != null && (offline || pending.isNotEmpty)) unawaited(sync());
    });
    if (user != null) {
      await sync();
      unawaited(registerPush());
    }
  }

  Future<void> persist() async {
    if (user == null) return;
    await cache.save(user!['_id'], {
      'user': user,
      'farms': farms,
      'selected': selected,
      'forecast': forecast,
      'scans': scans.take(50).toList(),
      'activities': activities,
      'chat': chat.take(25).toList(),
      'notices': notices,
      'pending': pending,
    });
  }

  Future<void> theme(bool value) async {
    dark = value;
    notifyListeners();
    await cache.secure.write(key: 'theme', value: value ? 'dark' : 'light');
  }

  Future<void> signIn(String path, Json values) async {
    final data = await api.call('/auth/$path', method: 'POST', body: values);
    final String owner = data['user']['_id'];
    final old = await cache.load(owner);
    _generation++;
    user = data['user'];
    api.token = data['token'];
    offline = false;
    problem = null;
    pending = rows(old?['pending']);
    await persist();
    await cache.secure.write(
      key: 'session',
      value: jsonEncode({'id': owner, 'token': api.token}),
    );
    await sync();
    unawaited(registerPush());
  }

  Future<void> google() async {
    if (googleId.isEmpty) {
      throw ApiError(
        'Configure a Google web client ID to sign in with Google.',
        503,
      );
    }
    final google = GoogleSignIn.instance;
    await (_googleInit ??= google.initialize(serverClientId: googleId));
    final account = await google.authenticate();
    await signIn('google', {'idToken': account.authentication.idToken});
  }

  Future<void> registerPush() async {
    if (!usePush || user?['notifications'] != true) return;
    final current = _generation;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      Future<void> register(String? value) async {
        if (value == null || current != _generation) return;
        pushToken = value;
        try {
          await api.call('/devices', method: 'POST', body: {'token': value});
        } catch (_) {
          debugPrint('Push token registration failed');
        }
      }

      await register(await messaging.getToken());
      if (current != _generation) return;
      await _tokens?.cancel();
      await _messages?.cancel();
      _tokens = messaging.onTokenRefresh.listen(register);
      _messages = FirebaseMessaging.onMessage.listen((_) => sync());
    } catch (_) {
      debugPrint('FCM unavailable. Inbox enabled.');
    }
  }

  Future<void> signOut({bool delete = false, bool expired = false}) async {
    if (!expired) {
      if (delete) {
        await api.call('/me', method: 'DELETE');
      } else {
        try {
          await api.call('/logout', method: 'POST', body: {'token': pushToken});
        } on ApiError {
          /* Always clear the local session. */
        }
      }
    }
    _generation++;
    final owner = user?['_id'];
    await _tokens?.cancel();
    await _messages?.cancel();
    if (pushToken != null) {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (_) {}
    }
    pushToken = null;
    await cache.secure.delete(key: 'session');
    if (owner != null && (!expired || delete)) await cache.clear(owner);
    user = null;
    api.token = null;
    selected = null;
    forecast = null;
    weatherError = null;
    farms = [];
    scans = [];
    chat = [];
    activities = [];
    notices = [];
    pending = [];
    offline = false;
    busy = false;
    problem = expired ? 'Session expired. Sign in to continue.' : null;
    notifyListeners();
  }

  Future<void> sync() async {
    if (busy || user == null) return;
    final current = _generation;
    busy = true;
    notifyListeners();
    try {
      final data = await Future.wait(
        [
          '/me',
          '/farms',
          '/scans',
          '/chat',
          '/activities',
          '/notifications',
        ].map((p) => api.call(p)),
      );
      if (current != _generation) return;
      user = data[0];
      farms = rows(data[1]);
      scans = rows(data[2]);
      chat = rows(data[3]);
      activities = rows(data[4]);
      notices = rows(data[5]);
      offline = false;
      problem = null;
      for (final task in [...pending]) {
        if (!farms.any((f) => f['_id'] == task['farm'])) {
          pending.remove(task);
          problem = 'A queued note belongs to a deleted farm.';
          continue;
        }
        final saved = await api.call(
          '/farms/${task['farm']}/activities',
          method: 'POST',
          body: task,
        );
        if (current != _generation) return;
        pending.remove(task);
        activities.removeWhere((a) => a['clientId'] == task['clientId']);
        activities.insert(0, saved);
      }
      if (farmId != forecast?['farmId'] ||
          forecast?['location'] != farm?['location']) {
        forecast = null;
      }
      await persist();
      if (farmId != null && (farm!['location'] ?? '').isNotEmpty) {
        await weather();
      }
    } on ApiError catch (e) {
      if (current != _generation) return;
      if (e.status == 401) {
        await signOut(expired: true);
        return;
      }
      offline = true;
      problem = e.message;
    } finally {
      if (current == _generation) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> weather() async {
    final id = farmId;
    if (id == null) return;
    weatherError = null;
    try {
      final data = await api.call('/farms/$id/weather');
      if (id != farmId) return;
      forecast = {...data as Json, 'farmId': id, 'location': farm?['location']};
      await persist();
    } on ApiError catch (e) {
      if (id == farmId) weatherError = e.message;
    }
    notifyListeners();
  }

  Future<void> select(String id) async {
    selected = id;
    forecast = null;
    weatherError = null;
    notifyListeners();
    await persist();
    if ((farm?['location'] ?? '').isNotEmpty) await weather();
  }

  Future<void> profile(Json data) async {
    final current = _generation;
    final result = await api.call('/me', method: 'PATCH', body: data);
    if (current != _generation) return;
    user = result;
    await persist();
    notifyListeners();
    if (data['notifications'] == true) unawaited(registerPush());
  }

  Future<void> saveFarm(Json input, {String? id}) async {
    final result = await api.call(
      id == null ? '/farms' : '/farms/$id',
      method: id == null ? 'POST' : 'PUT',
      body: input,
    );
    if (id == null) {
      farms.add(result);
    } else {
      farms[farms.indexWhere((f) => f['_id'] == id)] = result;
    }
    await select(result['_id']);
  }

  Future<void> deleteFarm(String id) async {
    await api.call('/farms/$id', method: 'DELETE');
    farms.removeWhere((f) => f['_id'] == id);
    pending.removeWhere((a) => a['farm'] == id);
    activities.removeWhere((a) => a['farm'] == id);
    if (farmId == null) {
      forecast = null;
      selected = null;
      await persist();
      notifyListeners();
    } else {
      await select(farmId!);
    }
  }

  Future<void> log(String text, DateTime? reminder) async {
    final item = {
      'text': text,
      'farm': farmId,
      'date': DateTime.now().toUtc().toIso8601String(),
      'clientId':
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x100000000)}',
      if (reminder != null) 'remindAt': reminder.toUtc().toIso8601String(),
    };
    pending.insert(0, item);
    await persist();
    notifyListeners();
    await sync();
  }

  Future<Json> scan(XFile file) async {
    final current = _generation;
    final Json result = await api.call('/scans', photo: file);
    if (current != _generation) throw ApiError('Your session changed.', 401);
    scans.insert(0, result);
    await persist();
    notifyListeners();
    return result;
  }

  Future<void> ask(String question) async {
    final current = _generation;
    final Json result = await api.call(
      '/chat',
      method: 'POST',
      body: {'question': question},
    );
    if (current != _generation) return;
    chat.insert(0, result);
    await persist();
    notifyListeners();
  }

  Future<void> markRead() async {
    await api.call('/notifications/read', method: 'PATCH');
    for (final row in notices) {
      row['read'] = true;
    }
    await persist();
    notifyListeners();
  }

  @override
  void dispose() {
    _sync?.cancel();
    _tokens?.cancel();
    _messages?.cancel();
    api.client.close();
    super.dispose();
  }
}
