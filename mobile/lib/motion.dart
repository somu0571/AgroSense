import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'strings.dart';

const forest = Color(0xff10543e),
    fresh = Color(0xff32bb75),
    lime = Color(0xffc5ed76);

class AgroMark extends StatelessWidget {
  const AgroMark({
    super.key,
    this.size = 44,
    this.growth = 1,
    this.tile = true,
  });
  final double size, growth;
  final bool tile;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'AgroSense AI',
    child: Container(
      width: size,
      height: size,
      decoration: tile
          ? BoxDecoration(
              color: forest,
              borderRadius: BorderRadius.circular(size * .26),
            )
          : null,
      padding: EdgeInsets.all(tile ? size * .09 : 0),
      child: CustomPaint(painter: AgroPainter(growth)),
    ),
  );
}

// The launcher is rendered from this same 100-unit drawing in the icon test.
class AgroPainter extends CustomPainter {
  const AgroPainter(this.growth);
  final double growth;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final paint = Paint()..color = const Color(0xfff8ffef);
    canvas.drawPath(
      Path()
        ..moveTo(4, 82)
        ..lineTo(41, 12)
        ..quadraticBezierTo(48, 0, 55, 12)
        ..lineTo(64, 29)
        ..quadraticBezierTo(58, 34, 57, 48)
        ..lineTo(48, 31)
        ..lineTo(25, 76)
        ..close()
        ..moveTo(67, 53)
        ..quadraticBezierTo(75, 53, 81, 48)
        ..lineTo(96, 78)
        ..quadraticBezierTo(85, 73, 75, 72)
        ..close(),
      paint,
    );
    paint.color = fresh;
    canvas.drawPath(
      Path()
        ..moveTo(6, 89)
        ..quadraticBezierTo(49, 42, 96, 85)
        ..quadraticBezierTo(56, 69, 6, 89)
        ..close(),
      paint,
    );
    paint.color = lime;
    canvas.drawPath(
      Path()
        ..moveTo(29, 94)
        ..quadraticBezierTo(61, 72, 91, 93)
        ..quadraticBezierTo(65, 87, 29, 94)
        ..close(),
      paint,
    );
    canvas.translate(60, 51);
    canvas.scale(growth);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..cubicTo(-2, -27, 15, -31, 35, -39)
        ..cubicTo(35, -15, 29, -2, 7, -2)
        ..quadraticBezierTo(13, -15, 23, -24)
        ..quadraticBezierTo(10, -17, 0, 0),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(AgroPainter oldDelegate) => oldDelegate.growth != growth;
}

class AgroSplash extends StatelessWidget {
  const AgroSplash({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  Widget build(BuildContext c) => ColoredBox(
    color: forest,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -.18),
          radius: .95,
          colors: [Color(0xff1c7051), forest, Color(0xff072f23)],
        ),
      ),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(c)
              ? Duration.zero
              : const Duration(milliseconds: 1350),
          onEnd: onDone,
          builder: (c, t, _) {
            double reveal(double start, double end) =>
                Interval(start, end, curve: Curves.easeOut).transform(t);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: reveal(0, .33),
                  child: AgroMark(
                    tile: false,
                    size: 104,
                    growth: reveal(.18, .58),
                  ),
                ),
                const SizedBox(height: 18),
                Opacity(
                  opacity: reveal(.36, .72),
                  child: Text(
                    'AgroSense AI',
                    style: Theme.of(c).textTheme.headlineMedium!
                        .copyWith(color: Colors.white),
                  ),
                ),
                const SizedBox(height: 7),
                Opacity(
                  opacity: reveal(.56, .9),
                  child: Text(
                    c.l.tagline,
                    style: Theme.of(c).textTheme.bodyLarge!
                        .copyWith(color: const Color(0xffd6f4b1)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Loop extends StatefulWidget {
  const _Loop(this.builder, {this.millis = 1800});
  final Widget Function(double) builder;
  final int millis;
  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.millis),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.stop();
      controller.value = .45;
    } else if (!controller.isAnimating) {
      controller.repeat();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: controller,
      builder: (_, _) => widget.builder(controller.value),
    ),
  );
}

class SyncLeaf extends StatelessWidget {
  const SyncLeaf({super.key, this.size = 22});
  final double size;
  @override
  Widget build(BuildContext c) => Semantics(
    label: c.l.syncing,
    child: _Loop(
      (t) => Transform.rotate(
        angle: math.sin(t * 2 * math.pi) * .3,
        child: Transform.scale(
          scale: .88 + .12 * math.cos(t * 2 * math.pi),
          child: Icon(Icons.eco_rounded, size: size),
        ),
      ),
    ),
  );
}

class AnswerLoading extends StatelessWidget {
  const AnswerLoading({super.key});
  @override
  Widget build(BuildContext c) => Row(
    children: [
      const SyncLeaf(),
      const SizedBox(width: 8),
      Flexible(child: Text(c.l.loadingAnswer)),
      _Loop(
        (t) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(0, 3 * math.sin(2 * math.pi * t - i)),
                child: const Icon(Icons.circle, size: 8, color: fresh),
              ),
          ],
        ),
        millis: 1050,
      ),
    ],
  );
}

