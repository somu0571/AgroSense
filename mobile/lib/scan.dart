import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'assistant.dart';
import 'crop.dart';
import 'data.dart';
import 'ui.dart';
import 'progress.dart';

// Cache the decoded entries, not an asynchronous operation tied to one view.
List<Json>? _entries;
Future<List<Json>> _readGuide() async {
  return _entries ??= FarmState.rows(
    jsonDecode(await rootBundle.loadString('assets/guide.json')),
  );
}

Widget _preview(XFile photo, {double? height}) => kIsWeb
    ? Image.network(photo.path, height: height, fit: BoxFit.contain)
    : Image.file(File(photo.path), height: height, fit: BoxFit.contain);

String cropOf(String label) =>
    label.startsWith('Pepper') ? 'Bell pepper' : label.split('_').first;
String titleOf(String label) {
  if (label.endsWith('healthy')) return 'Healthy pattern';
  final raw = label
      .replaceFirst(RegExp(r'^[^_]+_+bell_+|^[^_]+_+'), '')
      .replaceAll(RegExp('_+'), ' ')
      .replaceAll('YellowLeaf', 'Yellow leaf');
  return raw.replaceAll(
    'Spider mites Two spotted spider mite',
    'Two-spotted spider mites',
  );
}

String diseaseName(BuildContext c, String label) {
  if (label.endsWith('healthy')) return c.l.healthy;
  if (!c.hindi) return titleOf(label);
  final name = switch (label) {
    'Pepper__bell___Bacterial_spot' ||
    'Tomato_Bacterial_spot' => 'जीवाणु धब्बा',
    'Potato___Early_blight' || 'Tomato_Early_blight' => 'अगेती झुलसा',
    'Potato___Late_blight' || 'Tomato_Late_blight' => 'पछेती झुलसा',
    'Tomato_Leaf_Mold' => 'पत्ती की फफूँद',
    'Tomato_Septoria_leaf_spot' => 'सेप्टोरिया पत्ती धब्बा',
    'Tomato_Spider_mites_Two_spotted_spider_mite' =>
      'दो धब्बों वाली मकड़ी माइट',
    'Tomato__Target_Spot' => 'टारगेट धब्बा',
    'Tomato__Tomato_YellowLeaf__Curl_Virus' => 'पीला पत्ती मोड़क विषाणु',
    'Tomato__Tomato_mosaic_virus' => 'टमाटर मोज़ेक विषाणु',
    _ => null,
  };
  return name == null ? titleOf(label) : '$name · ${titleOf(label)}';
}

const warning =
    'AI screening only. PlantVillage images differ from field conditions. Verify uncertain results with a local agricultural expert before acting.';

