part of 'farm_map.dart';

class MapPlace {
  final LatLng point;
  final String address;
  final String? id, phone;
  const MapPlace(this.point, this.address, {this.id, this.phone});

  static MapPlace? parse(Json row) {
    final geometry = row['geometry'];
    final center =
        row['center'] ??
        (geometry is Json && geometry['type'] == 'Point'
            ? geometry['coordinates']
            : null);
    if (center is! List || center.length < 2) return null;
    final point = coordinates('${center[1]},${center[0]}');
    if (point == null) return null;
    final full = row['place_name'];
    final address = full is String && full.trim().isNotEmpty
        ? full.trim()
        : [row['address'], row['text']].whereType<String>().join(' ').trim();
    if (address.isEmpty) return null;
    final props = row['properties'];
    return MapPlace(
      point,
      address,
      id: row['id']?.toString(),
      phone: props is Json ? props['phone']?.toString() : null,
    );
  }
}

enum SearchFailure { quota, timeout, network, unavailable }

class MapGeocoder {
  final http.Client client;
  final String key;
  MapGeocoder(this.client, this.key);

  final _active = <Uri, Future<List<MapPlace>>>{};
  DateTime? _blockedUntil;

  Future<List<MapPlace>> find(
    String text,
    bool hindi, {
    bool reverse = false,
    LatLng? nearby,
  }) {
    final uri = nearby == null
        ? geocodeUri(text, key, hindi, reverse: reverse)
        : Uri.https('api.maptiler.com', '/geocoding/$text.json', {
            'key': key,
            'language': hindi ? 'hi' : 'en',
            'types': 'poi',
            'limit': '10',
            'proximity': '${nearby.longitude},${nearby.latitude}',
          });
    return _active.putIfAbsent(
      uri,
      () => _fetch(uri).whenComplete(() {
        _active.remove(uri);
      }),
    );
  }

  Future<List<MapPlace>> _fetch(Uri uri) async {
    if (_blockedUntil?.isAfter(DateTime.now()) == true) {
      throw SearchFailure.quota;
    }
    try {
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 429) {
        final seconds =
            int.tryParse(response.headers['retry-after'] ?? '') ?? 30;
        _blockedUntil = DateTime.now().add(
          Duration(seconds: seconds.clamp(1, 3600)),
        );
        throw SearchFailure.quota;
      }
      if (response.statusCode != 200) throw SearchFailure.unavailable;
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Json || data['features'] is! List) {
        throw SearchFailure.unavailable;
      }
      final features = data['features'] as List;
      final seen = <String>{};
      final results = features
          .whereType<Json>()
          .map(MapPlace.parse)
          .whereType<MapPlace>()
          .where((p) => seen.add('${p.address} ${pointText(p.point)}'))
          .toList();
      if (features.isNotEmpty && results.isEmpty) {
        throw SearchFailure.unavailable;
      }
      return results;
    } on TimeoutException {
      throw SearchFailure.timeout;
    } on http.ClientException {
      throw SearchFailure.network;
    } on FormatException {
      throw SearchFailure.unavailable;
    }
  }
}

/// Owns typing, focus and results so keystrokes never invalidate the map.
class LocationSearch extends StatefulWidget {
  final MapGeocoder? geocoder;
  final void Function(LatLng, String?) onSelect;
  const LocationSearch({
    super.key,
    required this.geocoder,
    required this.onSelect,
  });

  @override
  State<LocationSearch> createState() => _LocationSearchState();
}

class _LocationSearchState extends State<LocationSearch> {
  final query = TextEditingController();
  final focus = FocusNode();
  Timer? debounce;
  int version = 0;
  bool busy = false, history = true;
  String? pending, completed, error;
  List<MapPlace> results = [];

  @override
  void initState() {
    super.initState();
    focus.addListener(focusChanged);
  }

  @override
  void didUpdateWidget(LocationSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.geocoder != widget.geocoder) {
      reset();
      if (focus.hasFocus) schedule();
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    focus.dispose();
    query.dispose();
    super.dispose();
  }

  String get text => query.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  void cancel() {
    debounce?.cancel();
    version++;
    pending = null;
    busy = false;
  }

  void reset() {
    cancel();
    completed = error = null;
    results = [];
  }

  void focusChanged() {
    if (!focus.hasFocus) {
      cancel();
      history = true;
    } else if (text.isNotEmpty && completed != text && pending != text) {
      schedule();
    }
    setState(() {});
  }

  void schedule() {
    cancel();
    error = null;
    if (text.length < 2 ||
        coordinates(text) != null ||
        widget.geocoder == null) {
      reset();
      return;
    }
    if (completed == text) return;
    busy = true;
    debounce = Timer(const Duration(milliseconds: 450), lookup);
  }

