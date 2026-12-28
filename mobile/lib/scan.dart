import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'assistant.dart';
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
  const Scanner({super.key, this.original});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  XFile? photo;
  bool scanning = false, picking = false;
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
      if (file != null && mounted) setState(() => photo = file);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> analyze() async {
    if (scanning || photo == null) return;
    final state = context.read<FarmState>();
    setState(() => scanning = true);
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
      final item = await state.scan(photo!, fields: fields);
      if (!mounted) return;
      if (original != null) {
        Navigator.pop(context);
        return;
      }
      await open(context, ResultPage(item, photo: photo));
      if (mounted) {
        setState(() => photo = null);
        await state.sync();
      }
    } finally {
      if (mounted) setState(() => scanning = false);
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
                      onPressed: () => setState(() => photo = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (scanning)
                  const ScanLoading()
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
            () => choose(ImageSource.camera),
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
            scanning ? null : analyze,
          ),
          TextButton(
            onPressed: scanning ? null : () => setState(() => photo = null),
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
                onTap: () => open(c, const History()),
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
    if (label == null) {
      return ListTile(
        leading: const Mark(Icons.image_search),
        title: Text(outcome(c, scan)),
        subtitle: Text(c.date(scan['createdAt'])),
        onTap: () => open(c, ResultPage(scan)),
      );
    }
    final healthy = label.endsWith('healthy');
    return InkWell(
      onTap: () => open(c, ResultPage(scan)),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Theme.of(c).dividerColor)),
        ),
        child: Row(
          children: [
            Mark(
              healthy ? Icons.eco_outlined : Icons.biotech_outlined,
              size: 40,
            ),
            wide,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    diseaseName(c, label),
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  Text(
                    '${c.crop(cropOf(label))} · ${c.date(scan['createdAt'])}',
                    style: TextStyle(color: muted(c), fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${(scan['confidence'] * 100).toStringAsFixed(1)}%',
              style: TextStyle(fontWeight: FontWeight.w700, color: primary(c)),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }
}

class History extends StatelessWidget {
  const History({super.key});
  @override
  Widget build(BuildContext c) {
    final rows = c.watch<FarmState>().scans;
    return Scaffold(
      appBar: AppBar(title: Text(c.l.scanHistory)),
      body: Frame(
        rows.isEmpty
            ? Empty(Icons.eco_outlined, c.l.emptyScans, c.l.firstResult)
            : ListView.builder(
                padding: const EdgeInsets.all(20),
                itemCount: rows.length,
                itemBuilder: (c, i) => ScanRow(rows[i]),
              ),
      ),
    );
  }
}

class ResultPage extends StatelessWidget {
  final Json item;
  final XFile? photo;
  const ResultPage(this.item, {this.photo, super.key});
  @override
  Widget build(BuildContext c) {
    final label = item['label'] as String?;
    final score = (item['confidence'] as num?)?.toDouble() ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(c.l.result)),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (photo != null) ...[
              ClipRRect(
                borderRadius: curve,
                child: _preview(photo!, height: 192),
              ),
              gap,
            ],
            if (label == null)
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Mark(Icons.image_search),
                    gap,
                    Text(
                      outcome(c, item),
                      style: Theme.of(c).textTheme.headlineSmall,
                    ),
                    small,
                    Text(guidance(c, item)),
                  ],
                ),
              )
            else
              Sheet(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                    LinearProgressIndicator(
                      value: score,
                      minHeight: 6,
                      borderRadius: curve,
                      color: score < .7 ? const Color(0xffdd9532) : fresh,
                    ),
                    small,
                    Text(
                      c.l.confidence((score * 100).toStringAsFixed(1)),
                      style: Theme.of(c).textTheme.titleMedium,
                    ),
                    if (score < .7) Text(c.l.uncertain),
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
            if (item['modelVersion'] != null)
              Text(
                item['modelVersion'],
                style: Theme.of(c).textTheme.bodySmall,
              ),
            if (item['_id'] != null) ...[
              if (item['photo'] == null) Text(c.l.noImage),
              small,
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
                    appBar: AppBar(title: Text(c.l.discuss)),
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
        for (final (key, title) in [
          ('symptoms', c.l.symptomsLabel),
          ('cause', c.l.causeLabel),
          ('prevention', c.l.preventionLabel),
          ('care', c.l.careLabel),
        ]) ...[Section(title), Text(c.hindi ? entry['hi'][key] : entry[key])],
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
