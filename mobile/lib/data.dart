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
const usbApiUrl = 'http://127.0.0.1:3000';
bool get serverSelectable =>
    _configuredApiUrl.isEmpty &&
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android;

String validatedEndpoint(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !(uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              ['127.0.0.1', '10.0.2.2', 'localhost'].contains(uri.host)))) {
    throw ApiError('Invalid server address.');
  }
  return uri.toString().replaceFirst(RegExp(r'/+$'), '');
}

String get apiUrl {
  if (_configuredApiUrl.isNotEmpty) {
    return _configuredApiUrl.replaceFirst(RegExp(r'/+$'), '');
  }
  if (kReleaseMode) {
    return kIsWeb && Uri.base.scheme == 'https' ? Uri.base.origin : '';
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

class ProductPhoto {
  final Uint8List bytes;
  final String format;
  ProductPhoto._(this.bytes, this.format);

  static Future<ProductPhoto> read(XFile file) async {
    const maxSize = 6 * 1024 * 1024;
    if (await file.length() > maxSize) {
      throw ApiError('Choose an image under 6 MB.', 413);
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > maxSize) {
      throw ApiError('Choose an image under 6 MB.', 413);
    }
    final format = switch (bytes) {
      [255, 216, 255, ...] => 'jpeg',
      [137, 80, 78, 71, 13, 10, 26, 10, ...] => 'png',
      [82, 73, 70, 70, _, _, _, _, 87, 69, 66, 80, ...] => 'webp',
      _ => throw ApiError('Choose a JPEG, PNG or WebP image.', 422),
    };
    return ProductPhoto._(bytes, format);
  }
}

String submissionId() =>
    base64Url.encode(List.generate(18, (_) => Random.secure().nextInt(256)));

class Api {
  String? token;
  String endpoint = apiUrl;
  final http.Client client;
  Api([http.Client? client]) : client = client ?? http.Client();
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? body,
    XFile? photo,
    List<ProductPhoto>? photos,
  }) async {
    if (endpoint.isEmpty) throw ApiError('Select a server before signing in.');
    final uri = Uri.parse('${validatedEndpoint(endpoint)}$path');
    final bearer = token;
    try {
      final http.BaseRequest req;
      if (photos != null) {
        if (photos.isEmpty || photos.length > 5) {
          throw ApiError('Choose one to five product photos.', 422);
        }
        req = http.MultipartRequest('POST', uri)
          ..fields.addAll({if (body != null) 'listing': jsonEncode(body)})
          ..files.addAll([
            for (final (index, image) in photos.indexed)
              http.MultipartFile.fromBytes(
                'image',
                image.bytes,
                filename: 'product-$index.${image.format}',
                contentType: http.MediaType('image', image.format),
              ),
          ]);
      } else if (photo != null) {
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
      req.followRedirects = false;
      if (bearer != null) req.headers['Authorization'] = 'Bearer $bearer';
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(
            Duration(
              seconds: photos != null
                  ? 35 * photos.length + 20
                  : photo == null && path != '/chat'
                  ? 18
                  : 55,
            ),
          );
      if (response.statusCode == 204) return null;
      if (response.statusCode >= 300 && response.statusCode < 400) {
        throw ApiError('Unexpected server response.', 502);
      }
      if (response.statusCode == 200 &&
          response.headers['content-type']?.startsWith('image/jpeg') == true) {
        return response.bodyBytes;
      }
      if (response.statusCode >= 400) {
        dynamic result;
        try {
          result = jsonDecode(utf8.decode(response.bodyBytes));
        } on FormatException {
          // A reverse proxy may return a plain-text or HTML error.
        }
        throw ApiError(
          result is Json && result['error'] is String
              ? result['error']
              : switch (response.statusCode) {
                  401 => 'Please sign in again.',
                  413 => 'Invalid upload or file too large.',
                  429 => 'Too many requests. Try again later.',
                  _ => 'Request failed',
                },
          response.statusCode,
        );
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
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

class GoogleAccountPicker {
  String? _audience;
  final _google = GoogleSignIn.instance;
  Future<String> authenticate(String audience) async {
    if (_audience != audience) {
      await _google.initialize(serverClientId: audience);
      _audience = audience;
    }
    if (!_google.supportsAuthenticate()) {
      throw ApiError('Google sign-in is not configured.', 503);
    }
    final account = await _google.authenticate();
    final token = account.authentication.idToken;
    if (token == null || token.isEmpty) {
      throw ApiError('Invalid Google sign-in.', 401);
    }
    return token;
  }

  Future<void> clear() async {
    if (_audience == null) return;
    try {
      await _google.signOut();
    } catch (_) {
      // Revocation of the Express session must not depend on Play Services.
    }
  }
}

class FarmState extends ChangeNotifier {
  FarmState({Api? api, Cache? cache, GoogleAccountPicker? identity})
    : api = api ?? Api(),
      identity = identity ?? GoogleAccountPicker(),
      cache = cache ?? Cache();
  final GoogleAccountPicker identity;
  final Api api;
  final Cache cache;
  bool loading = true, dark = false, offline = false, busy = false;
  Json? user, forecast, market;
  bool remember = true;
  String? activeThread;
  List<String> get preferences => {
    ...List<String>.from(user?['preferredCrops'] ?? []),
    for (final crop in rows(farm?['crops'])) crop['name'] as String,
  }.toList();
  final recent = <String, List<String>>{};
  Future<void> rememberSearch(String group, String text) async {
    if (text.trim().isEmpty) return;
    recent[group] = {text.trim(), ...?recent[group]}.take(8).toList();
    await persist();
  }

  Future<Uint8List> media(String path) async {
    final existing = _thumbnails.remove(path);
    final result = _thumbnails[path] =
        existing ?? api.call(path).then((v) => v as Uint8List);
    if (_thumbnails.length > 42) _thumbnails.remove(_thumbnails.keys.first);
    try {
      return await result;
    } catch (_) {
      _thumbnails.remove(path);
      rethrow;
    }
  }

  Future<void> setProduct(String id, String key, bool value) async {
    final generation = _generation;
    await api.call(
      '/products/$id/$key',
      method: 'PUT',
      body: {'enabled': value},
    );
    if (generation != _generation) return;
    final list = List<String>.from(user![key] ?? [])..remove(id);
    if (value) list.add(id);
    user![key] = list;
    await persist();
    notifyListeners();
  }

  Future<void> avatar(XFile file) async {
    final generation = _generation;
    await api.call('/me/image', photo: file);
    if (generation != _generation) return;
    _thumbnails.remove('/me/image');
    await sync();
  }

  List<Json> get places => rows(user?['places']);
  Future<void> togglePlace(String name, String point) async {
    final items = places;
    if (items.any((p) => p['point'] == point)) {
      items.removeWhere((p) => p['point'] == point);
    } else {
      items.add({'name': name, 'point': point});
    }
    await profile({'places': items});
  }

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
  final _thumbnails = <String, Future<Uint8List>>{};
  Future<Uint8List> image(String id, {bool thumb = false}) async {
    Future<Uint8List> fetch() async =>
        await api.call('/scans/$id/image?thumbnail=${thumb ? 1 : 0}')
            as Uint8List;
    if (!thumb) return fetch();
    final existing = _thumbnails.remove(id);
    final data = _thumbnails[id] = existing ?? fetch();
    if (_thumbnails.length > 32) _thumbnails.remove(_thumbnails.keys.first);
    try {
      return await data;
    } catch (_) {
      if (identical(_thumbnails[id], data)) _thumbnails.remove(id);
      rethrow;
    }
  }

  Future<void> configureServer(String value) async {
    if (!serverSelectable || user != null || api.token != null) {
      throw ApiError('Invalid server address.');
    }
    final address = validatedEndpoint(value);
    final probe = Api()..endpoint = address;
    try {
      final result = await probe.call('/health');
      if (result is! Json || result['ok'] != true) {
        throw ApiError('Unexpected server response.');
      }
    } finally {
      probe.client.close();
    }
    if (user != null || api.token != null) {
      throw ApiError('Your session changed.');
    }
    await cache.secure.write(key: 'endpoint', value: address);
    api.endpoint = address;
    problem = null;
    notifyListeners();
  }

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
      final saved = session == null ? null : jsonDecode(session) as Json;
      if (serverSelectable) {
        final server =
            await cache.secure.read(key: 'endpoint') ??
            saved?['endpoint'] ??
            apiUrl;
        api.endpoint = server == '' ? '' : validatedEndpoint(server);
      }
      if (saved != null && api.endpoint.isNotEmpty) {
        final sameServer = (saved['endpoint'] ?? apiUrl) == api.endpoint;
        final data = sameServer ? await cache.load(saved['id']) : null;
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
          for (final key in ['map', 'shop']) {
            recent[key] = List<String>.from(data['recent']?[key] ?? []);
          }
          lastSync = data['lastSync'];
          _pendingLanguage = data['pendingLanguage'] == true;
          if (data['forecast']?['provider'] == 'OpenWeather') {
            forecast = data['forecast'];
          }
          offline = true;
        } else {
          await cache.secure.delete(key: 'session');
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
      'endpoint': api.endpoint,
      'user': user,
      'pendingLanguage': _pendingLanguage,
      'farms': farms,
      'selected': selected,
      'forecast': forecast,
      'scans': scans,
      'weatherByFarm': weatherByFarm,
      'market': market,
      'recent': recent,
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
    final snapshot = await cache.load(owner);
    final old = (snapshot?['endpoint'] ?? apiUrl) == api.endpoint
        ? snapshot
        : null;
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
    if (!remember) {
      await cache.secure.delete(key: 'session');
    } else {
      await cache.secure.write(
        key: 'session',
        value: jsonEncode({
          'id': owner,
          'token': api.token,
          'endpoint': api.endpoint,
        }),
      );
    }
    await sync();
    unawaited(registerPush());
  }

  Future<void> google() async {
    final config = googleId.isEmpty ? await api.call('/auth/config') : null;
    final audience = googleId.isEmpty
        ? (config is Json ? config['googleWebClientId'] : null)
        : googleId.trim();
    if (audience is! String ||
        !RegExp(r'^[\w-]+\.apps\.googleusercontent\.com$').hasMatch(audience)) {
      throw ApiError('Google sign-in is not configured.', 503);
    }
    try {
      final token = await identity.authenticate(audience);
      await signIn('google', {'idToken': token});
    } on GoogleSignInException catch (error) {
      throw ApiError(switch (error.code) {
        GoogleSignInExceptionCode.canceled => 'Google sign-in canceled.',
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google sign-in is not configured.',
        _ => 'Google sign-in interrupted.',
      });
    }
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
    _thumbnails.clear();
    await identity.clear();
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
    activeThread = null;
    recent.clear();
    remember = true;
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
    _thumbnails.clear();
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
      _thumbnails.clear();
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
    if (result['status'] != 'uncertain_disease') result.remove('candidates');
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

  String newThread() => activeThread = base64Url.encode(
    List.generate(18, (_) => Random.secure().nextInt(256)),
  );
  Future<void> clearThread(String thread) async {
    final current = _generation;
    await api.call('/chat/$thread', method: 'DELETE');
    if (current != _generation) return;
    chat.removeWhere((row) => (row['thread'] ?? 'legacy') == thread);
    await persist();
    notifyListeners();
  }

  Future<void> ask(String question) async {
    final current = _generation;
    final Json result = await api.call(
      '/chat',
      method: 'POST',
      body: {
        'question': question,
        'language': language,
        if (activeThread != null) 'thread': activeThread,
      },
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
