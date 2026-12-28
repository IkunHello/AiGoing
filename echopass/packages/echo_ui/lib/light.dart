import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'turn.dart';

const ink = Color(0xff151d29);
const mutedText = Color(0xff526476);
const blue = Color(0xff385bea);
const sky = Color(0xffdceeff);
const paper = Color(0xcaffffff);
const edge = Color(0x99ffffff);
const green = Color(0xff137565);

BoxDecoration glass({double radius = 30, bool floating = false}) =>
    BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xf5ffffff), Color(0xbfffffff)],
      ),
      border: Border.all(color: const Color(0xe6ffffff)),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: floating
          ? const [
              BoxShadow(
                color: Color(0x10608da7),
                blurRadius: 18,
                offset: Offset(0, 7),
              ),
              BoxShadow(
                color: Color(0x08608da7),
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ]
          : null,
    );

class MistSurface extends StatelessWidget {
  const MistSurface({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(child: CustomPaint(painter: _MistPainter())),
      child,
    ],
  );
}

class _MistPainter extends CustomPainter {
  const _MistPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xffeef2ff),
            Color(0xfff7f8ff),
            Color(0xfff3f5ff),
            Color(0xffe8eeff),
          ],
          stops: [0, .4, .76, 1],
        ).createShader(bounds),
    );
    void haze(double x, double y, double radius, Color color) {
      final center = Offset(x * size.width, y * size.height);
      final rect = Rect.fromCircle(center: center, radius: size.width * radius);
      canvas.drawCircle(
        center,
        rect.width / 2,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(rect),
      );
    }

    haze(.87, .13, .57, const Color(0x5098acff));
    haze(.06, .08, .39, const Color(0x65cedaff));
    haze(.36, .20, .45, const Color(0xcfffffff));
    haze(.47, .32, .32, const Color(0x7de4dbff));
    haze(.1, .5, .5, const Color(0x99ffffff));
    haze(.81, .72, .55, const Color(0x43d8d4ff));
    haze(.34, .84, .46, const Color(0x90ffffff));
  }

  @override
  bool shouldRepaint(_MistPainter oldDelegate) => false;
}

class VoiceOrb extends StatefulWidget {
  const VoiceOrb({super.key, this.active = false});
  final bool active;
  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  void sync() {
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!pulse.isAnimating) pulse.repeat();
    } else {
      pulse.stop();
      pulse.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(VoiceOrb old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size.square(104),
      painter: _OrbPainter(widget.active, pulse),
    ),
  );
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.active, this.pulse) : super(repaint: pulse);
  final bool active;
  final Animation<double> pulse;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final phase = pulse.value * 2 * math.pi;
    final radius = size.shortestSide * (.45 + .035 * math.sin(phase));
    if (active) {
      for (final offset in [0.0, .5]) {
        final t = (pulse.value + offset) % 1;
        canvas.drawCircle(
          center,
          radius + 4 + t * 27,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = blue.withValues(alpha: .3 * (1 - t)),
        );
      }
      canvas.translate(center.dx, center.dy);
      canvas.rotate(phase);
      canvas.translate(-center.dx, -center.dy);
    }
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius + 23,
      Paint()
        ..shader = const RadialGradient(
          colors: [Colors.white, Color(0xccffffff), Color(0x00ffffff)],
          stops: [0, .65, 1],
        ).createShader(bounds.inflate(23)),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffb8e4ff),
            Color(0xff4b99f8),
            Color(0xff7bb1ff),
            Color(0xffd5e9ff),
          ],
        ).createShader(bounds),
    );
    void light(double x, double y, double spread, Color color) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(x, y),
            radius: spread,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(bounds),
      );
    }

    light(
      -.38,
      -.18,
      .72,
      active ? const Color(0xff635bff) : const Color(0xff397bee),
    );
    light(.88, -.1, .53, const Color(0xfbffffff));
    light(-.63, .87, .6, const Color(0xffffffff));
    light(.18, .86, .33, const Color(0x995795fb));
    light(-.1, -1, .42, const Color(0xadebfaff));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x00ffffff), Color(0x30ffffff), Color(0xeeffffff)],
          stops: [.76, .92, 1],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = const Color(0xdcffffff),
    );
  }

  @override
  bool shouldRepaint(_OrbPainter oldDelegate) => active != oldDelegate.active;
}

class AdaptiveStepperBar extends StatefulWidget {
  const AdaptiveStepperBar({
    super.key,
    required this.spec,
    required this.speak,
    required this.show,
  });
  final Adjustment spec;
  final ValueChanged<String> speak, show;
  @override
  State<AdaptiveStepperBar> createState() => _StepperState();
}

class _StepperState extends State<AdaptiveStepperBar> {
  late int value = widget.spec.initial;
  Timer? repeat;

  @override
  void dispose() {
    repeat?.cancel();
    super.dispose();
  }

  Widget adjust(int sign) {
    final spec = widget.spec;
    bool allowed() => sign < 0 ? value > spec.min : value < spec.max;
    void change() {
      if (!mounted || !allowed()) {
        repeat?.cancel();
        return;
      }
      HapticFeedback.selectionClick();
      setState(() => value += sign * spec.step);
    }

    return GestureDetector(
      onLongPressStart: (_) {
        repeat?.cancel();
        change();
        repeat = Timer.periodic(
          const Duration(milliseconds: 180),
          (_) => change(),
        );
      },
      onLongPressEnd: (_) => repeat?.cancel(),
      onLongPressCancel: () => repeat?.cancel(),
      child: IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: blue,
          disabledBackgroundColor: Colors.white,
          minimumSize: const Size.square(48),
        ),
        tooltip: sign < 0 ? '减少' : '增加',
        onPressed: allowed() ? change : null,
        icon: Icon(sign < 0 ? Icons.remove : Icons.add, size: 21),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (label, answer) = widget.spec.render(value);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.spec.label,
                  style: const TextStyle(
                    fontSize: 15,
                    color: Color(0xff485577),
                  ),
                ),
              ),
              adjust(-1),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              adjust(1),
            ],
          ),
          const SizedBox(height: 17),
          Text(
            answer,
            style: const TextStyle(
              fontSize: 23,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: Color(0xff222e50),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => widget.speak(answer),
                  icon: const Icon(Icons.volume_up_rounded, size: 18),
                  label: const Text('播报英语'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: blue,
                  ),
                  onPressed: () => widget.show(answer),
                  icon: const Icon(Icons.fullscreen, size: 20),
                  label: const Text('大字展示'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
