import 'dart:async';
import 'dart:convert';
import 'dart:math' show Point;

import 'package:url_launcher/url_launcher.dart';

import 'shop.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

import 'farms.dart';
import 'field.dart';
import 'insights.dart';
import 'scan.dart';
import 'weather.dart';

LatLng? coordinates(String? value) {
  final parts = value?.split(',');
  if (parts == null || parts.length != 2) return null;
  final lat = double.tryParse(parts.first), lon = double.tryParse(parts.last);
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat.abs() > 90 ||
      lon.abs() > 180) {
    return null;
  }
  return LatLng(lat, lon);
}

String pointText(LatLng p) =>
    '${p.latitude.toStringAsFixed(6)}, ${p.longitude.toStringAsFixed(6)}';
Uri geocodeUri(String query, String key, bool hindi, {bool reverse = false}) =>
    Uri(
      scheme: 'https',
      host: 'api.maptiler.com',
      pathSegments: ['geocoding', '$query.json'],
      queryParameters: {
        'key': key,
        'language': hindi ? 'hi' : 'en',
        if (!reverse) 'limit': '5',
      },
    );

class FarmMap extends StatefulWidget {
  final bool picker;
  final String? initial, label;
  final bool saved, nearby;
  const FarmMap({
    super.key,
    this.picker = false,
    this.initial,
    this.label,
    this.saved = false,
    this.nearby = false,
  });
  @override
  State<FarmMap> createState() => _FarmMapState();
}

class _FarmMapState extends State<FarmMap> {
  final query = TextEditingController();
  final client = http.Client();
  MapLibreMapController? controller;
  Json? settings;
  LatLng? pin;
  String? place;
  bool loading = true,
      failed = false,
      searching = false,
      projecting = false,
      again = false;
  int sequence = 0;
  Timer? timer, debounce;
  StreamSubscription<Position>? gps;
  LatLng? device;
  final layers = <String>{'farms', 'saved'};
  final businesses = <String, List<Json>>{};
  final pending = <String>{};
  final searchFocus = FocusNode();
  final sheet = DraggableScrollableController();
  bool controls = false;
  String? style;
  int request = 0;
  List<Json> suggestions = [];
  static const services = {
    'shops': 'agricultural shop',
    'seeds': 'seed supplier',
    'fertilizer': 'fertilizer store',
    'pesticides': 'pesticide store',
    'equipment': 'farm equipment',
    'markets': 'agricultural market',
    'offices': 'agriculture office',
  };
  String layerName(BuildContext c, String key) => switch (key) {
    'farms' => c.l.farms,
    'saved' => c.tr('Saved locations', 'सहेजे गए स्थान'),
    'weather' => c.tr('Farm weather', 'खेत का मौसम'),
    'shops' => c.tr('Farm shops', 'कृषि दुकानें'),
    'seeds' => c.tr('Seeds', 'बीज'),
    'fertilizer' => c.tr('Fertilizers', 'खाद'),
    'pesticides' => c.tr('Pesticides', 'कीटनाशक'),
    'equipment' => c.tr('Equipment', 'उपकरण'),
    'markets' => c.tr('Markets', 'मंडी'),
    'offices' => c.tr('Agriculture offices', 'कृषि कार्यालय'),
    _ => c.tr('Marketplace sellers', 'विक्रेता'),
  };
  LatLng? anchor(FarmState s) =>
      pin ??
      device ??
      coordinates(s.farm?['location']) ??
      controller?.cameraPosition?.target;
  void focusChanged() {
    if (mounted) setState(() {});
  }

  Iterable<Json> get discover => businesses.entries
      .where((entry) => layers.contains(entry.key))
      .expand((entry) => entry.value);
  Map<String, Offset> positions = {};
  @override
  void initState() {
    super.initState();
    pin = coordinates(widget.initial);
    place = widget.label;
    searchFocus.addListener(focusChanged);
    if (widget.saved) layers.remove('farms');
    initMap();
  }

  @override
  void dispose() {
    timer?.cancel();
    gps?.cancel();
    debounce?.cancel();
    searchFocus.dispose();
    sheet.dispose();
    query.dispose();
    client.close();
    super.dispose();
  }

