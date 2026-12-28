import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'motion.dart';
import 'strings.dart';

export 'motion.dart';
export 'strings.dart';

Duration motion(BuildContext c, [int ms = 320]) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : ms);

const gap = SizedBox(height: 16),
    small = SizedBox(height: 8),
    wide = SizedBox(width: 12);
const curve = BorderRadius.all(Radius.circular(20));
Color muted(BuildContext c) => Theme.of(c).colorScheme.onSurfaceVariant;
Color primary(BuildContext c) => Theme.of(c).colorScheme.primary;
ThemeData palette(Brightness brightness) {
  final night = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(seedColor: forest, brightness: brightness)
      .copyWith(
        primary: night ? const Color(0xff9fe6a9) : forest,
        onPrimary: night ? forest : Colors.white,
        secondary: night ? fresh : const Color(0xff267748),
        onSecondary: night ? forest : Colors.white,
        surface: night ? const Color(0xff17281f) : Colors.white,
        onSurface: night ? const Color(0xffeaf5ed) : const Color(0xff132c21),
        onSurfaceVariant: night
            ? const Color(0xffb4c8bb)
            : const Color(0xff596c62),
        primaryContainer: night
            ? const Color(0xff214832)
            : const Color(0xffdef3e5),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamilyFallback: const ['Noto Sans Devanagari'],
  );
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
  );
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
  );
  final bg = night ? const Color(0xff0c1912) : const Color(0xfff4f8f4);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      },
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.primary,
      linearTrackColor: colors.primaryContainer,
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: colors.outlineVariant.withValues(alpha: .6)),
      selectedColor: colors.primaryContainer,
      backgroundColor: colors.surface,
      labelStyle: TextStyle(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: bg,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: const RoundedRectangleBorder(borderRadius: curve),
      backgroundColor: colors.surface,
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant.withValues(alpha: .55),
      thickness: 1,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: night ? lime : forest,
      foregroundColor: night ? forest : Colors.white,
      elevation: 4,
      shape: const StadiumBorder(),
    ),
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium!.copyWith(
        color: colors.onSurface,
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
        height: 1.16,
      ),
      titleLarge: base.textTheme.titleLarge!.copyWith(
        color: colors.onSurface,
        fontSize: 21,
        fontWeight: FontWeight.w800,
        letterSpacing: -.65,
      ),
      titleMedium: base.textTheme.titleMedium!.copyWith(
        color: colors.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        letterSpacing: -.3,
      ),
      bodyMedium: base.textTheme.bodyMedium!.copyWith(
        color: colors.onSurface,
        fontSize: 14,
        height: 1.46,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 21,
        color: colors.onSurface,
        fontWeight: FontWeight.w800,
        letterSpacing: -.6,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: BorderSide(width: 1.6, color: colors.primary),
      ),
      contentPadding: const EdgeInsets.all(17),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(48, 54),
        textStyle: base.textTheme.labelLarge!.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        minimumSize: const Size(48, 52),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.primaryContainer,
      height: 70,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          color: colors.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}

void tell(BuildContext c, Object message) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            OutcomeIcon(success: message is String, small: true),
            wide,
            Expanded(
              child: Text(
                message is ApiError || message is String
                    ? c.message('$message')
                    : c.l.generic,
              ),
            ),
          ],
        ),
      ),
    );
}

Future<bool> runAction(BuildContext c, Future<void> Function() job) async {
  try {
    await job();
    return true;
  } catch (e) {
    if (c.mounted) {
      HapticFeedback.lightImpact();
      tell(c, e is String ? ApiError(e) : e);
    }
    return false;
  }
}

Future<T?> open<T>(BuildContext c, Widget child) =>
    Navigator.of(c).push<T>(MaterialPageRoute(builder: (_) => child));
Future<bool> confirm(
  BuildContext c,
  String title,
  String detail, {
  String? action,
}) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.info_outline_rounded),
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(action ?? c.l.deleteAction),
          ),
        ],
      ),
    ) ??
    false;

class Frame extends StatelessWidget {
  final Widget child;
  const Frame(this.child, {super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: child,
    ),
  );
}

class Sheet extends StatelessWidget {
  final Widget child;
  final Color? color;
  final double padding;
  final VoidCallback? onTap;
  const Sheet(
    this.child, {
    super.key,
    this.color,
    this.padding = 18,
    this.onTap,
  });
  @override
  Widget build(BuildContext c) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: curve,
      border: Border.all(
        color: Theme.of(c).colorScheme.outlineVariant.withValues(alpha: .32),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .045),
          blurRadius: 22,
          offset: const Offset(0, 5),
        ),
      ],
    ),
    child: Material(
      color: color ?? Theme.of(c).colorScheme.surface,
      borderRadius: curve,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      ),
    ),
  );
}