class Scanner extends StatefulWidget {
  final Json? original;
  final VoidCallback? onHistory;
  final bool retake;
  const Scanner({
    super.key,
    this.original,
    this.onHistory,
    this.retake = false,
  });
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  @override
  void initState() {
    super.initState();
    if (widget.retake) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) runAction(context, () => choose(ImageSource.camera));
      });
    }
  }

  XFile? photo;
  Uint8List? cropped;
  bool failed = false;
  bool scanning = false, picking = false;
  void select(XFile? file) => setState(() {
    photo = file;
    cropped = null;
    failed = false;
  });
  Future<void> crop() async {
    if (photo == null || picking || scanning) return;
    setState(() => picking = true);
    ui.Image? image;
    try {
      final codec = await ui.instantiateImageCodec(await photo!.readAsBytes());
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      if (!mounted) return;
      final bytes = await open<Uint8List>(context, CropPhoto(image));
      if (mounted && bytes != null) {
        setState(() {
          cropped = bytes;
          failed = false;
        });
      }
    } finally {
      image?.dispose();
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> choose(ImageSource source) async {
    if (picking || scanning) return;
    setState(() => picking = true);
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (file != null && mounted) select(file);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> analyze() async {
    if (scanning || picking || photo == null) return;
    final state = context.read<FarmState>();
    setState(() => picking = true);
    try {
      final original = widget.original;
      final fields = <String, dynamic>{
        if (original != null) 'parent': original['_id'],
      };
      if (original?['declared'] == null) {
        final selected = await showModalBottomSheet<Json>(
          context: context,
          isScrollControlled: true,
          builder: (c) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Section(c.l.confirmCrop),
                  if (original == null)
                    for (final crop in FarmState.rows(state.farm?['crops']))
                      if (crop['_id'] != null)
                        ListTile(
                          leading: const Icon(Icons.grass),
                          title: Text(c.crop(crop['name'])),
                          subtitle: Text(state.farm!['name']),
                          onTap: () => Navigator.pop(c, {
                            'farm': state.farmId,
                            'cropId': crop['_id'],
                            'crop': crop['name'],
                          }),
                        ),
                  const Divider(),
                  for (final v in [
                    'Tomato',
                    'Potato',
                    'Bell pepper',
                    'Rice',
                    'other',
                    'unknown',
                  ])
                    ListTile(
                      title: Text(
                        v == 'other'
                            ? c.l.otherPlant
                            : v == 'unknown'
                            ? c.l.unsurePlant
                            : c.crop(v),
                      ),
                      onTap: () => Navigator.pop(c, {'crop': v}),
                    ),
                ],
              ),
            ),
          ),
        );
        if (selected == null || !mounted) return;
        fields.addAll(selected);
      }
      setState(() {
        scanning = true;
        failed = false;
      });
      final item = await state.scan(
        cropped == null
            ? photo!
            : XFile.fromData(cropped!, mimeType: 'image/png', name: 'leaf.png'),
        fields: fields,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => scanning = false);
      if (original != null) {
        Navigator.pop(context);
        return;
      }
      await open(context, ResultPage(item, photo: photo, cropped: cropped));
      if (mounted) {
        select(null);
        await state.sync();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          scanning = false;
          picking = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        Text(c.l.leafCheck, style: Theme.of(c).textTheme.headlineMedium),
        small,
        Text(c.l.leafHint, style: TextStyle(color: muted(c))),
        gap,
        AspectRatio(
          aspectRatio: 1.24,
          child: ClipRRect(
            borderRadius: curve,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [Color(0xff296a46), Color(0xff0c3526)],
                      radius: .75,
                    ),
                  ),
                ),
                if (photo == null)
                  CustomPaint(painter: _Leaf())
                else if (cropped != null)
                  Image.memory(cropped!, fit: BoxFit.contain)
                else
                  _preview(photo!),
                IgnorePointer(child: CustomPaint(painter: _Corners())),
                if (photo != null && !scanning)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: IconButton.filled(
                      tooltip: c.l.clearPhoto,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: picking ? null : () => select(null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (scanning)
                  const ScanLoading()
                else if (picking)
                  const ColoredBox(
                    color: Colors.black45,
                    child: Center(
                      child: IconTheme(
                        data: IconThemeData(color: lime),
                        child: SyncLeaf(size: 48),
                      ),
                    ),
                  )
                else
                  Align(
                    alignment: const Alignment(0, .83),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: curve,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 14,
                        ),
                        child: Text(
                          photo == null ? c.l.frame : c.l.focus,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        gap,
        if (photo == null) ...[
          ActionButton(
            c.l.camera,
            Icons.photo_camera_outlined,
            picking ? null : () => choose(ImageSource.camera),
          ),
          small,
          OutlinedButton.icon(
            onPressed: picking
                ? null
                : () => runAction(c, () => choose(ImageSource.gallery)),
            icon: picking
                ? const SyncLeaf()
                : const Icon(Icons.photo_library_outlined),
            label: Text(c.l.gallery),
          ),
        ] else ...[
          ActionButton(
            c.l.analyze,
            Icons.document_scanner_outlined,
            scanning || picking ? null : analyze,
          ),
          small,
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: picking ? null : () => runAction(c, crop),
                icon: const Icon(Icons.crop),
                label: Text(c.l.cropPhoto),
              ),
              OutlinedButton.icon(
                onPressed: picking
                    ? null
                    : () => runAction(c, () => choose(ImageSource.camera)),
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(c.l.retake),
              ),
            ],
          ),
          if (failed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  const OutcomeIcon(success: false),
                  wide,
                  Expanded(child: Text(c.l.photoCheck)),
                ],
              ),
            ),
          TextButton(
            onPressed: picking ? null : () => select(null),
            child: Text(c.l.changePhoto),
          ),
        ],
        gap,
        Text(
          state.offline ? c.l.photoOffline : c.l.photoTips,
          style: TextStyle(color: muted(c)),
        ),
        small,
        Text(c.l.warning, style: TextStyle(color: muted(c), fontSize: 12)),
        Section(c.l.resources),
        Sheet(
          Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Mark(Icons.menu_book_outlined),
                title: Text(c.l.guide),
                subtitle: Text(c.l.symptomPrevention),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const Guide()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Mark(Icons.history),
                title: Text(c.l.scanHistory),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onHistory ?? () => open(c, const History()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Corners extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = lime
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      c.save();
      c.translate(i.isOdd ? s.width : 0, i >= 2 ? s.height : 0);
      c.scale(i.isOdd ? -1 : 1, i >= 2 ? -1 : 1);
      c.drawPath(
        Path()
          ..moveTo(22, 52)
          ..lineTo(22, 34)
          ..quadraticBezierTo(22, 22, 34, 22)
          ..lineTo(52, 22),
        p,
      );
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Corners oldDelegate) => false;
}