  Future<void> initMap() async {
    timer?.cancel();
    setState(() {
      settings = null;
      failed = false;
      loading = true;
      controller = null;
      positions = {};
    });
    try {
      final data = await context.read<FarmState>().api.call(
        '/map-config?platform=${kIsWeb ? 'web' : 'android'}',
      );
      if (!mounted) return;
      setState(() {
        settings = data;
        style ??= data['style'];
      });
      final state = context.read<FarmState>();
      if (widget.nearby ||
          pin == null && coordinates(state.farm?['location']) == null) {
        final region = (state.user?['region'] ?? '').toString();
        final town = (state.farm?['location'] ?? '').toString();
        final location = town.isNotEmpty ? town : region;
        if (pin == null &&
            location.isNotEmpty &&
            coordinates(location) == null &&
            data['geocoding'] == true) {
          unawaited(centerRegion(location));
        }
      }
      timer = Timer(const Duration(seconds: 22), () {
        if (mounted && loading) unavailable();
      });
    } catch (_) {
      if (mounted) unavailable();
    }
  }

  void unavailable() {
    setState(() {
      loading = false;
      failed = true;
      controller = null;
      settings = null;
    });
  }

  Map<String, LatLng> markers(FarmState s) => {
    if (layers.contains('saved'))
      for (final v in s.places)
        if (coordinates(v['point']) case final LatLng p)
          'saved:${v['point']}': p,
    for (final v in discover)
      if (coordinates(v['point']) case final LatLng p) v['key']: p,
    'device': ?device,
    if (layers.contains('farms'))
      for (final f in s.farms)
        if (coordinates(f['location']) case final LatLng p) f['_id']: p,
    'pin': ?pin,
  };
  Future<void> centerRegion(String town) async {
    try {
      final rows = await geocode(town);
      if (mounted && rows.isNotEmpty && pin == null && device == null) {
        final a = rows.first['center'];
        await choose(
          LatLng(a[1].toDouble(), a[0].toDouble()),
          name: rows.first['place_name'],
        );
        if (widget.nearby) refreshLayers();
      }
    } catch (_) {}
  }

  Future<void> project() async {
    final ctrl = controller;
    if (!mounted || ctrl == null || loading) return;
    if (projecting) {
      again = true;
      return;
    }
    projecting = true;
    try {
      final points = markers(context.read<FarmState>());
      if (points.isEmpty) {
        if (positions.isNotEmpty) setState(() => positions = {});
        return;
      }
      final mapped = await ctrl.toScreenLocationBatch(points.values);
      if (mounted && controller == ctrl && mapped.length == points.length) {
        setState(
          () => positions = {
            for (final (i, key) in points.keys.indexed)
              key: Offset(mapped[i].x.toDouble(), mapped[i].y.toDouble()),
          },
        );
      }
    } catch (_) {
      if (mounted && controller == ctrl) setState(() => positions = {});
    } finally {
      projecting = false;
      if (again) {
        again = false;
        unawaited(project());
      }
    }
  }