class Mark extends StatelessWidget {
  final IconData icon;
  final double size;
  const Mark(this.icon, {super.key, this.size = 46});
  @override
  Widget build(BuildContext c) => Container(
    height: size,
    width: size,
    decoration: BoxDecoration(
      color: Theme.of(c).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(size * .34),
    ),
    child: Icon(icon, color: primary(c), size: size * .54),
  );
}

class Section extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onTap;
  const Section(this.title, {super.key, this.action, this.onTap});
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(c).textTheme.titleLarge)),
        if (action != null) TextButton(onPressed: onTap, child: Text(action!)),
      ],
    ),
  );
}

class Empty extends StatelessWidget {
  final String title, hint;
  final IconData icon;
  const Empty(this.icon, this.title, this.hint, {super.key});
  @override
  Widget build(BuildContext c) => Sheet(
    Row(
      children: [
        Mark(icon),
        wide,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(c).textTheme.titleMedium),
              Text(hint, style: TextStyle(color: muted(c))),
            ],
          ),
        ),
      ],
    ),
  );
}

class ActionButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool outlined;
  final Future<void> Function()? action;
  const ActionButton(
    this.label,
    this.icon,
    this.action, {
    super.key,
    this.outlined = false,
  });
  @override
  State<ActionButton> createState() => _ButtonState();
}

class _ButtonState extends State<ActionButton> {
  bool loading = false;
  Future<void> press() async {
    if (loading || widget.action == null) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() => loading = true);
    await runAction(context, widget.action!);
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext c) {
    final action = loading || widget.action == null ? null : press;
    final icon = AnimatedSwitcher(
      duration: motion(c, 150),
      child: loading ? const SyncLeaf() : Icon(widget.icon),
    );
    final label = Text(widget.label, textAlign: TextAlign.center);
    return SizedBox(
      width: double.infinity,
      child: AnimatedScale(
        duration: motion(c, 140),
        scale: loading ? .982 : 1,
        child: widget.outlined
            ? OutlinedButton.icon(onPressed: action, icon: icon, label: label)
            : FilledButton.icon(onPressed: action, icon: icon, label: label),
      ),
    );
  }
}

class OutcomeIcon extends StatelessWidget {
  final bool success, small;
  const OutcomeIcon({required this.success, this.small = false, super.key});
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
    duration: motion(c, 420),
    curve: Curves.easeOutBack,
    tween: Tween(begin: 0, end: 1),
    builder: (_, t, child) =>
        Transform.scale(scale: .65 + .35 * t, child: child),
    child: Icon(
      success ? Icons.check_circle_rounded : Icons.error_outline_rounded,
      size: small ? 22 : 38,
      color: small
          ? null
          : success
          ? primary(c)
          : const Color(0xffcb863c),
    ),
  );
}

class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key});
  final int value;
  final String label;
  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TweenAnimationBuilder<int>(
        tween: IntTween(begin: 0, end: value),
        duration: motion(c, 580),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text(
          '$v',
          style: Theme.of(c).textTheme.headlineMedium!
              .copyWith(color: primary(c)),
        ),
      ),
      Text(
        label,
        style: Theme.of(c).textTheme.labelMedium!.copyWith(color: muted(c)),
      ),
    ],
  );
}

class FarmArt extends StatelessWidget {
  final Widget? child;
  final double height;
  const FarmArt({this.child, this.height = 192, super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: curve,
    child: Stack(
      alignment: Alignment.centerLeft,
      children: [
        Positioned.fill(child: CustomPaint(painter: _Fields())),
        if (child != null)
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xee093a29),
                    Color(0xbb124131),
                    Color(0x3813412a),
                  ],
                  stops: [0, .48, 1],
                ),
              ),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: height,
            minWidth: double.infinity,
          ),
          child: child == null
              ? null
              : Padding(
                  padding: const EdgeInsets.all(20),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.35,
                    ),
                    child: IconTheme(
                      data: const IconThemeData(color: Colors.white, size: 19),
                      child: child!,
                    ),
                  ),
                ),
        ),
      ],
    ),
  );
}

