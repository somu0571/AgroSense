import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

// Render pixels from the decoded source, independent of display density and overlays.
Future<Uint8List> cropPixels(ui.Image image, Rect source) async {
  final recorder = ui.PictureRecorder();
  final edge = source.shortestSide.round().clamp(1, 1280);
  Canvas(recorder).drawImageRect(
    image,
    source,
    Rect.fromLTWH(0, 0, edge.toDouble(), edge.toDouble()),
    Paint()
      ..filterQuality = source.width == edge && source.height == edge
          ? FilterQuality.none
          : FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    final result = await picture.toImage(edge, edge);
    try {
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      result.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class CropPhoto extends StatefulWidget {
  const CropPhoto(this.image, {super.key});
  final ui.Image image;
  @override
  State<CropPhoto> createState() => _CropPhotoState();
}

class _CropPhotoState extends State<CropPhoto> {
  final transform = TransformationController();
  late final source = widget.image.clone();
  double edge = 0;
  double get scale => edge / math.min(source.width, source.height);
  double get width => source.width * scale;
  double get height => source.height * scale;
  void center() {
    transform.value = Matrix4.translationValues(
      (edge - width) / 2,
      (edge - height) / 2,
      0,
    );
  }

  @override
  void dispose() {
    source.dispose();
    transform.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final origin = transform.toScene(Offset.zero) / scale;
    final end = transform.toScene(Offset(edge, edge)) / scale;
    final result = await cropPixels(source, Rect.fromPoints(origin, end));
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(c.l.cropPhoto),
      actions: [
        IconButton(
          onPressed: center,
          icon: const Icon(Icons.restart_alt_rounded),
          tooltip: c.l.resetCrop,
        ),
      ],
    ),
    body: SafeArea(
      child: Frame(
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(c.l.cropHelp, style: Theme.of(c).textTheme.titleMedium),
            gap,
            AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (c, size) {
                  if (edge != size.maxWidth) {
                    edge = size.maxWidth;
                    center();
                  }
                  return ClipRRect(
                    borderRadius: curve,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        InteractiveViewer(
                          transformationController: transform,
                          constrained: false,
                          maxScale: 5,
                          child: RawImage(
                            image: source,
                            width: width,
                            height: height,
                            fit: BoxFit.fill,
                          ),
                        ),
                        IgnorePointer(
                          child: Stack(
                            children: [
                              for (final pos in [-1 / 3, 1 / 3]) ...[
                                Align(
                                  alignment: Alignment(pos, 0),
                                  child: const VerticalDivider(
                                    color: Colors.white60,
                                    width: 1,
                                  ),
                                ),
                                Align(
                                  alignment: Alignment(0, pos),
                                  child: const Divider(
                                    color: Colors.white60,
                                    height: 1,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            gap,
            ActionButton(c.l.cropPhoto, Icons.crop, save),
          ],
        ),
      ),
    ),
  );
}
