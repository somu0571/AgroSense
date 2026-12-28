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
const languages = ['English', 'Hindi'];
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
        if (data.length > 16 * 1024 * 1024) {
          throw ApiError('Invalid upload or file too large.', 413);
        }
        final kind = data.length > 12 && data[0] == 137
            ? 'png'
            : data.length > 12 && data[0] == 82
            ? 'webp'
            : 'jpeg';
        req = http.MultipartRequest('POST', uri)
          ..fields.addAll({
            for (final e in (body ?? <String, dynamic>{}).entries)
              if (e.value != null) e.key: e.value.toString(),
          })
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
      if (response.statusCode == 200 &&
          response.headers['content-type']?.startsWith('image/jpeg') == true) {
        return response.bodyBytes;
      }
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
  Json? user, forecast, market;
  Json weatherByFarm = {};
  String? lastSync;
  List<Json> conflicts = [];
  Future<dynamic> fetchPages(String path) async {
    final first = await api.call(path);
    if (!['/activities', '/scans'].contains(path)) return first;
    final items = rows(first);
    var page = 1;
    var count = items.length;
    while (count == 25) {
      final more = rows(await api.call('$path?page=${++page}'));
      final ids = items.map((r) => r['_id']).toSet();
      final fresh = more.where((r) => ids.add(r['_id'])).toList();
      if (fresh.isEmpty) break;
      items.addAll(fresh);
      count = more.length;
    }
    return items;
  }

  String language = 'English';
  bool fetchingWeather = false, saving = false;
  bool _pendingLanguage = false;
  bool _languageChosen = false;
  int _weatherRequest = 0;
  Future<void> chooseLanguage(String value) async {
    if (!languages.contains(value)) return;
    language = value;
    _pendingLanguage = user != null;
    _languageChosen = user == null;
    notifyListeners();
    await cache.secure.write(key: 'language', value: value);
    if (user == null) return;
    await persist();
    if (user?['onboarded'] == true) {
      try {
        await profile({'language': value});
        if (farmId != null && (farm?['location'] ?? '').isNotEmpty) {
          unawaited(weather());
        }
      } on ApiError catch (e) {
        if (e.status != 0) rethrow;
        offline = true;
        notifyListeners();
      }
    }
  }

  Future<void> _save(Future<void> Function() operation) async {
    if (saving) throw ApiError('Saving changes. Please wait.');
    saving = true;
    notifyListeners();
    try {
      await operation();
    } finally {
      saving = false;
      notifyListeners();
    }
  }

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
      language = await cache.secure.read(key: 'language') ?? 'English';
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
          conflicts = rows(data['conflicts']);
          weatherByFarm = data['weatherByFarm'] ?? {};
          market = data['market'];
          lastSync = data['lastSync'];
          _pendingLanguage = data['pendingLanguage'] == true;
          if (data['forecast']?['provider'] == 'OpenWeather') {
            forecast = data['forecast'];
          }
          offline = true;
        }
      }
    } catch (_) {
      problem = 'Local storage unavailable. Restart the app to try again.';
    }
    loading = false;
    notifyListeners();
    _sync = Timer.periodic(const Duration(seconds: 40), (_) {
      if (user != null && (offline || pending.isNotEmpty || _pendingLanguage)) {
        unawaited(sync());
      }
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
      'pendingLanguage': _pendingLanguage,
      'farms': farms,
      'selected': selected,
      'forecast': forecast,
      'scans': scans,
      'weatherByFarm': weatherByFarm,
      'market': market,
      'lastSync': lastSync,
      'conflicts': conflicts,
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
    _pendingLanguage = _languageChosen || old?['pendingLanguage'] == true;
    _languageChosen = false;
    if (!_pendingLanguage &&
        user!['onboarded'] == true &&
        languages.contains(user!['language'])) {
      language = user!['language'];
      await cache.secure.write(key: 'language', value: language);
    }
    api.token = data['token'];
    offline = false;
    problem = null;
    pending = rows(old?['pending']);
    conflicts = rows(old?['conflicts']);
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
    _weatherRequest++;
    fetchingWeather = false;
    _pendingLanguage = false;
    selected = null;
    forecast = null;
    weatherError = null;
    farms = [];
    scans = [];
    chat = [];
    activities = [];
    notices = [];
    pending = [];
    conflicts = [];
    lastSync = null;
    market = null;
    weatherByFarm = {};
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
      if (_pendingLanguage && user?['onboarded'] == true && !saving) {
        await profile({'language': language});
        if (current != _generation) return;
      }
      final data = await Future.wait(
        [
          '/me',
          '/farms',
          '/scans',
          '/chat',
          '/activities',
          '/notifications',
        ].map(fetchPages),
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
        try {
          final saved = await api.call(
            '/farms/${task['farm']}/activities',
            method: 'POST',
            body: task,
          );
          if (current != _generation) return;
          pending.remove(task);
          activities.removeWhere((a) => a['clientId'] == task['clientId']);
          activities.insert(0, saved);
        } on ApiError catch (err) {
          if (![400, 409, 404].contains(err.status)) rethrow;
          if (current != _generation) return;
          pending.remove(task);
          conflicts.add(task);
          problem = err.message;
        }
        await persist();
      }
      lastSync = DateTime.now().toUtc().toIso8601String();
      if (farmId != forecast?['farmId'] ||
          forecast?['location'] != farm?['location']) {
        forecast = null;
      }
      await persist();
      if (farmId != null && (farm!['location'] ?? '').isNotEmpty) {
        unawaited(weather());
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
    final request = ++_weatherRequest;
    fetchingWeather = true;
    weatherError = null;
    notifyListeners();
    try {
      final data = await api.call('/farms/$id/weather?language=$language');
      if (id != farmId || request != _weatherRequest) return;
      forecast = {...data as Json, 'farmId': id, 'location': farm?['location']};
      weatherByFarm[id] = forecast;
      await persist();
    } on ApiError catch (e) {
      if (id == farmId && request == _weatherRequest) weatherError = e.message;
    } finally {
      if (request == _weatherRequest) {
        fetchingWeather = false;
        notifyListeners();
      }
    }
  }

  Future<void> select(String id) async {
    selected = id;
    _weatherRequest++;
    fetchingWeather = false;
    forecast = weatherByFarm[id]?['location'] == farm?['location']
        ? weatherByFarm[id]
        : null;
    weatherError = null;
    notifyListeners();
    await persist();
    if ((farm?['location'] ?? '').isNotEmpty) unawaited(weather());
  }

  Future<void> profile(Json data) => _save(() async {
    final current = _generation;
    final result = await api.call('/me', method: 'PATCH', body: data);
    if (current != _generation) return;
    user = result;
    if (data['language'] == language) _pendingLanguage = false;
    await persist();
    notifyListeners();
    if (data['notifications'] == true) unawaited(registerPush());
  });

  Future<void> saveFarm(Json input, {String? id}) => _save(() async {
    final current = _generation;
    final result = await api.call(
      id == null ? '/farms' : '/farms/$id',
      method: id == null ? 'POST' : 'PUT',
      body: input,
    );
    if (current != _generation) throw ApiError('Your session changed.', 401);
    if (id == null) {
      farms.add(result);
    } else {
      farms[farms.indexWhere((f) => f['_id'] == id)] = result;
    }
    await select(result['_id']);
  });

  Future<void> deleteFarm(String id) async {
    await api.call('/farms/$id', method: 'DELETE');
    weatherByFarm.remove(id);
    scans.removeWhere((r) => r['farm'] == id);
    farms.removeWhere((f) => f['_id'] == id);
    pending.removeWhere((a) => a['farm'] == id);
    activities.removeWhere((a) => a['farm'] == id);
    if (farmId == null) {
      fetchingWeather = false;
      _weatherRequest++;
      weatherError = null;
      forecast = null;
      selected = null;
      await persist();
      notifyListeners();
    } else {
      await select(farmId!);
    }
  }

  Future<void> log(String text, DateTime? reminder, {Json? fields}) async {
    final item = {
      'text': text,
      'farm': farmId,
      'date': DateTime.now().toUtc().toIso8601String(),
      ...?fields,
      'clientId':
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x100000000)}',
      if (reminder != null) 'remindAt': reminder.toUtc().toIso8601String(),
    };
    pending.insert(0, item);
    await persist();
    notifyListeners();
    await sync();
  }

  Future<void> changeTask(Json task, {Json? edits}) => _save(() async {
    if (task['_id'] == null) {
      if (busy) throw ApiError('Saving changes. Please wait.');
      conflicts.remove(task);
      pending.remove(task);
      if (edits != null) pending.add({...task, ...edits});
      await persist();
      notifyListeners();
      if (edits != null) await sync();
      return;
    }
    final current = _generation;
    try {
      final result = await api.call(
        '/farms/${task['farm']}/activities/${task['_id']}',
        method: edits == null ? 'DELETE' : 'PATCH',
        body: {'updatedAt': task['updatedAt'], ...?edits},
      );
      if (current != _generation) return;
      activities.removeWhere((a) => a['_id'] == task['_id']);
      if (result != null) activities.insert(0, result);
      await persist();
      notifyListeners();
    } on ApiError catch (e) {
      if (e.status == 409 || e.status == 404) await sync();
      rethrow;
    }
  });
  Future<void> updateScan(Json item, {Json? fields}) => _save(() async {
    final current = _generation;
    final result = await api.call(
      '/scans/${item['_id']}',
      method: fields == null ? 'DELETE' : 'PATCH',
      body: fields,
    );
    if (current != _generation) return;
    if (result == null) {
      scans.removeWhere(
        (r) => r['_id'] == item['_id'] || r['parent'] == item['_id'],
      );
    } else {
      final i = scans.indexWhere((r) => r['_id'] == item['_id']);
      if (i >= 0) scans[i] = result;
    }
    await persist();
    notifyListeners();
  });
  Future<Json> prices(Map<String, String> query) async {
    final current = _generation;
    final result = await api.call(
      '/markets?${Uri(queryParameters: query).query}',
    );
    if (current != _generation) throw ApiError('Your session changed.', 401);
    market = {...result as Json, 'query': query};
    await persist();
    notifyListeners();
    return market!;
  }

  Future<Json> scan(XFile file, {Json? fields}) async {
    final current = _generation;
    final Json result = await api.call('/scans', photo: file, body: fields);
    result.remove('candidates');
    if (current != _generation) throw ApiError('Your session changed.', 401);
    scans.insert(0, result);
    await persist();
    notifyListeners();
    return result;
  }

  Future<bool> olderChat() async {
    final current = _generation;
    final next = rows(await api.call('/chat?page=${chat.length ~/ 25 + 1}'));
    if (current != _generation) return false;
    final ids = chat.map((turn) => turn['_id']).toSet();
    chat.addAll(next.where((turn) => ids.add(turn['_id'])));
    notifyListeners();
    return next.length == 25;
  }

  Future<void> ask(String question) async {
    final current = _generation;
    final Json result = await api.call(
      '/chat',
      method: 'POST',
      body: {'question': question, 'language': language},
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
    _weatherRequest++;
    _generation++;
    _sync?.cancel();
    _tokens?.cancel();
    _messages?.cancel();
    api.client.close();
    super.dispose();
  }
}
