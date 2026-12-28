import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

/// Botanical illustration with a contrasting text area on the left.
class Canopy extends StatelessWidget {
  final Widget child;
  const Canopy({super.key, required this.child});
  @override
  Widget build(BuildContext c) => ClipRRect(
    borderRadius: curve,
    child: ColoredBox(
      color: const Color(0xff0c4839),
      child: LayoutBuilder(
        builder: (c, b) => Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: const _Leaves()),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 154),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 18, b.maxWidth * .34, 18),
                child: DefaultTextStyle(
                  style: Theme.of(c).textTheme.bodyMedium!
                      .copyWith(color: Colors.white, height: 1.35),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Leaves extends CustomPainter {
  const _Leaves();
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()..isAntiAlias = true;
    final scale = math.min(size.width / 340, size.height / 160);
    canvas.translate(size.width - 135 * scale, size.height - 160 * scale);
    canvas.scale(scale);
    for (final radius in [116.0, 94.0, 76.0]) {
      canvas.drawCircle(
        const Offset(115, 78),
        radius,
        brush..color = const Color(0x1027db89),
      );
    }
    canvas.drawCircle(
      const Offset(88, 60),
      39,
      brush..color = const Color(0xffffcf75),
    );
    canvas.drawCircle(
      const Offset(88, 60),
      33,
      brush..color = const Color(0xffffde91),
    );
    for (int i = 0; i < 15; i++) {
      final y = 103 + i * 5.0;
      canvas.drawPath(
        Path()
          ..moveTo(-45, y + 66)
          ..quadraticBezierTo(47, y, 168, y - 24),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x406ac796)
          ..strokeWidth = 1.25,
      );
    }
    void leaf(
      double x,
      double y,
      double angle,
      double length,
      double width,
      Color a,
      Color b,
    ) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      final shape = Path()
        ..moveTo(0, 0)
        ..cubicTo(
          -width * .85,
          -length * .20,
          -width * .78,
          -length * .58,
          0,
          -length,
        )
        ..cubicTo(width * .84, -length * .55, width * .56, -length * .16, 0, 0);
      canvas.drawPath(
        shape,
        Paint()
          ..shader = LinearGradient(
            colors: [a, b],
            begin: Alignment.bottomCenter,
            end: Alignment.topRight,
          ).createShader(shape.getBounds()),
      );
      canvas.clipPath(shape);
      final vein = Paint()
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x87e0f7ae)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1;
      canvas.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-width * .05, -length * .5, 0, -length),
        vein,
      );
      for (int i = 1; i <= 5; i++) {
        final y = -length * i / 7;
        for (final dir in [-1, 1]) {
          canvas.drawPath(
            Path()
              ..moveTo(-1, y)
              ..quadraticBezierTo(
                width * .24 * dir,
                y - length * .05,
                width * .55 * dir,
                y - length * .28,
              ),
            vein..strokeWidth = .8,
          );
        }
      }
      canvas.restore();
    }

    leaf(
      103,
      171,
      .32,
      147,
      54,
      const Color(0xff125549),
      const Color(0xff30936e),
    );
    leaf(
      78,
      157,
      -.48,
      116,
      40,
      const Color(0xff2a7851),
      const Color(0xffbada63),
    );
    leaf(
      62,
      170,
      -.88,
      96,
      37,
      const Color(0xff16624b),
      const Color(0xff57b980),
    );
    leaf(
      94,
      176,
      .8,
      111,
      46,
      const Color(0xff248058),
      const Color(0xffaddc58),
    );
    leaf(70, 184, .22, 105, 38, const Color(0xff227351), lime);
    leaf(
      52,
      186,
      -1.01,
      97,
      31,
      const Color(0xff207051),
      const Color(0xff78bf65),
    );
    leaf(111, 183, 1, 88, 34, const Color(0xff0b5142), fresh);
    for (final point in const [Offset(15, 28), Offset(34, 18), Offset(9, 69)]) {
      canvas.drawCircle(point, 2, brush..color = lime);
    }
  }

  @override
  bool shouldRepaint(_Leaves old) => false;
}