  Future<void> focusPoint(LatLng p, {double zoom = 14}) async {
    final ctrl = controller;
    if (ctrl == null || loading) return;
    final target = CameraUpdate.newLatLngZoom(p, zoom);
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        await ctrl.moveCamera(target);
      } else {
        await ctrl.animateCamera(
          target,
          duration: const Duration(milliseconds: 550),
        );
      }
      await project();
    } catch (_) {
      if (mounted) tell(context, context.l.mapDown);
    }
  }

  Future<List<Json>> geocode(
    String value, {
    bool reverse = false,
    LatLng? nearby,
  }) async {
    if (settings?['geocoding'] != true) return [];
    final response = await client
        .get(
          nearby == null
              ? geocodeUri(
                  value,
                  settings!['key'],
                  context.hindi,
                  reverse: reverse,
                )
              : Uri.https('api.maptiler.com', '/geocoding/$value.json', {
                  'key': settings!['key'],
                  'language': context.hindi ? 'hi' : 'en',
                  'types': 'poi',
                  'limit': '10',
                  'proximity': '${nearby.longitude},${nearby.latitude}',
                }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) throw const FormatException();
    return FarmState.rows(
      jsonDecode(utf8.decode(response.bodyBytes))['features'],
    );
  }

  Future<void> choose(LatLng p, {String? name, bool move = true}) async {
    final id = ++sequence;
    setState(() {
      pin = p;
      place = name;
      suggestions = [];
      searchFocus.unfocus();
      debounce?.cancel();
      request++;
    });
    if (sheet.isAttached && sheet.size < .32) {
      sheet.animateTo(
        .38,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
      );
    }
    unawaited(project());
    if (move) unawaited(focusPoint(p));
    if (name != null || settings?['geocoding'] != true) return;
    try {
      final results = await geocode(
        '${p.longitude},${p.latitude}',
        reverse: true,
      );
      if (mounted && id == sequence) {
        setState(() => place = results.firstOrNull?['place_name']);
      }
    } catch (_) {
      if (mounted && id == sequence) tell(context, context.l.mapDown);
    }
  }

  Future<void> search() async {
    FocusScope.of(context).unfocus();
    final text = query.text.trim();
    debounce?.cancel();
    request++;
    if (text.isNotEmpty) {
      unawaited(context.read<FarmState>().rememberSearch('map', text));
    }
    final point = coordinates(text);
    if (point != null) {
      await choose(point);
      return;
    }
    if (settings?['geocoding'] != true || text.isEmpty) {
      tell(context, context.l.badCoords);
      return;
    }
    setState(() => searching = true);
    try {
      final results = await geocode(text);
      if (!mounted) return;
      if (results.isEmpty) {
        tell(context, context.l.badPlace);
        return;
      }
      final row = await showModalBottomSheet<Json>(
        context: context,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final r in results)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(r['place_name']),
                  onTap: () => Navigator.pop(c, r),
                ),
            ],
          ),
        ),
      );
      if (row != null && mounted) {
        final a = row['center'];
        await choose(
          LatLng(a[1].toDouble(), a[0].toDouble()),
          name: row['place_name'],
        );
      }
    } catch (_) {
      if (mounted) tell(context, context.l.mapDown);
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const FormatException();
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        throw const FormatException();
      }
      final result = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 14),
        ),
      );
      if (!mounted) return;
      device = LatLng(result.latitude, result.longitude);
      await choose(device!, name: context.l.deviceLocation);
      if (!mounted) return;
      await gps?.cancel();
      gps =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(distanceFilter: 15),
          ).listen(
            (pos) {
              if (!mounted) return;
              setState(() => device = LatLng(pos.latitude, pos.longitude));
              project();
            },
            onError: (_) {
              if (mounted) tell(context, context.l.denied);
            },
          );
      refreshLayers();
    } catch (_) {
      if (mounted) tell(context, context.l.denied);
    }
  }

  Future<void> details(Json farm) async {
    final s = context.read<FarmState>();
    final p = coordinates(farm['location']);
    if (p != null) unawaited(focusPoint(p));
    await s.select(farm['_id']);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .76,
          child: Consumer<FarmState>(
            builder: (c, state, _) {
              final flags = accepted(
                state,
                '',
              ).where((a) => !a['label'].endsWith('healthy')).take(3);
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    farm['name'],
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  Text(
                    [
                      farm['location'] ?? '',
                      ...FarmState.rows(farm['crops'])
                          .map((v) => c.crop(v['name'])),
                    ].join(' · '),
                  ),
                  gap,
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(c);
                      await open(context, FarmEditor(farm: farm));
                      if (mounted) await project();
                    },
                    icon: const Icon(Icons.edit_location_alt_outlined),
                    label: Text(c.l.editFarm),
                  ),
                  gap,
                  WeatherCard(() => Navigator.pop(c)),
                  Section(c.l.recentScans),
                  if (flags.isEmpty) Text(c.l.emptyScans),
                  for (final v in flags) ScanRow(v),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void suggest(String text) {
    debounce?.cancel();
    final id = ++request;
    setState(() => suggestions = []);
    if (text.trim().length < 3 ||
        coordinates(text) != null ||
        settings?['geocoding'] != true) {
      return;
    }
    debounce = Timer(const Duration(milliseconds: 380), () async {
      try {
        final rows = await geocode(text.trim());
        if (mounted && id == request) setState(() => suggestions = rows);
      } catch (_) {}
    });
  }

  void refreshLayers() {
    for (final k in layers.toList()) {
      if (services.containsKey(k) || k == 'sellers') fetch(k);
    }
  }

  Future<void> fetch(String key) async {
    final s = context.read<FarmState>();
    final origin = anchor(s);
    if (origin == null || pending.contains(key)) return;
    setState(() => pending.add(key));
    try {
      final entries = <Json>[];
      if (key == 'sellers') {
        final data = await s.api.call(
          shopPath({
            'section': 'near',
            'lat': origin.latitude,
            'lon': origin.longitude,
            'size': 40,
          }),
        );
        final seen = <String>{};
        for (final row in FarmState.rows(data['items'])) {
          if (row['point'] == null ||
              !seen.add('${row['sellerId']}${row['point']}')) {
            continue;
          }
          entries.add({
            'name': row['seller'],
            'address': row['location'],
            'point': productPoint(row),
            'contact': row['contact'],
            'key': 'shop:${row['_id']}',
            'product': row,
            'distance': row['meters'] / 1000,
          });
        }
      } else {
        final rows = await geocode(services[key]!, nearby: origin);
        for (final row in rows) {
          final a = row['center'];
          if (a is! List || a.length < 2 || row['place_name'] == null) continue;
          final p = LatLng(a[1].toDouble(), a[0].toDouble());
          final km =
              Geolocator.distanceBetween(
                origin.latitude,
                origin.longitude,
                p.latitude,
                p.longitude,
              ) /
              1000;
          if (km > 100) continue;
          entries.add({
            'key': 'poi:$key:${row['id'] ?? pointText(p)}',
            'point': pointText(p),
            'name': row['text'] ?? row['place_name'],
            'address': row['place_name'],
            'distance': km,
            'contact': row['properties']?['phone'],
          });
        }
      }
      if (mounted) setState(() => businesses[key] = entries);
    } catch (_) {
      if (mounted) tell(context, context.l.mapDown);
    } finally {
      if (mounted) {
        setState(() => pending.remove(key));
        project();
      }
    }
  }

  Future<void> toggle(String key) async {
    setState(() {
      if (!layers.add(key)) layers.remove(key);
    });
    if (layers.contains(key) &&
        (services.containsKey(key) || key == 'sellers')) {
      await fetch(key);
    }
    if (mounted) project();
  }

  void styles() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final value in {
                settings!['style'] as String,
                'outdoor-v2',
                'satellite',
                'streets-v2',
              })
                ListTile(
                  leading: const Icon(Icons.layers_outlined),
                  title: Text(value),
                  selected: style == value,
                  onTap: () {
                    Navigator.pop(c);
                    if (style == value) return;
                    timer?.cancel();
                    setState(() {
                      style = value;
                      loading = true;
                      positions = {};
                      controller = null;
                    });
                    timer = Timer(const Duration(seconds: 22), () {
                      if (mounted && loading) {
                        style = null;
                        unavailable();
                      }
                    });
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> navigate(String coordinates) async {
    final v = coordinates.replaceAll(' ', '');
    final uri = Uri.parse('geo:$v?q=$v');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw 'Cannot open reference.';
    }
  }

  Widget entry(Json row) {
    final coords = row['point'] as String;
    final p = coordinates(coords)!;
    final phone = (row['contact'] ?? '').toString().replaceAll(
      RegExp(r'[^+0-9]'),
      '',
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Mark(Icons.place_outlined, size: 36),
      title: Text(row['name']),
      subtitle: Text(
        [
          if (row['distance'] != null)
            '${row['distance'].toStringAsFixed(1)} km',
          row['address'] ?? coords,
          if (phone.isNotEmpty) phone,
        ].join(' · '),
      ),
      onTap: () {
        choose(p, name: row['name']);
        if (sheet.isAttached) {
          sheet.animateTo(
            .35,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      },
      trailing: PopupMenuButton<String>(
        onSelected: (v) => runAction(context, () async {
          if (v == 'call') {
            if (!await launchUrl(Uri(scheme: 'tel', path: phone))) {
              throw 'Cannot open reference.';
            }
          } else if (v == 'shop') {
            await open(context, Shop(section: 'all', seller: row['product']));
          } else {
            await navigate(coords);
          }
        }),
        itemBuilder: (c) => [
          PopupMenuItem(value: 'go', child: Text(c.tr('Directions', 'रास्ता'))),
          if (phone.isNotEmpty)
            PopupMenuItem(
              value: 'call',
              child: Text(c.tr('Call', 'फ़ोन करें')),
            ),
          if (row['product'] != null)
            PopupMenuItem(value: 'shop', child: Text(sectionName(c, 'all'))),
        ],
      ),
    );
  }

  List<Widget> pins(FarmState s) {
    final points = markers(s);
    final groups = <List<String>>[];
    for (final e in positions.entries) {
      if (!e.value.isFinite || !points.containsKey(e.key)) continue;
      final group = groups
          .where(
            (g) =>
                !['device', 'pin'].contains(g.first) &&
                (positions[g.first]! - e.value).distance < 38,
          )
          .firstOrNull;
      if (group == null || ['device', 'pin'].contains(e.key)) {
        groups.add([e.key]);
      } else {
        group.add(e.key);
      }
    }
    return [
      for (final group in groups)
        Builder(
          builder: (c) {
            final key = group.first;
            final pos = positions[key]!;
            final isPin = key == 'pin',
                me = key == 'device',
                service = key.startsWith('poi:') || key.startsWith('shop:');
            return Positioned(
              left: pos.dx - 22,
              top: pos.dy - (me || group.length > 1 ? 22 : 42),
              child: GestureDetector(
                onTap: () async {
                  final p = points[key]!;
                  if (group.length > 1) {
                    final zoom = controller?.cameraPosition?.zoom ?? 12;
                    if (zoom < 18) {
                      await focusPoint(p, zoom: zoom + 2);
                      return;
                    }
                    await showModalBottomSheet<void>(
                      context: c,
                      builder: (d) => SafeArea(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final id in group)
                              ListTile(
                                title: Text(
                                  [...s.farms, ...s.places, ...discover]
                                          .where(
                                            (v) =>
                                                v['_id'] == id ||
                                                v['key'] == id ||
                                                'saved:${v['point']}' == id,
                                          )
                                          .firstOrNull?['name'] ??
                                      pointText(points[id]!),
                                ),
                                onTap: () {
                                  Navigator.pop(d);
                                  choose(points[id]!);
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                    return;
                  }
                  final f = s.farms.where((f) => f['_id'] == key).firstOrNull;
                  if (!widget.picker && f != null) {
                    details(f);
                    return;
                  }
                  final row = [...s.places, ...discover]
                      .where(
                        (v) => v['key'] == key || 'saved:${v['point']}' == key,
                      )
                      .firstOrNull;
                  choose(p, name: isPin ? place : row?['name']);
                },
                child: Appear(
                  key: ValueKey(key),
                  group.length > 1
                      ? CircleAvatar(
                          backgroundColor: forest,
                          foregroundColor: Colors.white,
                          radius: 22,
                          child: Text(group.length.toString()),
                        )
                      : Icon(
                          me
                              ? Icons.gps_fixed
                              : isPin
                              ? Icons.location_on
                              : service
                              ? Icons.storefront
                              : key.startsWith('saved:')
                              ? Icons.bookmark
                              : Icons.add_location_alt,
                          size: 44,
                          shadows: const [
                            Shadow(color: Colors.white, blurRadius: 7),
                          ],
                          color: me
                              ? Colors.blue
                              : isPin
                              ? const Color(0xffb34819)
                              : forest,
                        ),
                ),
              ),
            );
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final center =
        pin ??
        coordinates(s.farm?['location']) ??
        markers(s).values.firstOrNull;
    final coords = pin == null ? null : pointText(pin!);
    final saved = s.places.any((v) => v['point'] == coords);
    final cards = discover.toList()
      ..sort((a, b) => a['distance'].compareTo(b['distance']));
    final keyboard = MediaQuery.viewInsetsOf(c).bottom > 0;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (settings != null)
              MapLibreMap(
                key: ValueKey(style),
                styleString: Uri.https(
                  'api.maptiler.com',
                  '/maps/$style/style.json',
                  {'key': settings!['key']},
                ).toString(),
                initialCameraPosition: CameraPosition(
                  target: center ?? const LatLng(22.5, 79),
                  zoom: center == null ? 3.5 : 12,
                ),
                attributionButtonMargins: const Point(8, 140),
                logoViewMargins: const Point(8, 140),
                trackCameraPosition: true,
                onMapCreated: (ctrl) => controller = ctrl,
                onStyleLoadedCallback: () {
                  if (!mounted) return;
                  timer?.cancel();
                  setState(() => loading = false);
                  project();
                  if (widget.nearby) {
                    layers.add('sellers');
                    if (settings?['geocoding'] == true) layers.add('shops');
                    refreshLayers();
                  }
                },
                onMapClick: (_, p) => choose(p, move: false),
                onCameraMove: (_) => project(),
                onCameraIdle: project,
              ),
            if (loading)
              ColoredBox(
                color: Theme.of(c).scaffoldBackgroundColor,
                child: const SingleChildScrollView(child: DashboardSkeleton()),
              ),
            if (failed)
              Align(
                alignment: const Alignment(0, -.38),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Sheet(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(c.l.mapDown),
                        TextButton(onPressed: initMap, child: Text(c.l.retry)),
                      ],
                    ),
                  ),
                ),
              ),
            ...pins(s),
            if (!keyboard)
              Positioned(
                top: 85,
                right: 14,
                child: Column(
                  children: [
                    IconButton.filled(
                      tooltip: c.l.deviceLocation,
                      onPressed: locate,
                      icon: const Icon(Icons.my_location),
                    ),
                    if (controller != null) ...[
                      IconButton.filledTonal(
                        tooltip: c.tr('Map controls', 'नक्शा नियंत्रण'),
                        onPressed: () => setState(() => controls = !controls),
                        icon: const Icon(Icons.tune),
                      ),
                      if (controls) ...[
                        IconButton.filledTonal(
                          tooltip: c.tr('Map style', 'नक्शे की शैली'),
                          onPressed: styles,
                          icon: const Icon(Icons.layers_outlined),
                        ),
                        for (final delta in [1.0, -1.0])
                          IconButton.filledTonal(
                            onPressed: () => controller?.animateCamera(
                              CameraUpdate.zoomBy(delta),
                            ),
                            icon: Icon(delta > 0 ? Icons.add : Icons.remove),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
            if (!keyboard)
              DraggableScrollableSheet(
                controller: sheet,
                initialChildSize: widget.saved
                    ? .54
                    : widget.nearby
                    ? .41
                    : .32,
                minChildSize: .14,
                maxChildSize: .83,
                builder: (c, scroll) => Material(
                  elevation: 9,
                  color: Theme.of(c).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Theme.of(c).dividerColor,
                            borderRadius: curve,
                          ),
                        ),
                      ),
                      small,
                      if (coords != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                place ?? coords,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(c).textTheme.titleMedium,
                              ),
                            ),
                            if (!widget.picker) ...[
                              IconButton(
                                tooltip: c.tr('Save location', 'स्थान सहेजें'),
                                onPressed: () => runAction(c, () async {
                                  await s.togglePlace(place ?? coords, coords);
                                  if (mounted) project();
                                }),
                                icon: Icon(
                                  saved
                                      ? Icons.bookmark
                                      : Icons.bookmark_border,
                                ),
                              ),
                              IconButton(
                                tooltip: c.tr('Directions', 'रास्ता'),
                                onPressed: () =>
                                    runAction(c, () => navigate(coords)),
                                icon: const Icon(Icons.directions_outlined),
                              ),
                            ],
                            IconButton(
                              onPressed: () {
                                setState(() {
                                  sequence++;
                                  pin = null;
                                  place = null;
                                });
                                project();
                              },
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                        if (place != null) Text(coords),
                        FilledButton.icon(
                          icon: const Icon(Icons.pin_drop_outlined),
                          label: Text(widget.picker ? c.l.usePin : c.l.addFarm),
                          onPressed: () async {
                            if (widget.picker) {
                              Navigator.pop(c, coords);
                              return;
                            }
                            await open(c, FarmEditor(point: coords));
                            if (mounted) {
                              setState(() => pin = null);
                              project();
                            }
                          },
                        ),
                      ] else
                        Text(
                          c.l.choosePin,
                          style: Theme.of(c).textTheme.titleMedium,
                        ),
                      if (!widget.picker) ...[
                        SizedBox(
                          height: 56,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final key in [
                                'farms',
                                'saved',
                                'weather',
                                'sellers',
                                if (settings?['geocoding'] == true)
                                  ...services.keys,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: FilterChip(
                                    selected: layers.contains(key),
                                    label: Text(layerName(c, key)),
                                    onSelected: (_) => toggle(key),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (layers.contains('saved'))
                          for (final row in s.places) entry(row),
                        if (layers.contains('farms'))
                          for (final f in s.farms)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Mark(Icons.agriculture_outlined),
                              title: Text(f['name']),
                              subtitle: Text(f['location'] ?? ''),
                              onTap: () => details(f),
                            ),
                        if (layers.contains('weather'))
                          WeatherCard(() => open(c, const FarmEditor())),
                        if (layers.any(
                          (v) => v == 'sellers' || services.containsKey(v),
                        )) ...[
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              c.tr('Nearby results', 'आस-पास के नतीजे'),
                            ),
                            subtitle: Text(
                              c.tr(
                                'Within 100 km of the search point. Check business details before visiting.',
                                'खोज स्थान से 100 किमी तक। जाने से पहले पुष्टि करें।',
                              ),
                            ),
                            trailing: IconButton(
                              tooltip: c.l.refresh,
                              onPressed: refreshLayers,
                              icon: const Icon(Icons.refresh),
                            ),
                          ),
                          if (pending.isNotEmpty)
                            const Center(child: SyncLeaf())
                          else if (cards.isEmpty)
                            Text(
                              c.tr(
                                'No nearby results. Try another pin or layer.',
                                'कोई स्थान नहीं मिला। पिन या परत बदलें।',
                              ),
                            ),
                          for (final row in cards) entry(row),
                        ],
                        if (layers.contains('saved') && s.places.isEmpty)
                          Text(
                            c.tr(
                              'Select a point and tap the bookmark to save it.',
                              'स्थान चुनकर बुकमार्क दबाएँ।',
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Material(
                color: Theme.of(c).colorScheme.surface,
                elevation: 3,
                borderRadius: curve,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Row(
                      children: [
                        const BackButton(),
                        Expanded(
                          child: TextField(
                            controller: query,
                            focusNode: searchFocus,
                            textInputAction: TextInputAction.search,
                            onChanged: suggest,
                            decoration: InputDecoration(
                              hintText: c.l.findPlace,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              suffixIcon: searching
                                  ? const SyncLeaf()
                                  : IconButton(
                                      tooltip: c.l.findPlace,
                                      onPressed: search,
                                      icon: const Icon(Icons.search),
                                    ),
                            ),
                            onSubmitted: (_) => search(),
                          ),
                        ),
                      ],
                    ),
                    if (searchFocus.hasFocus &&
                        (suggestions.isNotEmpty || query.text.isEmpty))
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(c).height * .25,
                        ),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            if (query.text.isEmpty)
                              for (final value in s.recent['map'] ?? <String>[])
                                ListTile(
                                  leading: const Icon(Icons.history),
                                  title: Text(value),
                                  onTap: () {
                                    query.text = value;
                                    search();
                                  },
                                ),
                            for (final row in suggestions)
                              ListTile(
                                leading: const Icon(Icons.place_outlined),
                                title: Text(row['place_name']),
                                onTap: () {
                                  final a = row['center'];
                                  query.text = row['place_name'];
                                  s.rememberSearch('map', query.text);
                                  choose(
                                    LatLng(a[1].toDouble(), a[0].toDouble()),
                                    name: query.text,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
