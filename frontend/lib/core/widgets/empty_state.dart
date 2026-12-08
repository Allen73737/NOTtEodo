import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../app/theme/app_colors.dart';
import '../motion/motion.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';
import 'package:notteodo/core/motion/looping_builder.dart';

/// Standard empty state: a softly breathing icon with paper slips drifting around it,
/// a serif headline and one line of guidance. Use one per empty list across modules.
class EmptyState extends StatefulWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  State<EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<EmptyState> with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(vsync: this, duration: const Duration(seconds: 7))
    ..repeat();

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? AppColors.darkTextPrimary : AppColors.primary;
    final subtext = isDark ? AppColors.darkTextSecondary : AppColors.onSurfaceVariant;
    final accent = isDark ? const Color(0xFFD0485A) : AppColors.secondary;
    final paper = isDark ? const Color(0xFF141414) : Colors.white;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
          SizedBox(
            width: 168,
            height: 118,
            child: LoopingAnimatedBuilder(
              animation: _drift,
              builder: (context, _) => EditorialMode.craftFlourishes
                  ? CustomPaint(
                      // Craft animations on: a quiet desk with a ticking clock.
                      painter: _DeskPainter(
                        t: Motion.reduced(context) ? 0 : _drift.value,
                        paper: paper,
                        ink: ink,
                        edge: ink.withValues(alpha: isDark ? 0.22 : 0.16),
                        accent: accent,
                      ),
                      child: Align(
                        alignment: const Alignment(-0.42, 0.05),
                        child: Transform.rotate(
                          angle: -0.06,
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: edBox(
                              shape: BoxShape.circle,
                              color: accent.withValues(alpha: 0.12),
                              border: Border.all(color: accent.withValues(alpha: 0.35)),
                            ),
                            child: Icon(widget.icon, size: 20, color: accent),
                          ),
                        ),
                      ),
                    )
                  : CustomPaint(
                      painter: _SlipsPainter(
                        t: Motion.reduced(context) ? 0 : _drift.value,
                        paper: paper,
                        edge: ink.withValues(alpha: isDark ? 0.18 : 0.12),
                        accent: accent,
                      ),
                      child: Center(
                        child: Transform.translate(
                          offset: Offset(0, math.sin(_drift.value * math.pi * 2) * 3),
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: edBox(
                              shape: BoxShape.circle,
                              color: accent.withValues(alpha: 0.12),
                              border: Border.all(color: accent.withValues(alpha: 0.35)),
                            ),
                            child: Icon(widget.icon, size: 26, color: accent),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: GoogleFonts.bodoniModa(fontSize: 22, fontWeight: FontWeight.bold, color: ink),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              widget.message,
              textAlign: TextAlign.center,
              style: GoogleFonts.dmSans(fontSize: 13, height: 1.45, color: subtext),
            ),
          ),
          if (widget.action != null) ...[
            const SizedBox(height: 18),
            widget.action!,
          ],
        ],
      ),
    ),
  );
  }
}

/// Four paper slips circling symmetrically behind the icon, balanced across quadrants.
class _SlipsPainter extends CustomPainter {
  final double t;
  final Color paper;
  final Color edge;
  final Color accent;

  _SlipsPainter({required this.t, required this.paper, required this.edge, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 4; i++) {
      final phase = t * math.pi * 2 + i * math.pi / 2;
      final pos = c + Offset(math.cos(phase) * 54, math.sin(phase) * 22);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(math.sin(phase) * 0.28 + (i.isEven ? 0.15 : -0.15));
      final rect = RRect.fromRectAndRadius(const Rect.fromLTWH(-14, -18, 28, 36), const Radius.circular(4));
      canvas.drawRRect(rect.shift(const Offset(0, 3)), Paint()..color = Colors.black.withValues(alpha: 0.06));
      canvas.drawRRect(rect, Paint()..color = paper);
      canvas.drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = edge,
      );
      final rule = Paint()
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      rule.color = accent.withValues(alpha: 0.55);
      canvas.drawLine(const Offset(-8, -8), const Offset(6, -8), rule);
      rule.color = edge;
      canvas.drawLine(const Offset(-8, -2), const Offset(8, -2), rule);
      canvas.drawLine(const Offset(-8, 4), const Offset(4, 4), rule);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SlipsPainter old) => old.t != t || old.paper != paper;
}

/// A small desk: a notepad (the icon sits on it), a clock whose second hand ticks,
/// a pencil and a mug with steam curling up.
class _DeskPainter extends CustomPainter {
  final double t;
  final Color paper;
  final Color ink;
  final Color edge;
  final Color accent;

  _DeskPainter({required this.t, required this.paper, required this.ink, required this.edge, required this.accent});