class WeatherLoading extends StatelessWidget {
  const WeatherLoading({super.key});
  @override
  Widget build(BuildContext c) => SizedBox(
    height: 170,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Loop((t) {
          final v = math.sin(2 * math.pi * t);
          return SizedBox(
            height: 82,
            width: 130,
            child: Stack(
              children: [
                Positioned(
                  left: 45,
                  top: 4 + v * 3,
                  child: Transform.rotate(
                    angle: t * math.pi / 2,
                    child: const Icon(
                      Icons.wb_sunny_rounded,
                      size: 44,
                      color: Color(0xffefad35),
                    ),
                  ),
                ),
                Positioned(
                  left: 60 - v * 12,
                  top: 17,
                  child: const Icon(
                    Icons.cloud,
                    size: 42,
                    color: Color(0xffaccab9),
                  ),
                ),
                Positioned(
                  left: 12 + v * 14,
                  top: 17,
                  child: Icon(
                    Icons.cloud,
                    size: 62,
                    color: Theme.of(c).colorScheme.primary,
                  ),
                ),
              ],
            ),
          );
        }, millis: 3600),
        Text(c.l.loadingWeather, textAlign: TextAlign.center),
      ],
    ),
  );
}

class ScanLoading extends StatelessWidget {
  const ScanLoading({super.key});
  @override
  Widget build(BuildContext c) {
    final messages = [
      c.l.loadingPlant,
      c.l.loadingPatterns,
      c.l.loadingDisease,
      c.l.loadingResult,
    ];
    return _Loop(
      (t) => Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black26),
          Align(
            alignment: Alignment(0, -.76 * math.cos(8 * math.pi * t)),
            child: const FractionallySizedBox(
              widthFactor: .86,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: lime,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x9922c55e),
                      blurRadius: 8,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: SizedBox(height: 2),
              ),
            ),
          ),
          Positioned(
            bottom: 12,
            left: 16,
            right: 16,
            child: ColoredBox(
              color: Colors.black87,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    Text(
                      messages[(t * 4).floor() % 4],
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    if (!MediaQuery.disableAnimationsOf(c))
                      const LinearProgressIndicator(color: lime, minHeight: 2),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      millis: 8400,
    );
  }
}

class DashboardSkeleton extends StatelessWidget {
  final bool compact;
  const DashboardSkeleton({super.key, this.compact = false});
  @override
  Widget build(BuildContext c) => _Loop((t) {
    Widget block(double width, double height) => FractionallySizedBox(
      widthFactor: width,
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-3 + 5 * t, -.3),
            end: Alignment(-2 + 5 * t, .3),
            colors: [
              for (final a in [.055, .125, .055])
                Theme.of(c).colorScheme.onSurface.withValues(alpha: a),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
    return Column(
      children: [
        if (compact) ...[
          block(1, 130),
          block(.8, 18),
          block(1, 26),
          block(.65, 14),
        ] else ...[
          block(1, 178),
          block(1, 52),
          block(.48, 22),
          block(1, 72),
          block(.7, 32),
          block(.57, 22),
          block(1, 68),
        ],
      ],
    );
  });
}