  void select(LatLng p, String? label) {
    final value = label ?? pointText(p);
    unawaited(context.read<FarmState>().rememberSearch('map', value));
    focus.unfocus();
    setState(() {
      reset();
      query.text = label == null ? value : value.split(',').first;
    });
    widget.onSelect(p, label);
  }

  Future<void> lookup() async {
    debounce?.cancel();
    final term = text;
    if (term.isEmpty) {
      focus.requestFocus();
      return;
    }
    final point = coordinates(term);
    if (point != null) {
      select(point, null);
      return;
    }
    if (pending == term || completed == term) return;
    final service = widget.geocoder;
    if (service == null) {
      setState(() => error = context.l.badCoords);
      return;
    }
    final id = ++version;
    setState(() {
      pending = term;
      busy = true;
      error = null;
    });
    try {
      final rows = await service.find(term, context.hindi);
      if (!mounted || id != version) return;
      results = rows;
      completed = term;
    } catch (e) {
      if (!mounted || id != version) return;
      completed = null;
      results = [];
      error = switch (e) {
        SearchFailure.quota => context.tr(
          'Search limit reached. Try again in a moment.',
          'खोज सीमा पूरी हुई। कुछ देर बाद फिर कोशिश करें।',
        ),
        SearchFailure.timeout => context.l.timeout,
        SearchFailure.network => context.tr(
          'Check your internet connection.',
          'इंटरनेट कनेक्शन जाँचें।',
        ),
        _ => context.tr(
          'Place search is unavailable.',
          'स्थान खोज उपलब्ध नहीं है।',
        ),
      };
    } finally {
      if (mounted && id == version) {
        setState(() {
          busy = false;
          pending = null;
        });
      }
    }
  }

  Widget highlighted(String label) {
    final i = label.toLowerCase().indexOf(text.toLowerCase());
    if (i < 0 || text.isEmpty || i + text.length > label.length) {
      return Text(label);
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: label.substring(0, i)),
          TextSpan(
            text: label.substring(i, i + text.length),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: primary(context),
            ),
          ),
          TextSpan(text: label.substring(i + text.length)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final recent = c.read<FarmState>().recent['map'] ?? <String>[];
    final empty = completed == text && results.isEmpty && !busy;
    final showHistory = text.isEmpty && history && recent.isNotEmpty;
    return TextFieldTapRegion(
      child: Material(
        color: Theme.of(c).colorScheme.surface,
        elevation: 5,
        borderRadius: curve,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const BackButton(),
                Expanded(
                  child: TextField(
                    controller: query,
                    focusNode: focus,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    onTapOutside: (_) => focus.unfocus(),
                    onEditingComplete: () {},
                    onChanged: (_) => setState(() {
                      history = false;
                      if (pending != text) schedule();
                    }),
                    onSubmitted: (_) => lookup(),
                    decoration: InputDecoration(
                      hintText: c.tr(
                        'Place or coordinates',
                        'स्थान या निर्देशांक',
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 16),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (query.text.isNotEmpty)
                  IconButton(
                    tooltip: c.tr('Clear search', 'खोज हटाएँ'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() {
                        reset();
                        history = false;
                        query.clear();
                      });
                      focus.requestFocus();
                    },
                  ),
                IconButton(
                  tooltip: c.l.findPlace,
                  icon: const Icon(Icons.search),
                  onPressed: () {
                    focus.requestFocus();
                    lookup();
                  },
                ),
              ],
            ),
            if (focus.hasFocus && busy)
              const LinearProgressIndicator(minHeight: 2),
            Flexible(
              child: AnimatedSize(
                duration: motion(c, 175),
                alignment: Alignment.topCenter,
                child:
                    !focus.hasFocus ||
                        !(showHistory ||
                            results.isNotEmpty ||
                            empty ||
                            error != null)
                    ? const SizedBox.shrink()
                    : ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: [
                          const Divider(height: 1),
                          if (showHistory)
                            for (final item in recent)
                              ListTile(
                                leading: const Icon(Icons.history),
                                title: Text(
                                  item,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  query.text = item;
                                  lookup();
                                },
                              ),
                          if (error != null || empty)
                            ListTile(
                              title: Text(error ?? c.l.badPlace),
                              trailing: error == null
                                  ? null
                                  : TextButton(
                                      onPressed: lookup,
                                      child: Text(c.l.retry),
                                    ),
                            ),
                          for (final row in results)
                            ListTile(
                              leading: Icon(
                                Icons.place_outlined,
                                color: primary(c),
                              ),
                              title: highlighted(row.address.split(',').first),
                              subtitle: !row.address.contains(',')
                                  ? null
                                  : Text(
                                      row.address
                                          .substring(
                                            row.address.indexOf(',') + 1,
                                          )
                                          .trim(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              onTap: () => select(row.point, row.address),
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
