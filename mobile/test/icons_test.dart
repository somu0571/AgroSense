import 'dart:io';
import 'dart:ui' as ui;

import 'package:agrosense/motion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

// flutter test --dart-define=RENDER_ICONS=true test/icons_test.dart
void main() {
  test('launcher artwork has all legacy and adaptive densities', () async {
    const render = bool.fromEnvironment('RENDER_ICONS');
    Future<void> verify(
      String path,
      int px,
      double fraction, {
      bool transparent = false,
    }) async {
      final file = File(path);
      if (render) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        if (!transparent) canvas.drawColor(forest, ui.BlendMode.src);
        final offset = px * (1 - fraction) / 2;
        canvas.translate(offset, offset);
        const AgroPainter(1).paint(canvas, ui.Size.square(px * fraction));
        final picture = recorder.endRecording();
        final image = await picture.toImage(px, px);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
        picture.dispose();
      }
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final icon = (await codec.getNextFrame()).image;
      expect([icon.width, icon.height], [px, px]);
      final rgba = (await icon.toByteData())!;
      expect(rgba.getUint8(3), transparent ? 0 : 255);
      expect(rgba.buffer.asUint8List().contains(230), isTrue);
      icon.dispose();
      codec.dispose();
    }

    const res = 'android/app/src/main/res';
    for (final (density, scale) in [
      ('mdpi', 1.0),
      ('hdpi', 1.5),
      ('xhdpi', 2.0),
      ('xxhdpi', 3.0),
      ('xxxhdpi', 4.0),
    ]) {
      final base = '$res/mipmap-$density/ic_launcher';
      await verify('$base.png', (48 * scale).round(), .78);
      await verify(
        '${base}_foreground.png',
        (108 * scale).round(),
        .54,
        transparent: true,
      );
    }
    expect(
      File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync(),
      contains('@mipmap/ic_launcher_foreground'),
    );
    for (final size in [192, 512]) {
      await verify('web/icons/Icon-$size.png', size, .8);
      await verify('web/icons/Icon-maskable-$size.png', size, .61);
    }
    await verify('web/favicon.png', 32, .9);
  }, skip: kIsWeb);
}
