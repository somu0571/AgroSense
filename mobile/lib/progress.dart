import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data.dart';
import 'ui.dart';

import 'field.dart';
import 'scan.dart';

class ScanPhoto extends StatefulWidget {
  final String id;
  final bool thumb;
  const ScanPhoto(this.id, {this.thumb = false, super.key});
  @override
  State<ScanPhoto> createState() => _ScanPhotoState();
}

class _ScanPhotoState extends State<ScanPhoto> {
  late Future<dynamic> bytes;
  void load() {
    bytes = context.read<FarmState>().image(widget.id, thumb: widget.thumb);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(ScanPhoto old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.thumb != widget.thumb) load();
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<dynamic>(
    future: bytes,
    builder: (c, s) {
      if (s.hasError) {
        return Center(
          child: IconButton(
            tooltip: c.l.loadImage,
            onPressed: () => setState(load),
            icon: const Icon(Icons.cloud_off_outlined),
          ),
        );
      }
      if (!s.hasData) return const Center(child: SyncLeaf());
      return Image.memory(
        s.data as Uint8List,
        fit: widget.thumb ? BoxFit.cover : BoxFit.contain,
        cacheWidth: widget.thumb ? 180 : null,
        gaplessPlayback: false,
        errorBuilder: (c, e, st) => const Icon(Icons.broken_image_outlined),
      );
    },
  );
}

class ProgressPage extends StatefulWidget {
  final Json item;
  const ProgressPage(this.item, {super.key});
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  double fraction = .5;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<FarmState>();
    final root = widget.item['parent'] ?? widget.item['_id'];
    final timeline =
        s.scans.where((i) => i['_id'] == root || i['parent'] == root).toList()
          ..sort((a, b) => a['createdAt'].compareTo(b['createdAt']));
    final pics = timeline.where((r) => r['photo'] != null).toList();
    final original = timeline.where((i) => i['_id'] == root).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(c.l.progressTitle)),
      body: Frame(
        ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (original != null)
              FilledButton.icon(
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(c.l.followUp),
                onPressed: () => open(
                  c,
                  Scaffold(
                    appBar: AppBar(title: Text(c.l.followUp)),
                    body: Frame(Scanner(original: original)),
                  ),
                ),
              ),
            gap,
            if (pics.isNotEmpty) ...[
              ClipRRect(
                borderRadius: curve,
                child: AspectRatio(
                  aspectRatio: 1.2,
                  child: LayoutBuilder(
                    builder: (c, size) => Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: Colors.black87,
                          child: ScanPhoto(pics.first['_id']),
                        ),
                        if (pics.length > 1) ...[
                          ClipRect(
                            clipper: _Reveal(fraction),
                            child: ColoredBox(
                              color: Colors.black87,
                              child: ScanPhoto(pics.last['_id']),
                            ),
                          ),
                          Positioned(
                            left: size.maxWidth * fraction - 1,
                            top: 0,
                            bottom: 0,
                            width: 2,
                            child: const ColoredBox(color: Colors.white),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (pics.length > 1) ...[
                Slider(
                  value: fraction,
                  onChanged: (v) => setState(() => fraction = v),
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(c.date(pics.first['createdAt'], time: true)),
                    Text(c.date(pics.last['createdAt'], time: true)),
                  ],
                ),
                small,
                Text(c.l.compareHint),
              ],
            ] else
              Text(c.l.noImage),
            Section(c.l.timeline),
            for (final row in timeline.reversed)
              Appear(
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Sheet(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            if (row['photo'] != null) ...[
                              SizedBox.square(
                                dimension: 62,
                                child: ScanPhoto(row['_id'], thumb: true),
                              ),
                              wide,
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.date(row['createdAt'], time: true)),
                                  Text(
                                    row['label'] == null
                                        ? outcome(c, row)
                                        : diseaseName(c, row['label']),
                                    style: Theme.of(c).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: c.l.remove,
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                if (await confirm(
                                      c,
                                      c.l.remove,
                                      c.l.removeScan,
                                    ) &&
                                    c.mounted) {
                                  final ok = await runAction(
                                    c,
                                    () => s.updateScan(row),
                                  );
                                  if (ok &&
                                      c.mounted &&
                                      (row['_id'] == root ||
                                          row['_id'] == widget.item['_id'])) {
                                    Navigator.pop(c, true);
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                        small,
                        Text(fieldLabel(c, row['observation'] ?? 'unknown')),
                        if ((row['treatment'] ?? '').isNotEmpty)
                          Text(
                            [
                              c.l.treatment,
                              c.date(row['treated']),
                              row['treatment'],
                            ].where((v) => v.isNotEmpty).join(' · '),
                          ),
                        if ((row['notes'] ?? '').isNotEmpty) Text(row['notes']),
                        TextButton.icon(
                          onPressed: () => editObservation(c, row),
                          icon: const Icon(Icons.edit_note),
                          label: Text(c.l.observations),
                        ),
                      ],
                    ),
                  ),
                ),
                key: ValueKey(row['_id']),
              ),
          ],
        ),
      ),
    );
  }
}

class _Reveal extends CustomClipper<Rect> {
  final double fraction;
  _Reveal(this.fraction);
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width * fraction, 0, size.width, size.height);
  @override
  bool shouldReclip(_Reveal old) => old.fraction != fraction;
}

Future<void> editObservation(BuildContext c, Json row) async {
  String treatment = row['treatment'] ?? '',
      notes = row['notes'] ?? '',
      observation = row['observation'] ?? 'unknown';
  String? date = row['treated'];
  final values = await showDialog<Json>(
    context: c,
    builder: (d) => StatefulBuilder(
      builder: (d, change) => AlertDialog(
        title: Text(c.l.observations),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                choices(
                  c.l.observations,
                  {
                    for (final v in ['unknown', 'better', 'same', 'worse'])
                      v: fieldLabel(c, v),
                  },
                  observation,
                  (v) => change(() => observation = v),
                ),
                gap,
                TextFormField(
                  initialValue: treatment,
                  maxLength: 500,
                  decoration: InputDecoration(labelText: c.l.treatment),
                  onChanged: (v) => treatment = v,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.l.treatmentDate),
                  subtitle: Text(c.date(date)),
                  onTap: () async {
                    final selected = await showDatePicker(
                      context: d,
                      firstDate: DateTime(1900),
                      lastDate: DateTime.now(),
                      initialDate: date == null ? DateTime.now() : local(date!),
                    );
                    if (selected != null && d.mounted) {
                      change(() => date = dayKey(selected));
                    }
                  },
                ),
                TextFormField(
                  initialValue: notes,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: InputDecoration(labelText: c.l.note),
                  onChanged: (v) => notes = v,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, {
              'treatment': treatment,
              'notes': notes,
              'observation': observation,
              'treated': ?date,
            }),
            child: Text(c.l.save),
          ),
        ],
      ),
    ),
  );
  if (values != null && c.mounted) {
    await runAction(
      c,
      () => c.read<FarmState>().updateScan(row, fields: values),
    );
  }
}
