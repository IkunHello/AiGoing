import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'light.dart' show blue;

/// Visual feedback only. The parent owns the tap/hold recording gesture.
class MicLens extends StatefulWidget {
  const MicLens({super.key, required this.recording, required this.enabled});
  final bool recording, enabled;
  @override
  State<MicLens> createState() => _MicLensState();
}

class _MicLensState extends State<MicLens> with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool down = false;
  bool? reduced;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = MediaQuery.disableAnimationsOf(context);
    if (next != reduced) {
      reduced = next;
      sync();
    }
  }

  @override
  void didUpdateWidget(MicLens old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) down = false;
    if (old.recording != widget.recording) sync();
  }

  void sync() {
    motion.stop();
    if (reduced == true) {
      motion.value = 0;
      return;
    }
    if (widget.recording) {
      motion.repeat();
    } else {
      motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  void press(bool value) {
    if (mounted && down != value) setState(() => down = value);
  }

  @override
  Widget build(BuildContext context) {
    final instant = reduced == true;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: widget.enabled ? (_) => press(true) : null,
      onPointerUp: (_) => press(false),
      onPointerCancel: (_) => press(false),
      child: RepaintBoundary(
        child: AnimatedScale(
          scale: down ? 0.92 : 1,
          duration: instant
              ? Duration.zero
              : Duration(milliseconds: down ? 85 : 210),
          curve: down ? Curves.easeOut : Curves.easeOutBack,
          child: CustomPaint(
            painter: _LensPainter(motion, widget.recording, down),
            child: SizedBox.square(
              dimension: 80,
              child: Center(
                child: AnimatedSwitcher(
                  duration: instant
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  transitionBuilder: (child, a) => ScaleTransition(
                    scale: a,
                    child: FadeTransition(opacity: a, child: child),
                  ),
                  child: Icon(
                    widget.recording ? Icons.stop_rounded : Icons.mic_rounded,
                    key: ValueKey(widget.recording),
                    size: widget.recording ? 40 : 36,
                    color: Colors.white,
                    shadows: const [
                      Shadow(
                        color: Color(0x803145a0),
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LensPainter extends CustomPainter {
  _LensPainter(this.motion, this.live, this.down) : super(repaint: motion);
  final Animation<double> motion;
  final bool live, down;
  @override
  bool shouldRepaint(_LensPainter old) =>
      old.live != live || old.down != down || old.motion != motion;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final phase = motion.value * math.pi * 2;
    final pulse = (1 - math.cos(phase)) / 2;
    final bounds = Rect.fromCircle(center: c, radius: 37);
    void disk(double r, Gradient g) =>
        canvas.drawCircle(c, r, Paint()..shader = g.createShader(bounds));
    final shadow = Paint()
      ..color = blue.withValues(alpha: down ? 0.17 : .32)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawCircle(c + Offset(0, down ? 2 : 6), 34, shadow);
    if (live) {
      canvas.drawCircle(
        c,
        41 + 5 * pulse,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = blue.withValues(alpha: .42 - .36 * pulse),
      );
    }
    // Narrow polished bezel and a dark inner lip.
    disk(
      39.5,
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white,
          Color(0xffcedbff),
          Color(0xff889de7),
          Colors.white,
        ],
        stops: [0, .38, .72, 1],
      ),
    );
    disk(
      37.7,
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xff162991), Color(0xff7494ff)],
      ),
    );
    disk(
      36.6,
      const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff23389f), blue, Color(0xff3042be)],
        stops: [0, .56, 1],
      ),
    );
    void glow(double x, double y, double r, Color color) {
      disk(
        36.6,
        RadialGradient(
          center: Alignment(x, y),
          radius: r,
          colors: [color, color.withValues(alpha: 0)],
        ),
      );
    }

    glow(.25, -.74, .73, const Color(0xba14216b));
    glow(-.7, -.27, .54, const Color(0x846775ff));
    glow(
      .18 + .23 * math.sin(phase),
      1.02,
      .63,
      Color.lerp(
        const Color(0xff509eff),
        const Color(0xff97dfff),
        down
            ? 1
            : live
            ? 0.55 + .45 * pulse
            : .25 * pulse,
      )!,
    );
    glow(.24 + .18 * math.sin(phase), 1.05, .29, const Color(0xc2b1eeff));
    glow(-.38, -.9, .28, const Color(0x85b1c4ff));
    canvas.drawCircle(
      c,
      36.1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = SweepGradient(
          transform: GradientRotation(phase),
          colors: const [
            Color(0x00ffffff),
            Color(0xafffffff),
            Color(0x08ffffff),
            Color(0x10ffffff),
            Color(0xf0ffffff),
            Color(0x00ffffff),
          ],
          stops: const [0, .19, .37, .51, .65, 1],
        ).createShader(bounds),
    );
    for (final (x, y, r) in const [
      (-19.0, -9.0, 1.0),
      (-14.0, -18.0, .65),
      (16.0, -15.0, 1.1),
      (20.0, -5.0, .65),
      (-16.0, 13.0, .65),
    ]) {
      canvas.drawCircle(
        c + Offset(x, y - pulse * 2),
        r,
        Paint()..color = Colors.white.withValues(alpha: .4 + .38 * pulse),
      );
    }
  }
}