// Original field illustration, painted at the card's current size.
class _Fields extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = true;
    void fill(int color) {
      p
        ..color = Color(color)
        ..style = PaintingStyle.fill
        ..shader = null;
    }

    void shape(int col, Path path) {
      fill(col);
      canvas.drawPath(path, p);
    }

    void circle(double x, double y, double r, int col) {
      fill(col);
      canvas.drawCircle(Offset(x, y), r, p);
    }

    void line(double x, double y, double a, double b, int col, double w) {
      fill(col);
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, y), Offset(a, b), p);
    }

    canvas.scale(size.width / 380, size.height / 200);
    const sky = Rect.fromLTWH(0, 0, 380, 200);
    p.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xff81c3b3), Color(0xfffff1bc), Color(0xfff6ca71)],
    ).createShader(sky);
    canvas.drawRect(sky, p);
    circle(293, 57, 49, 0x33fff7d4);
    circle(293, 57, 37, 0x55fff7d4);
    circle(293, 57, 28, 0xfffff8d2);
    for (final x in [23.0, 165.0, 327.0]) {
      line(x, 42, x + 31, 42, 0x99fff9da, 3);
      line(x + 11, 38, x + 23, 38, 0x99fff9da, 5);
    }
    for (final i in [0, 1, 2]) {
      final x = 212.0 + i * 13;
      final y = 35.0 + (i % 2) * 8;
      line(x, y, x + 4, y + 2, 0xff386453, 1.4);
      line(x + 4, y + 2, x + 8, y - 1, 0xff386453, 1.4);
    }
    shape(
      0xff94b699,
      Path()
        ..moveTo(0, 92)
        ..quadraticBezierTo(75, 10, 216, 100)
        ..quadraticBezierTo(300, 102, 380, 46)
        ..lineTo(380, 200)
        ..lineTo(0, 200)
        ..close(),
    );
    shape(
      0xff50856a,
      Path()
        ..moveTo(0, 60)
        ..quadraticBezierTo(100, 120, 162, 84)
        ..cubicTo(233, 45, 251, 141, 380, 83)
        ..lineTo(380, 200)
        ..lineTo(0, 200),
    );
    shape(
      0xffb6cb62,
      Path()
        ..moveTo(0, 98)
        ..quadraticBezierTo(150, 145, 380, 78)
        ..lineTo(380, 200)
        ..lineTo(0, 200),
    );
    for (final x in [207.0, 217.0, 266.0, 324.0, 337.0, 351.0]) {
      final y = 113 - (x - 200) * .14;
      fill(0xff21563d);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, y - 15),
          width: 11,
          height: x % 3 * 7 + 30,
        ),
        p,
      );
      line(x, y - 12, x, y + 3, 0xff294937, 2);
    }
    shape(
      0xffffedbc,
      Path()
        ..moveTo(275, 107)
        ..lineTo(275, 89)
        ..lineTo(286, 79)
        ..lineTo(314, 87)
        ..lineTo(314, 103)
        ..close(),
    );
    shape(
      0xffd09554,
      Path()
        ..moveTo(292, 107)
        ..lineTo(292, 89)
        ..lineTo(314, 86)
        ..lineTo(314, 104)
        ..close(),
    );
    shape(
      0xff923f2b,
      Path()
        ..moveTo(271, 92)
        ..lineTo(284, 77)
        ..lineTo(307, 76)
        ..lineTo(318, 89)
        ..lineTo(294, 91)
        ..lineTo(284, 81)
        ..close(),
    );
    line(284, 96, 284, 105, 0xff365041, 5);
    line(302, 94, 302, 97, 0xff365041, 4);
    shape(
      0xff579641,
      Path()
        ..moveTo(0, 90)
        ..quadraticBezierTo(245, 173, 380, 89)
        ..lineTo(380, 200)
        ..lineTo(0, 200),
    );
    shape(
      0xff274f33,
      Path()
        ..moveTo(0, 124)
        ..quadraticBezierTo(210, 144, 380, 99)
        ..lineTo(380, 200)
        ..lineTo(0, 200),
    );
    for (int i = 0; i < 10; i++) {
      final x = 70.0 * i - 92;
      shape(
        i % 2 == 0 ? 0xff8bbd40 : 0xff62a443,
        Path()
          ..moveTo(315 + i * 6, 116 - i * 1.3)
          ..quadraticBezierTo(245 + i * 25, 137, x, 204)
          ..lineTo(x + 40, 204)
          ..quadraticBezierTo(260 + i * 24, 141, 320 + i * 6, 115 - i * 1.3),
      );
    }
    shape(
      0xff206241,
      Path()
        ..moveTo(0, 83)
        ..quadraticBezierTo(200, 118, 304, 200)
        ..lineTo(0, 200),
    );
    for (int i = 0; i < 14; i++) {
      final x = 380 - i * 14.0;
      final y = 192.0 + math.sin(i * .36) * 10;
      circle(x, y, 12 + i % 3 * 4, 0xff124a35);
      circle(x - 4, y + 7, 10, 0xff103e2c);
    }
  }

  @override
  bool shouldRepaint(_Fields oldDelegate) => false;
}
