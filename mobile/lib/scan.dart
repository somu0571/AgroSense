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

final _guide = rootBundle
    .loadString('assets/guide.json')
    .then((s) => FarmState.rows(jsonDecode(s)));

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

const warning =
    'AI screening only. PlantVillage images differ from field conditions. Verify uncertain results with a local agricultural expert before acting.';

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  XFile? photo;
  bool scanning = false;
  Future<void> choose(ImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
    );
    if (file != null && mounted) setState(() => photo = file);
  }

  Future<void> analyze() async {
    final state = context.read<FarmState>();
    setState(() => scanning = true);
    try {
      final item = await state.scan(photo!);
      if (!mounted) return;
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
        Text('Leaf check', style: Theme.of(c).textTheme.headlineMedium),
        small,
        Text(
          'Screen a tomato, potato or bell pepper leaf.',
          style: TextStyle(color: muted(c)),
        ),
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
                      tooltip: 'Clear photo',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => setState(() => photo = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (scanning)
                  const ColoredBox(
                    color: Colors.black45,
                    child: Center(
                      child: CircularProgressIndicator(color: lime),
                    ),
                  ),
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
                        scanning
                            ? 'Comparing leaf patterns…'
                            : photo == null
                            ? 'Frame one leaf in daylight'
                            : 'Check focus and lighting',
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
            'Take a photo',
            Icons.photo_camera_outlined,
            () => choose(ImageSource.camera),
          ),
          small,
          OutlinedButton.icon(
            onPressed: () => runAction(c, () => choose(ImageSource.gallery)),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
        ] else ...[
          ActionButton(
            'Analyze leaf',
            Icons.document_scanner_outlined,
            scanning ? null : analyze,
          ),
          TextButton(
            onPressed: scanning ? null : () => setState(() => photo = null),
            child: const Text('Choose another photo'),
          ),
        ],
        gap,
        Text(
          state.offline ? 'Internet required. Reconnect to submit a photo.' : 'Use a plain background. Include the whole leaf and avoid shadows. Analysis requires internet.',
          style: TextStyle(color: muted(c)),
        ),
        small,
        Text(warning, style: TextStyle(color: muted(c), fontSize: 12)),
        const Section('Field resources'),
        Sheet(
          Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Mark(Icons.menu_book_outlined),
                title: const Text('Disease guide'),
                subtitle: const Text('Symptoms and prevention'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(c, const Guide()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Mark(Icons.history),
                title: const Text('Scan history'),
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
    final radius = math.min(s.width, s.height) * .37;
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

class ScanRow extends StatelessWidget {
  final Json scan;
  const ScanRow(this.scan, {super.key});
  @override
  Widget build(BuildContext c) {
    final label = scan['label'] as String;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Sheet(
        Row(
          children: [
            const Mark(Icons.eco_outlined),
            wide,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleOf(label),
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  Text(
                    '${cropOf(label)} · ${dateLabel(scan['createdAt'])}',
                    style: TextStyle(fontSize: 12, color: muted(c)),
                  ),
                ],
              ),
            ),
            Text(
              '${(scan['confidence'] * 100).toStringAsFixed(1)}%',
              style: TextStyle(fontWeight: FontWeight.w700, color: primary(c)),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
        onTap: () => open(c, ResultPage(scan)),
      ),
    );
  }
}

class History extends StatefulWidget {
  const History({super.key});
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  List<Json>? items;
  bool more = true;
  Future<void> loadMore() async {
    final state = context.read<FarmState>();
    final current = items ?? state.scans;
    final next = FarmState.rows(
      await state.api.call('/scans?page=${current.length ~/ 25 + 1}'),
    );
    if (mounted) {
      setState(() {
        items = [
          ...current,
          ...next.where((n) => !current.any((v) => v['_id'] == n['_id'])),
        ];
        more = next.length == 25;
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final rows = items ?? c.watch<FarmState>().scans;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan history')),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (rows.isEmpty)
              const Empty(
                Icons.eco_outlined,
                'No scans yet',
                'Your first result will appear here.',
              ),
            for (final scan in rows) ScanRow(scan),
            if (rows.length >= 25 && more)
              ActionButton('Load older scans', Icons.expand_more, loadMore),
          ],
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
    final label = item['label'] as String;
    final score = (item['confidence'] as num).toDouble();
    return Scaffold(
      appBar: AppBar(title: const Text('Screening result')),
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
            Sheet(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'POSSIBLE MATCH  /  ${cropOf(label).toUpperCase()}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: primary(c),
                      letterSpacing: 1.4,
                      fontSize: 11,
                    ),
                  ),
                  small,
                  Text(
                    titleOf(label),
                    style: Theme.of(c).textTheme.headlineMedium,
                  ),
                  gap,
                  LinearProgressIndicator(
                    value: score,
                    minHeight: 9,
                    borderRadius: curve,
                    color: fresh,
                  ),
                  small,
                  Text(
                    '${(score * 100).toStringAsFixed(1)}% model confidence',
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  if (score < .7)
                    const Text(
                      'Uncertain match. Try a sharper photo from another angle.',
                    ),
                  small,
                  const Text(
                    'The model always selects a class, even for unrelated photos. Check the crop and symptoms.',
                  ),
                ],
              ),
            ),
            gap,
            Sheet(
              const Text(warning),
              color: Theme.of(c).colorScheme.primaryContainer,
            ),
            gap,
            OutlinedButton.icon(
              onPressed: () => open(
                c,
                Scaffold(
                  appBar: AppBar(title: const Text('Discuss this scan')),
                  body: SafeArea(
                    child: Frame(
                      Assistant(
                        draft:
                            'My ${cropOf(label).toLowerCase()} leaf scan suggested "${titleOf(label)}". What should I check in the field before drawing a conclusion?',
                      ),
                    ),
                  ),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Ask about this result'),
            ),
            if (label.endsWith('healthy')) ...[
              const Section('Keep monitoring'),
              const Text(
                'A healthy-looking pattern cannot rule out pests or disease. Check both sides of leaves and watch for new symptoms.',
              ),
            ] else
              FutureBuilder<List<Json>>(
                future: _guide,
                builder: (c, snapshot) {
                  final guide = snapshot.data
                      ?.where((d) => d['labels'].contains(label))
                      .firstOrNull;
                  if (guide == null) return const SizedBox.shrink();
                  return Advice(guide);
                },
              ),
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
  String search = '';
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Disease guide')),
    body: Frame(
      FutureBuilder<List<Json>>(
        future: _guide,
        builder: (c, s) {
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = s.data!.where(
            (item) => '${item['name']} ${item['labels']} ${item['symptoms']}'
                .toLowerCase()
                .contains(search),
          );
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search crops, diseases or symptoms',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) =>
                    setState(() => search = v.trim().toLowerCase()),
              ),
              gap,
              if (entries.isEmpty)
                const Empty(
                  Icons.search_off,
                  'No matches',
                  'Try a crop or symptom.',
                ),
              for (final item in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Sheet(
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: Text(
                        item['name'],
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        (item['labels'] as List)
                            .cast<String>()
                            .map(cropOf)
                            .join(' · '),
                      ),
                      children: [Advice(item)],
                    ),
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
          ('symptoms', 'Symptoms'),
          ('cause', 'Possible cause'),
          ('prevention', 'Prevention'),
          ('care', 'What you can do'),
        ]) ...[Section(title), Text(entry[key])],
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