  Paint _line(Color c, [double w = 1.2]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final shadow = Paint()..color = Colors.black.withValues(alpha: 0.06);
    // Desk edge.
    canvas.drawLine(Offset(6, h - 10), Offset(w - 6, h - 10), _line(edge, 1.4));

    // Notepad under the icon.
    canvas.save();
    canvas.translate(w * 0.29, h * 0.55);
    canvas.rotate(-0.06);
    final pad = RRect.fromRectAndRadius(const Rect.fromLTWH(-34, -36, 68, 70), const Radius.circular(4));
    canvas.drawRRect(pad.shift(const Offset(0, 3)), shadow);
    canvas.drawRRect(pad, Paint()..color = paper);
    canvas.drawRRect(pad, _line(edge, 1));
    canvas.drawRect(const Rect.fromLTWH(-34, -36, 68, 7), Paint()..color = accent.withValues(alpha: 0.55));
    for (var i = 0; i < 2; i++) {
      canvas.drawLine(Offset(-24, 25 + i * 5.0), Offset(i == 1 ? 8 : 24, 25 + i * 5.0), _line(edge, 0.8));
    }
    canvas.restore();

    // Pencil lying in front.
    canvas.save();
    canvas.translate(w * 0.36, h - 15);
    canvas.rotate(-0.12);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-22, -2.5, 38, 5), const Radius.circular(1.5)), Paint()..color = accent.withValues(alpha: 0.8));
    canvas.drawPath(Path()..moveTo(16, -2.5)..lineTo(23, 0)..lineTo(16, 2.5)..close(), Paint()..color = paper);
    canvas.drawPath(Path()..moveTo(16, -2.5)..lineTo(23, 0)..lineTo(16, 2.5)..close(), _line(edge, 0.8));
    canvas.restore();

    // Desk clock with a ticking second hand.
    final clock = Offset(w * 0.68, h * 0.42);
    canvas.drawCircle(clock + const Offset(0, 3), 20, shadow);
    canvas.drawCircle(clock, 20, Paint()..color = paper);
    canvas.drawCircle(clock, 20, _line(ink.withValues(alpha: 0.55), 1.6));
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * math.pi * 2;
      final r0 = i % 3 == 0 ? 14.5 : 16.5;
      canvas.drawLine(clock + Offset(math.cos(a), math.sin(a)) * r0, clock + Offset(math.cos(a), math.sin(a)) * 18, _line(edge, 1));
    }
    final now = DateTime.now();
    final hourA = ((now.hour % 12) + now.minute / 60) / 12 * math.pi * 2 - math.pi / 2;
    final minA = now.minute / 60 * math.pi * 2 - math.pi / 2;
    final sec = now.second;
    final secA = sec / 60 * math.pi * 2 - math.pi / 2;
    canvas.drawLine(clock, clock + Offset(math.cos(hourA), math.sin(hourA)) * 9, _line(ink, 2));
    canvas.drawLine(clock, clock + Offset(math.cos(minA), math.sin(minA)) * 13, _line(ink, 1.4));
    canvas.drawLine(clock, clock + Offset(math.cos(secA), math.sin(secA)) * 15, _line(accent, 1));
    canvas.drawCircle(clock, 1.8, Paint()..color = accent);
    // Feet.
    canvas.drawLine(clock + const Offset(-12, 16), clock + const Offset(-16, 24), _line(ink.withValues(alpha: 0.55), 1.6));
    canvas.drawLine(clock + const Offset(12, 16), clock + const Offset(16, 24), _line(ink.withValues(alpha: 0.55), 1.6));

    // Mug with steam.
    final mug = Offset(w * 0.88, h - 24);
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: mug, width: 18, height: 22), const Radius.circular(3));
    canvas.drawRRect(body.shift(const Offset(0, 2)), shadow);
    canvas.drawRRect(body, Paint()..color = paper);
    canvas.drawRRect(body, _line(ink.withValues(alpha: 0.5), 1.2));
    canvas.drawArc(Rect.fromCenter(center: mug + const Offset(10, 0), width: 10, height: 11), -math.pi / 2, math.pi, false, _line(ink.withValues(alpha: 0.5), 1.2));
    for (var i = 0; i < 2; i++) {
      final phase = (t + i * 0.5) % 1.0;
      final steam = Path();
      final x0 = mug.dx - 3 + i * 6;
      final y0 = mug.dy - 14;
      steam.moveTo(x0, y0);
      for (var y = 0.0; y <= 16; y += 2) {
        steam.lineTo(x0 + math.sin((y / 16 + phase) * math.pi * 2) * 2.2, y0 - y - phase * 4);
      }
      canvas.drawPath(steam, _line(edge.withValues(alpha: edge.a * (1 - phase)), 1.1));
    }
  }

  @override
  bool shouldRepaint(covariant _DeskPainter old) => old.t != t || old.paper != paper || old.accent != accent;
}