class _Leaf extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final radius = math.min(s.width, s.height) * .34;
    c.translate(s.width / 2, s.height * .45);
    c.scale(radius / 100);
    c.rotate(.53);
    final brush = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xffd0f463), Color(0xff68c64e), Color(0xff248c4a)],
      ).createShader(const Rect.fromLTWH(-63, -100, 126, 200));
    final leaf = Path()
      ..moveTo(0, 79)
      ..cubicTo(-100, 40, -40, -71, 0, -99)
      ..cubicTo(53, -50, 97, 44, 0, 79);
    c.drawShadow(leaf, Colors.black, 12, true);
    c.drawPath(leaf, brush);
    brush
      ..shader = null
      ..color = const Color(0x33085c33);
    c.drawPath(
      Path()
        ..moveTo(0, 79)
        ..cubicTo(97, 44, 53, -50, 0, -99)
        ..quadraticBezierTo(12, 12, 0, 79),
      brush,
    );
    brush
      ..style = PaintingStyle.stroke
      ..color = const Color(0xa9e5ffad)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    c.drawPath(
      Path()
        ..moveTo(-5, 103)
        ..quadraticBezierTo(10, 0, 0, -86),
      brush,
    );
    brush.strokeWidth = 1.5;
    for (int i = 0; i < 6; i++) {
      final y = 61.0 - i * 21;
      final w = 44.0 - (i - 2) * (i - 2) * 2;
      for (final side in [-1, 1]) {
        c.drawPath(
          Path()
            ..moveTo(3, y)
            ..quadraticBezierTo(side * w * .6, y - 12, side * w, y - 33),
          brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Leaf oldDelegate) => false;
}

String outcome(BuildContext c, Json scan) => switch (scan['status']) {
  'unsupported_crop' => c.l.unsupportedPlant,
  'unusable' => c.l.unusable,
  'non_plant' => c.l.nonPlant,
  'uncertain_disease' => c.l.ambiguous,
  _ => c.l.inconclusive,
};
String guidance(BuildContext c, Json scan) => switch (scan['reason']) {
  'rice' => c.l.riceWarning,
  'unsupported' => c.l.unsupportedNote,
  'resolution' => c.l.tooSmall,
  'dark' || 'exposure' => c.l.tooDark,
  'blur' => c.l.blurry,
  'crop_mismatch' => c.l.mismatch,
  'atypical' => c.l.atypical,
  'uncalibrated' => c.l.uncalibrated,
  'no_foliage' => c.l.photoTips,
  'ambiguous' => c.l.warning,
  _ => c.l.confirmLeaf,
};

class ScanRow extends StatelessWidget {
  final Json scan;
  const ScanRow(this.scan, {super.key});
  @override
  Widget build(BuildContext c) {
    final label = scan['label'] as String?;
    final score = scan['confidence'] as num?;
    final crop = label == null ? scan['declared'] : cropOf(label);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Sheet(
        Row(
          children: [
            if (scan['photo'] != null && scan['_id'] != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: SizedBox.square(
                  dimension: 52,
                  child: ScanPhoto(scan['_id'], thumb: true),
                ),
              )
            else
              Mark(
                label == null
                    ? Icons.image_search
                    : label.endsWith('healthy')
                    ? Icons.eco_outlined
                    : Icons.biotech_outlined,
              ),
            wide,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label == null ? outcome(c, scan) : diseaseName(c, label),
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  Text(
                    [
                      if (crop != null && !['unknown', 'other'].contains(crop))
                        c.crop(crop),
                      if (label != null && score != null)
                        '${(score * 100).toStringAsFixed(1)}%',
                    ].join('  ·  '),
                    style: TextStyle(
                      color: primary(c),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (scan['createdAt'] != null)
                    Text(
                      c.date(scan['createdAt'], time: true),
                      style: TextStyle(color: muted(c), fontSize: 12),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20),
          ],
        ),
        padding: 14,
        onTap: () => open(c, ResultPage(scan)),
      ),
    );
  }
}

enum ScanFilter { all, healthy, disease, other }

class History extends StatefulWidget {
  final VoidCallback? onDetect;
  final bool savedOnly;
  const History({super.key, this.onDetect, this.savedOnly = false});
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  final input = TextEditingController();
  ScanFilter filter = ScanFilter.all;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final state = c.watch<FarmState>();
    final search = input.text.trim().toLowerCase();
    final rows = state.scans.where((item) {
      if (widget.savedOnly && item['saved'] != true) return false;
      final label = item['label'] as String?;
      final category = label == null
          ? ScanFilter.other
          : label.endsWith('healthy')
          ? ScanFilter.healthy
          : ScanFilter.disease;
      if (filter != ScanFilter.all && category != filter) return false;
      if (search.isEmpty) return true;
      return [
        if (label != null) ...[
          label,
          titleOf(label),
          diseaseName(c, label),
          cropOf(label),
          c.crop(cropOf(label)),
        ] else
          outcome(c, item),
        if (item['declared'] != null) c.crop(item['declared']),
        item['notes'],
        item['treatment'],
        c.date(item['createdAt']),
      ].whereType<String>().join(' ').toLowerCase().contains(search);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.savedOnly
              ? c.tr('Saved scans', 'सहेजी गई जाँच')
              : c.l.scanHistory,
        ),
        actions: [
          IconButton(
            tooltip: c.l.refresh,
            onPressed: state.busy ? null : state.sync,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Frame(
        RefreshIndicator(
          onRefresh: state.sync,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (state.scans.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                    child: Column(
                      children: [
                        TextField(
                          controller: input,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: c.l.scanSearch,
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: input.text.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear),
                                    onPressed: () => setState(input.clear),
                                  ),
                          ),
                        ),
                        small,
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(
                            spacing: 6,
                            children: [
                              for (final f in ScanFilter.values)
                                ChoiceChip(
                                  showCheckmark: false,
                                  label: Text(
                                    [
                                      c.l.allChecks,
                                      c.l.healthyCount,
                                      c.l.matches,
                                      c.l.unresolved,
                                    ][f.index],
                                  ),
                                  selected: filter == f,
                                  onSelected: (_) => setState(() => filter = f),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (state.scans.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        if (state.busy)
                          const DashboardSkeleton()
                        else ...[
                          const FarmArt(height: 160),
                          gap,
                          Text(
                            c.l.emptyScans,
                            style: Theme.of(c).textTheme.titleLarge,
                          ),
                          small,
                          Text(c.l.firstResult),
                          gap,
                          FilledButton.icon(
                            icon: const Icon(Icons.center_focus_strong),
                            label: Text(c.l.startScan),
                            onPressed:
                                widget.onDetect ??
                                () => open(
                                  c,
                                  Scaffold(
                                    appBar: AppBar(title: Text(c.l.detect)),
                                    body: const Frame(Scanner()),
                                  ),
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else if (rows.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Empty(
                      Icons.search_off,
                      c.l.noMatches,
                      c.l.noResults,
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, i) =>
                        ScanRow(rows[i], key: ValueKey(rows[i]['_id'] ?? i)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ResultPage extends StatelessWidget {
  final Json item;
  final XFile? photo;
  final Uint8List? cropped;
  const ResultPage(this.item, {this.photo, this.cropped, super.key});
  @override
  Widget build(BuildContext c) {
    final label = item['label'] as String?;
    final saved =
        item['_id'] != null &&
        c.watch<FarmState>().scans.any(
          (row) => row['_id'] == item['_id'] && row['saved'] == true,
        );
    final alternatives = item['status'] == 'uncertain_disease'
        ? FarmState.rows(item['candidates'])
        : <Json>[];
    void again(bool camera) => open(
      c,
      Scaffold(
        appBar: AppBar(title: Text(c.l.detect)),
        body: SafeArea(child: Frame(Scanner(retake: camera))),
      ),
    );
    final score = (item['confidence'] as num?)?.toDouble();
    return Scaffold(
      appBar: AppBar(
        title: Text(c.l.result),
        actions: [
          if (item['_id'] != null)
            IconButton(
              tooltip: saved
                  ? c.tr('Remove bookmark', 'बुकमार्क हटाएँ')
                  : c.tr('Save result', 'नतीजा सहेजें'),
              icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
              onPressed: () => runAction(c, () async {
                await c.read<FarmState>().updateScan(
                  item,
                  fields: {'saved': !saved},
                );
                if (c.mounted) {
                  tell(
                    c,
                    saved
                        ? c.tr('Bookmark removed', 'बुकमार्क हटाया')
                        : c.tr(
                            'Saved to your profile',
                            'प्रोफ़ाइल में सहेजा गया',
                          ),
                  );
                }
              }),
            ),
          if (item['_id'] != null)
            IconButton(
              tooltip: c.l.remove,
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final state = c.read<FarmState>();
                if (await confirm(c, c.l.remove, c.l.removeScan) && c.mounted) {
                  final ok = await runAction(c, () => state.updateScan(item));
                  if (ok && c.mounted) Navigator.pop(c);
                }
              },
            ),
        ],
      ),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (photo != null ||
                (item['photo'] != null && item['_id'] != null)) ...[
              ClipRRect(
                borderRadius: curve,
                child: ColoredBox(
                  color: const Color(0xff10291d),
                  child: SizedBox(
                    height: (MediaQuery.sizeOf(c).height * .34).clamp(216, 360),
                    child: InteractiveViewer(
                      maxScale: 4,
                      child: cropped != null
                          ? Image.memory(cropped!, fit: BoxFit.contain)
                          : photo != null
                          ? _preview(photo!)
                          : ScanPhoto(item['_id']),
                    ),
                  ),
                ),
              ),
              gap,
            ],
            if (item['createdAt'] != null) ...[
              Text(
                '${c.l.scanTime} · ${c.date(item['createdAt'], time: true)}',
                style: TextStyle(color: muted(c)),
              ),
              small,
            ],
            if (label == null)
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OutcomeIcon(success: false),
                    gap,
                    Text(
                      outcome(c, item),
                      style: Theme.of(c).textTheme.headlineSmall,
                    ),
                    small,
                    Text(guidance(c, item)),
                    if (alternatives.isNotEmpty) ...[
                      gap,
                      Text(
                        c.tr(
                          'Possible matches · ${item['crop']}',
                          'संभावित मिलान · ${c.crop(item['crop'])}',
                        ),
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      Text(
                        c.tr(
                          'These model scores need expert review.',
                          'विशेषज्ञ से इन अनुमानों की पुष्टि कराएँ।',
                        ),
                      ),
                      for (final v in alternatives.take(3))
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            children: [
                              Expanded(child: Text(diseaseName(c, v['label']))),
                              wide,
                              Text(
                                '${(v['confidence'] * 100).toStringAsFixed(1)}%',
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              )
            else
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OutcomeIcon(success: true),
                    small,
                    Text(
                      c.l.match(c.crop(cropOf(label)).toUpperCase()),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: primary(c),
                        letterSpacing: 1.4,
                        fontSize: 11,
                      ),
                    ),
                    small,
                    Text(
                      diseaseName(c, label),
                      style: Theme.of(c).textTheme.headlineMedium,
                    ),
                    gap,
                    if (score != null) ...[
                      TweenAnimationBuilder<double>(
                        duration: motion(c, 550),
                        curve: Curves.easeOut,
                        tween: Tween(begin: 0, end: score),
                        builder: (_, v, _) => LinearProgressIndicator(
                          value: v,
                          minHeight: 6,
                          borderRadius: curve,
                          color: score < .7 ? const Color(0xffdd9532) : fresh,
                        ),
                      ),
                      small,
                      Text(
                        c.l.confidence((score * 100).toStringAsFixed(1)),
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      if (score < .7) Text(c.l.uncertain),
                    ],
                    small,
                    Text(c.l.closedSet),
                  ],
                ),
              ),
            gap,
            Sheet(
              Text(c.l.warning),
              color: Theme.of(c).colorScheme.primaryContainer,
            ),
            gap,
            if (item['qualityHints'] != null) ...[
              Text(
                c.tr('Photo check', 'फ़ोटो की जाँच'),
                style: Theme.of(c).textTheme.titleMedium,
              ),
              small,
              if (item['qualityHints'].contains('borders'))
                Text(
                  c.tr(
                    'A border may be covering the photo. Upload the original instead of a screenshot.',
                    'किनारा दिखाई दे रहा है। स्क्रीनशॉट की जगह मूल फ़ोटो लें।',
                  ),
                ),
              if (item['qualityHints'].contains('background'))
                Text(
                  c.tr(
                    'The background may interfere. Crop closely around one leaf in even daylight.',
                    'एक पत्ती को दिन की रोशनी में पास से फ़्रेम करें।',
                  ),
                ),
              if (item['qualityHints'].isEmpty)
                Text(
                  ['unusable', 'non_plant'].contains(item['status'])
                      ? c.l.photoTips
                      : c.tr(
                          'Passed basic size, lighting and sharpness checks.',
                          'आकार, रोशनी और स्पष्टता की शुरुआती जाँच सफल।',
                        ),
                ),
              gap,
            ],
            FilledButton.icon(
              onPressed: () => again(true),
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(c.l.retake),
            ),
            small,
            OutlinedButton.icon(
              onPressed: () => again(false),
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text(c.tr('Scan another leaf', 'दूसरी पत्ती जाँचें')),
            ),
            gap,
            if (item['modelVersion'] != null)
              ExpansionTile(
                title: Text(c.tr('Technical details', 'तकनीकी जानकारी')),
                children: [
                  ListTile(
                    title: Text(item['modelVersion']),
                    subtitle: Text(
                      [
                        if (item['policyVersion'] != null)
                          'Policy ${item['policyVersion']}',
                        if (item['reason'] != null) item['reason'],
                      ].join(' · '),
                    ),
                  ),
                ],
              ),
            if (item['_id'] != null) ...[
              if (item['photo'] == null && photo == null) Text(c.l.noImage),
              small,
              if (label != null && item['parent'] == null)
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final removed = await open<bool>(c, ProgressPage(item));
                    if (removed == true && c.mounted) Navigator.pop(c);
                  },
                  icon: const Icon(Icons.compare_outlined),
                  label: Text(c.l.progressTitle),
                ),
              gap,
            ],
            if (label != null) ...[
              OutlinedButton.icon(
                onPressed: () => open(
                  c,
                  Scaffold(
                    appBar: AppBar(toolbarHeight: 40),
                    body: SafeArea(
                      child: Frame(
                        Assistant(
                          draft: c.l.draft(
                            c.crop(cropOf(label)).toLowerCase(),
                            diseaseName(c, label),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(c.l.askResult),
              ),
              if (label.endsWith('healthy')) ...[
                Section(c.l.monitor),
                Text(c.l.healthyNote),
              ] else
                FutureBuilder<List<Json>>(
                  future: _readGuide(),
                  builder: (c, snapshot) {
                    if (snapshot.hasError) return Text(c.l.generic);
                    if (!snapshot.hasData) {
                      return const Center(child: SyncLeaf());
                    }
                    final guide = snapshot.data
                        ?.where((d) => d['labels'].contains(label))
                        .firstOrNull;
                    if (guide == null) return const SizedBox.shrink();
                    return Advice(guide);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class Guide extends StatefulWidget {
  const Guide({super.key});
  @override
  State<Guide> createState() => _GuideState();
}

class _GuideState extends State<Guide> {
  late final _guide = _readGuide();
  String search = '';
  String? selectedCrop;
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(c.l.guide)),
    body: Frame(
      FutureBuilder<List<Json>>(
        future: _guide,
        builder: (c, s) {
          if (s.hasError) return Center(child: Text(c.l.generic));
          if (!s.hasData) {
            return const Center(child: SyncLeaf(size: 36));
          }
          final entries = s.data!.where(
            (item) =>
                (selectedCrop == null ||
                    (item['labels'] as List)
                        .cast<String>()
                        .map(cropOf)
                        .contains(selectedCrop)) &&
                '${item['name']} ${item['labels']} ${item['symptoms']} ${item['hi']} ${(item['labels'] as List).cast<String>().map(cropOf).map(c.crop).join(' ')}'
                    .toLowerCase()
                    .contains(search),
          );
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                decoration: InputDecoration(
                  hintText: c.l.search,
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) =>
                    setState(() => search = v.trim().toLowerCase()),
              ),
              gap,
              Wrap(
                spacing: 6,
                children: [
                  for (final crop in [null, 'Tomato', 'Potato', 'Bell pepper'])
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(crop == null ? c.l.allCrops : c.crop(crop)),
                      selected: selectedCrop == crop,
                      onSelected: (_) => setState(() => selectedCrop = crop),
                    ),
                ],
              ),
              gap,
              if (entries.isEmpty)
                Empty(Icons.search_off, c.l.noMatches, c.l.tryCrop),
              for (final item in entries)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Theme.of(c).dividerColor),
                    ),
                  ),
                  child: ExpansionTile(
                    key: ValueKey(item['name']),
                    childrenPadding: const EdgeInsets.only(bottom: 18),
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(
                      c.hindi
                          ? "${item['hi']['name']} · ${item['name']}"
                          : item['name'],
                      style: Theme.of(c).textTheme.titleMedium,
                    ),
                    subtitle: Text(
                      (item['labels'] as List)
                          .cast<String>()
                          .map(cropOf)
                          .map(c.crop)
                          .join(' · '),
                    ),
                    children: [Advice(item)],
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class Advice extends StatelessWidget {
  final Json entry;
  const Advice(this.entry, {super.key});
  @override
  Widget build(BuildContext c) {
    final link = Uri.parse(entry['source']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, title, icon) in [
          ('symptoms', c.l.symptomsLabel, Icons.search_rounded),
          ('cause', c.l.causeLabel, Icons.biotech_outlined),
          ('care', c.l.careLabel, Icons.healing_outlined),
          ('prevention', c.l.preventionLabel, Icons.shield_outlined),
        ]) ...[
          small,
          Sheet(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Mark(icon, size: 36),
                    wide,
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                small,
                Text(c.hindi ? entry['hi'][key] : entry[key]),
              ],
            ),
          ),
        ],
        gap,
        OutlinedButton.icon(
          onPressed: () => runAction(c, () async {
            if (!await launchUrl(link, mode: LaunchMode.externalApplication)) {
              throw 'Cannot open reference.';
            }
          }),
          icon: const Icon(Icons.open_in_new),
          label: Text(
            link.host.contains('umn')
                ? 'UMN Extension'
                : link.host.contains('ucanr')
                ? 'UC IPM'
                : 'UF/IFAS Extension',
          ),
        ),
      ],
    );
  }
}
