import 'dart:async';
import 'dart:convert';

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
  final String? initial;
  const FarmMap({super.key, this.picker = false, this.initial});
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
  Timer? timer;
  Map<String, Offset> positions = {};
  @override
  void initState() {
    super.initState();
    pin = coordinates(widget.initial);
    initMap();
  }

  @override
  void dispose() {
    timer?.cancel();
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
      setState(() => settings = data);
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
    for (final f in s.farms)
      if (coordinates(f['location']) case final LatLng p) f['_id']: p,
    'pin': ?pin,
  };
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

  Future<void> focusPoint(LatLng p) async {
    final ctrl = controller;
    if (ctrl == null || loading) return;
    final target = CameraUpdate.newLatLngZoom(p, 14);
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

  Future<List<Json>> geocode(String value, {bool reverse = false}) async {
    if (settings?['geocoding'] != true) return [];
    final response = await client
        .get(
          geocodeUri(value, settings!['key'], context.hindi, reverse: reverse),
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
    });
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
      if (mounted) await choose(LatLng(result.latitude, result.longitude));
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

  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final center =
        pin ??
        coordinates(s.farm?['location']) ??
        markers(s).values.firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.farmMap),
        actions: [
          IconButton(
            tooltip: c.l.deviceLocation,
            onPressed: locate,
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: SafeArea(
        child: Frame(
          ListView(
            padding: const EdgeInsets.all(14),
            children: [
              TextField(
                controller: query,
                decoration: InputDecoration(
                  labelText: c.l.findPlace,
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
              small,
              if (failed)
                Sheet(
                  Column(
                    children: [
                      Text(c.l.mapDown),
                      TextButton(onPressed: initMap, child: Text(c.l.retry)),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: (MediaQuery.sizeOf(c).height * .48).clamp(280, 620),
                  child: ClipRRect(
                    borderRadius: curve,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (settings != null)
                          MapLibreMap(
                            styleString: Uri.https(
                              'api.maptiler.com',
                              '/maps/${settings!['style']}/style.json',
                              {'key': settings!['key']},
                            ).toString(),
                            initialCameraPosition: CameraPosition(
                              target: center ?? const LatLng(22.5, 79),
                              zoom: center == null ? 3.5 : 12,
                            ),
                            trackCameraPosition: true,
                            onMapCreated: (v) => controller = v,
                            onStyleLoadedCallback: () {
                              if (mounted) {
                                timer?.cancel();
                                setState(() => loading = false);
                                project();
                              }
                            },
                            onMapClick: (_, p) => choose(p, move: false),
                            onCameraMove: (_) => project(),
                            onCameraIdle: project,
                          ),
                        if (loading)
                          ColoredBox(
                            color: Theme.of(c).scaffoldBackgroundColor,
                            child: const SingleChildScrollView(
                              child: DashboardSkeleton(),
                            ),
                          ),
                        for (final e in positions.entries)
                          if (e.value.dx.isFinite && e.value.dy.isFinite)
                            Positioned(
                              left: e.value.dx - 22,
                              top: e.value.dy - 43,
                              child: GestureDetector(
                                onTap: () {
                                  final f = s.farms
                                      .where((f) => f['_id'] == e.key)
                                      .firstOrNull;
                                  if (f != null) {
                                    if (widget.picker) {
                                      choose(coordinates(f['location'])!);
                                    } else {
                                      details(f);
                                    }
                                  }
                                },
                                child: Appear(
                                  key: ValueKey(e.key),
                                  Icon(
                                    e.key == 'pin'
                                        ? Icons.location_on
                                        : Icons.add_location_alt,
                                    size: 44,
                                    shadows: const [
                                      Shadow(
                                        color: Colors.white,
                                        blurRadius: 6,
                                      ),
                                    ],
                                    color: e.key == 'pin'
                                        ? const Color(0xffaf4819)
                                        : forest,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              gap,
              Text(place ?? c.l.choosePin),
              if (pin != null) ...[
                Text(pointText(pin!), style: Theme.of(c).textTheme.titleMedium),
                small,
                FilledButton.icon(
                  icon: const Icon(Icons.pin_drop_outlined),
                  label: Text(widget.picker ? c.l.usePin : c.l.addFarm),
                  onPressed: () async {
                    if (widget.picker) {
                      Navigator.pop(c, pointText(pin!));
                      return;
                    }
                    await open(c, FarmEditor(point: pointText(pin!)));
                    if (mounted) {
                      setState(() => pin = null);
                      project();
                    }
                  },
                ),
              ],
              if (!widget.picker && s.farms.isNotEmpty) ...[
                gap,
                Text(c.l.pinFarm),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final f in s.farms)
                      ChoiceChip(
                        label: Text(f['name']),
                        selected: f['_id'] == s.farmId,
                        onSelected: (_) => details(f),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
