import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'craft_bus.dart';

/// Colours a craft flourish is drawn in: [paper] behind, [ink] for lines and
/// type, [accent] for the moment itself and [tint] for mood-coloured pieces.
class CraftInk {
  final Color paper;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color tint;

  /// Editorial draws hairlines only; Cards fills, shades and glows.
  final bool editorial;

  const CraftInk({
    required this.paper,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.tint,
    required this.editorial,
  });

  double get stroke => editorial ? 1.3 : 2.0;
}

/// Mood names to watercolour tints (no greens or tans, to match the app palette).
Color moodTint(String? mood, Color fallback) {
  final m = (mood ?? '').toLowerCase();
  if (m.contains('happ') || m.contains('joy') || m.contains('excit') || m.contains('bright')) return const Color(0xFFE0A030);
  if (m.contains('calm') || m.contains('seren') || m.contains('peace') || m.contains('relax')) return const Color(0xFF5B8DB8);
  if (m.contains('reflect') || m.contains('thought') || m.contains('nostal')) return const Color(0xFF8A6FB0);
  if (m.contains('sad') || m.contains('low') || m.contains('tired') || m.contains('melan')) return const Color(0xFF6A7A8C);
  if (m.contains('anx') || m.contains('stress') || m.contains('angr') || m.contains('frust')) return const Color(0xFFC0645A);
  if (m.contains('grat') || m.contains('love') || m.contains('warm')) return const Color(0xFFD07A8A);
  if (m.contains('energ') || m.contains('motiv') || m.contains('focus')) return const Color(0xFFE07A3A);
  return fallback;
}

/// Eased progress of [t] through the window [a]–[b].
double _iv(double t, double a, double b, [Curve curve = Curves.easeOutCubic]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Paints one frame of a [CraftCue] at timeline position [t] (0–1) into a square stage.
class CraftPainter extends CustomPainter {
  final CraftEvent event;
  final double t;
  final CraftInk c;

  CraftPainter(this.event, this.t, this.c);

  late Canvas _cv;

  Paint _fill(Color color) => Paint()..color = color;

  Paint _stroke(Color color, [double? width]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width ?? c.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Fills in Cards; paper-filled hairline in Editorial.
  void _shape(Path p, Color fill, {Color? edge}) {
    _cv.drawPath(p, _fill(c.editorial ? c.paper : fill));
    _cv.drawPath(p, _stroke(edge ?? (c.editorial ? c.ink : fill.withValues(alpha: 1)).withValues(alpha: c.editorial ? 0.85 : 0.0)));
  }

  void _shadow(Path p, {double blur = 8, double dy = 4, double alpha = 0.25}) {
    if (c.editorial) return;
    _cv.drawPath(
      p.shift(Offset(0, dy)),
      Paint()
        ..color = Colors.black.withValues(alpha: alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
    );
  }

  void _text(String s, Offset center, double size,
      {Color? color, FontWeight weight = FontWeight.w700, double spacing = 0.6, double maxWidth = 200, String family = 'DM Sans'}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: GoogleFonts.getFont(family, fontSize: size, fontWeight: weight, letterSpacing: spacing, color: color ?? c.ink),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    tp.paint(_cv, center - Offset(tp.width / 2, tp.height / 2));
  }

  Path _partial(Path p, double f) {
    final out = Path();
    if (f <= 0) return out;
    for (final m in p.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * f.clamp(0.0, 1.0)), Offset.zero);
    }
    return out;
  }

  Path _dashed(Path p, double f, {double dash = 5, double gap = 4}) {
    final out = Path();
    for (final m in p.computeMetrics()) {
      final end = m.length * f.clamp(0.0, 1.0);
      for (var d = 0.0; d < end; d += dash + gap) {
        out.addPath(m.extractPath(d, math.min(d + dash, end)), Offset.zero);
      }
    }
    return out;
  }

  /// A few ink droplets thrown out from [o].
  void _splatter(Offset o, double p, Color color, {int n = 10, double reach = 40}) {
    if (p <= 0 || p >= 1) return;
    final paint = _fill(color.withValues(alpha: (1 - p) * 0.6));
    for (var i = 0; i < n; i++) {
      final a = i / n * math.pi * 2 + 0.3;
      final d = reach * 0.6 + p * reach * (0.6 + 0.4 * ((i * 37) % 7) / 7);
      canvas.drawCircle(o + Offset(math.cos(a) * d, math.sin(a) * d * 0.7), (1 - p) * 2.6 + 0.6, paint);
    }
  }

  Canvas get canvas => _cv;

  @override
  void paint(Canvas canvas, Size size) {
    _cv = canvas;
    // Every scene is drawn on a 120×120 grid and scaled to the stage.
    final s = math.min(size.width, size.height) / 120;
    canvas.save();
    canvas.translate((size.width - 120 * s) / 2, (size.height - 120 * s) / 2);
    canvas.scale(s);
    switch (event.cue) {
      case CraftCue.inkTick:
        _inkTick();
      case CraftCue.doneStamp:
        _doneStamp();
      case CraftCue.stickyPeel:
        _stickyPeel();
      case CraftCue.calendarTear:
        _calendarTear();
      case CraftCue.cardFly:
        _cardFly();
      case CraftCue.typewriter:
        _typewriter();
      case CraftCue.folderTuck:
        _folderTuck();
      case CraftCue.pushPin:
        _pushPin();
      case CraftCue.sprout:
      case CraftCue.bloom:
        paintSprout(canvas, event.stage, _iv(t, 0.05, 0.75), bloom: event.cue == CraftCue.bloom ? _iv(t, 0.55, 0.95, Curves.easeOutBack) : 0);
      case CraftCue.holePunch:
        _holePunch();
      case CraftCue.abacusBead:
        _abacus();
      case CraftCue.polaroid:
        _polaroid(tape: false);
      case CraftCue.washiTape:
        _polaroid(tape: true);
      case CraftCue.pressedFlower:
        _pressedFlower();
      case CraftCue.inkBlot:
        _inkBlot();
      case CraftCue.coinJar:
        _coinJar();
      case CraftCue.budgetGauge:
        _gauge();
      case CraftCue.shredder:
        _shredder();
      case CraftCue.toteBag:
        _tote();
      case CraftCue.hangerSwing:
        _hanger();
      case CraftCue.tagPunch:
        _tagPunch();
      case CraftCue.passportStamp:
        _stamp('ARRIVED', event.label ?? '');
      case CraftCue.mapPin:
        _mapPin();
      case CraftCue.boardingPass:
        _boardingPass();
      case CraftCue.crumple:
        _crumple(reverse: false);
      case CraftCue.uncrumple:
        _crumple(reverse: true);
      case CraftCue.postbox:
        _postbox();
      case CraftCue.padlock:
        _padlock();
      case CraftCue.safeDial:
        _safeDial();
      case CraftCue.libraryCard:
        _libraryCard();
      case CraftCue.flipbook:
        _flipbook();
    }
    canvas.restore();
  }

  // ---------------------------------------------------------------- tasks & planner

  void _inkTick() {
    final box = RRect.fromRectAndRadius(const Rect.fromLTWH(34, 34, 52, 52), Radius.circular(c.editorial ? 2 : 12));
    if (!c.editorial) _cv.drawRRect(box, _fill(c.accent.withValues(alpha: 0.10 + 0.08 * _iv(t, 0.4, 0.8))));
    _cv.drawRRect(box, _stroke(c.ink.withValues(alpha: 0.5), 1.4));
    final tick = Path()
      ..moveTo(44, 61)
      ..quadraticBezierTo(50, 66, 55, 73)
      ..quadraticBezierTo(64, 54, 80, 41);
    final p = _iv(t, 0.08, 0.5, Curves.easeInOutCubic);
    final bleed = _iv(t, 0.45, 0.95);
    if (bleed > 0) {
      _cv.drawPath(
        tick,
        Paint()
          ..color = c.accent.withValues(alpha: 0.28 * (1 - bleed * 0.4))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 + bleed * 7
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 + bleed * 3),
      );
    }
    _cv.drawPath(_partial(tick, p), _stroke(c.accent, c.editorial ? 3 : 4.5));
    // The nib that draws it.
    if (p > 0 && p < 1) {
      final m = tick.computeMetrics().first;
      final pos = m.getTangentForOffset(m.length * p)!.position;
      _cv.drawCircle(pos, 2.4, _fill(c.ink));
    }
  }

  void _stamp(String top, String bottom) {
    final hit = _iv(t, 0.0, 0.34, Curves.easeInCubic);
    final scale = 2.2 - hit * 1.2;
    final spread = _iv(t, 0.32, 0.9);
    _cv.save();
    _cv.translate(60, 60);
    if (hit >= 1) _splatter(Offset.zero, spread, c.accent, reach: 46);
    _cv.rotate(-0.16);
    _cv.scale(scale);
    final alpha = (0.2 + hit * 0.8).clamp(0.0, 1.0);
    final ink = c.accent.withValues(alpha: alpha * 0.92);
    final r = RRect.fromRectAndRadius(const Rect.fromLTWH(-46, -22, 92, 44), const Radius.circular(5));
    _cv.drawRRect(r, _stroke(ink, 2.6));
    _cv.drawRRect(r.deflate(4), _stroke(ink, 1));
    _text(top, Offset(0, bottom.isEmpty ? 0 : -6), bottom.isEmpty ? 18 : 15, color: ink, weight: FontWeight.w900, spacing: 3, family: 'Courier Prime');
    if (bottom.isNotEmpty) _text(bottom.toUpperCase(), const Offset(0, 11), 8.5, color: ink, spacing: 1.4, maxWidth: 80);
    // Worn rubber: a few paper-coloured flecks.
    if (hit >= 1) {
      final fleck = _fill(c.paper.withValues(alpha: 0.7));
      for (var i = 0; i < 14; i++) {
        _cv.drawCircle(Offset(-40 + (i * 23) % 80, -18 + (i * 17) % 36), 0.9 + (i % 3) * 0.4, fleck);
      }
    }
    _cv.restore();
  }

  void _doneStamp() => _stamp('DONE', event.label ?? 'All clear today');

  void _stickyPeel() {
    final peel = _iv(t, 0.05, 0.45, Curves.easeInOut);
    final fly = _iv(t, 0.45, 1.0, Curves.easeInCubic);
    final note = Color.lerp(c.accent, const Color(0xFFF6E7A1), c.editorial ? 0 : 0.78)!;
    _cv.save();
    _cv.translate(60 + fly * 70, 60 - fly * 80);
    _cv.rotate(fly * 0.9 + math.sin(fly * math.pi * 4) * 0.08 * fly);
    final scale = 1 - fly * 0.35;
    _cv.scale(scale);
    final fold = 6 + peel * 26;
    final body = Path()
      ..moveTo(-34, -34)
      ..lineTo(34, -34)
      ..lineTo(34, 34 - fold)
      ..lineTo(34 - fold, 34)
      ..lineTo(-34, 34)
      ..close();
    _shadow(body, blur: 6 + peel * 6, dy: 3 + peel * 5);
    _shape(body, note);
    for (var i = 0; i < 3; i++) {
      _cv.drawLine(Offset(-24, -14 + i * 12.0), Offset(i == 2 ? 4 : 22, -14 + i * 12.0), _stroke(c.ink.withValues(alpha: 0.35), 1.2));
    }
    final flap = Path()
      ..moveTo(34, 34 - fold)
      ..lineTo(34 - fold, 34)
      ..lineTo(34 - fold * 1.05, 34 - fold * 1.05)
      ..close();
    _cv.drawPath(flap, _fill(c.editorial ? c.paper : Color.lerp(note, Colors.black, 0.18)!));
    _cv.drawPath(flap, _stroke(c.ink.withValues(alpha: 0.6), 1));
    _cv.restore();
  }

  void _calendarTear() {
    final day = event.stage <= 0 ? DateTime.now().day : event.stage;
    final next = event.label ?? '${day + 1}';
    final lift = _iv(t, 0.05, 0.3);
    final fall = _iv(t, 0.3, 1.0, Curves.easeInQuad);
    const page = Rect.fromLTWH(24, 30, 72, 70);
    // Binding and the page beneath.
    final under = RRect.fromRectAndRadius(page, const Radius.circular(4));
    _shadow(Path()..addRRect(under));
    _cv.drawRRect(under, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRRect(under, _stroke(c.ink.withValues(alpha: 0.5), 1));
    _text(next, const Offset(60, 70), 30, family: 'Bodoni Moda', weight: FontWeight.w800);
    // The torn page.
    _cv.save();
    _cv.translate(60, 30);
    _cv.translate(fall * 18, fall * 70);
    _cv.rotate(-lift * 0.06 + fall * 0.7);
    _cv.scale(1, 1 - fall * 0.5);
    final top = RRect.fromRectAndRadius(const Rect.fromLTWH(-36, 0, 72, 70), const Radius.circular(4));
    _cv.drawRRect(top, _fill(c.editorial ? c.paper : const Color(0xFFFBFAF7)));
    _cv.drawRRect(top, _stroke(c.ink.withValues(alpha: 0.6), 1));
    _cv.drawRect(const Rect.fromLTWH(-36, 0, 72, 14), _fill(c.accent.withValues(alpha: (1 - fall) * (c.editorial ? 0.25 : 0.9))));
    _text('$day', const Offset(0, 42), 30, family: 'Bodoni Moda', weight: FontWeight.w800, color: c.ink.withValues(alpha: 1 - fall * 0.6));
    // Ragged torn edge along the top.
    final rag = Path()..moveTo(-36, 0);
    for (var x = -36.0; x <= 36; x += 4) {
      rag.lineTo(x, (x ~/ 4).isEven ? 0 : 2.2 * lift);
    }
    _cv.drawPath(rag, _stroke(c.ink.withValues(alpha: 0.4), 0.8));
    _cv.restore();
    // Binding bar stays put.
    _cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 24, 80, 8), const Radius.circular(3)), _fill(c.ink));
    for (final x in [36.0, 84.0]) {
      _cv.drawCircle(Offset(x, 22), 3, _stroke(c.ink, 1.6));
    }
  }

  void _cardFly() {
    final p = _iv(t, 0.0, 0.7, Curves.easeInOutCubic);
    final land = _iv(t, 0.68, 0.9);
    // Target day slot.
    final slot = RRect.fromRectAndRadius(const Rect.fromLTWH(70, 62, 40, 40), const Radius.circular(6));
    _cv.drawRRect(slot, _stroke(c.ink.withValues(alpha: 0.35 + land * 0.4), 1.2));
    _text(event.label ?? 'Later', const Offset(90, 56), 8.5, color: c.muted, maxWidth: 60);
    // Dashed flight trail.
    final trail = Path()
      ..moveTo(18, 92)
      ..quadraticBezierTo(40, 10, 90, 80);
    _cv.drawPath(_dashed(trail, p, dash: 3, gap: 4), _stroke(c.accent.withValues(alpha: 0.6 * (1 - land)), 1.2));
    final m = trail.computeMetrics().first;
    final tan = m.getTangentForOffset(m.length * p)!;
    _cv.save();
    _cv.translate(tan.position.dx, tan.position.dy);
    _cv.rotate((1 - land) * (-tan.angle * 0.5));
    final squash = land > 0 && land < 1 ? 1 - math.sin(land * math.pi) * 0.18 : 1.0;
    _cv.scale(1 / squash, squash);
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(-16, -12, 32, 24), const Radius.circular(4));
    _shadow(Path()..addRRect(card), blur: 4, dy: 3);
    _cv.drawRRect(card, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRRect(card, _stroke(c.accent, 1.4));
    _cv.drawLine(const Offset(-10, -3), const Offset(10, -3), _stroke(c.ink.withValues(alpha: 0.6), 1.4));
    _cv.drawLine(const Offset(-10, 4), const Offset(4, 4), _stroke(c.ink.withValues(alpha: 0.35), 1.2));
    _cv.restore();
    if (land > 0) _splatter(const Offset(90, 84), land, c.muted, n: 6, reach: 18);
  }

  // ---------------------------------------------------------------- notes

  void _typewriter() {
    final raw = (event.label ?? 'Untitled').trim();
    final title = raw.isEmpty ? 'Untitled' : (raw.length > 16 ? '${raw.substring(0, 15)}…' : raw);
    final shown = (title.length * _iv(t, 0.08, 0.6, Curves.linear)).floor();
    final ding = _iv(t, 0.62, 0.95);
    final carriage = ding > 0 ? -math.sin(ding * math.pi) * 6 : (1 - shown / math.max(1, title.length)) * 10;
    // Paper.
    final paper = RRect.fromRectAndRadius(Rect.fromLTWH(26 + carriage, 14, 68, 64), const Radius.circular(2));
    _shadow(Path()..addRRect(paper), blur: 4, dy: 2);
    _cv.drawRRect(paper, _fill(c.editorial ? c.paper : const Color(0xFFFDFCF8)));
    _cv.drawRRect(paper, _stroke(c.ink.withValues(alpha: 0.4), 1));
    final typed = title.substring(0, shown.clamp(0, title.length));
    final tp = TextPainter(
      text: TextSpan(text: typed, style: GoogleFonts.courierPrime(fontSize: 8.5, fontWeight: FontWeight.w700, color: c.ink)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 62);
    tp.paint(_cv, Offset(30 + carriage, 30));
    if (ding <= 0 && (t * 12).floor().isEven) {
      _cv.drawLine(Offset(30 + carriage + tp.width + 1, 30), Offset(30 + carriage + tp.width + 1, 40), _stroke(c.accent, 1.2));
    }
    // Machine body.
    final body = Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(14, 70, 92, 34), const Radius.circular(8)));
    _shadow(body);
    _shape(body, c.editorial ? c.paper : const Color(0xFF26262E));
    _cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(18, 66, 84, 8), const Radius.circular(4)), _fill(c.editorial ? c.ink : const Color(0xFF3A3A44)));
    for (var row = 0; row < 2; row++) {
      for (var k = 0; k < 7; k++) {
        final pressed = ding <= 0 && (shown + k + row) % 5 == 0;
        _cv.drawCircle(
          Offset(26 + k * 11.3 + row * 5, 84 + row * 10 + (pressed ? 1.2 : 0)),
          3.6,
          c.editorial ? _stroke(c.ink.withValues(alpha: 0.7), 1) : _fill(pressed ? c.accent : const Color(0xFFE9E6DD)),
        );
      }
    }
    // Bell.
    if (ding > 0) {
      for (var i = 0; i < 5; i++) {
        final a = -math.pi / 2 + (i - 2) * 0.35;
        final r0 = 6 + ding * 6;
        _cv.drawLine(Offset(104 + math.cos(a) * r0, 22 + math.sin(a) * r0), Offset(104 + math.cos(a) * (r0 + 6), 22 + math.sin(a) * (r0 + 6)),
            _stroke(c.accent.withValues(alpha: 1 - ding), 1.4));
      }
      _cv.drawCircle(const Offset(104, 22), 4, _fill(c.accent));
    }
  }

  void _folderTuck() {
    final fold = _iv(t, 0.05, 0.35, Curves.easeInOut);
    final slide = _iv(t, 0.35, 0.8, Curves.easeInCubic);
    // Folder back.
    final back = Path()
      ..moveTo(16, 56)
      ..lineTo(16, 44)
      ..lineTo(46, 44)
      ..lineTo(52, 50)
      ..lineTo(104, 50)
      ..lineTo(104, 104)
      ..lineTo(16, 104)
      ..close();
    const manila = Color(0xFFD9B26A);
    _shadow(back);
    _shape(back, c.editorial ? c.paper : Color.lerp(manila, c.accent, 0.15)!);
    // Sheet: folds in half, then drops into the pocket.
    _cv.save();
    _cv.translate(60, 26 + slide * 52);
    final h = 40 * (1 - fold * 0.5);
    final sheet = Rect.fromLTWH(-24, -h / 2, 48, h);
    _cv.drawRect(sheet, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRect(sheet, _stroke(c.ink.withValues(alpha: 0.55), 1));
    if (fold > 0) _cv.drawLine(Offset(-24, sheet.bottom - 1), Offset(24, sheet.bottom - 1), _stroke(c.ink.withValues(alpha: 0.3 * fold), 0.8));
    for (var i = 0; i < 3; i++) {
      final y = sheet.top + 8 + i * 8 * (1 - fold * 0.5);
      _cv.drawLine(Offset(-16, y), Offset(i == 2 ? 2 : 16, y), _stroke(c.ink.withValues(alpha: 0.3), 1));
    }
    _cv.restore();
    // Folder front pocket.
    final front = Path()
      ..moveTo(12, 66)
      ..lineTo(108, 66)
      ..lineTo(104, 104)
      ..lineTo(16, 104)
      ..close();
    _shape(front, c.editorial ? c.paper : manila);
    if (c.editorial) _cv.drawPath(front, _stroke(c.ink, 1.2));
    _text((event.label ?? 'Folder').toUpperCase(), const Offset(60, 86), 8.5,
        color: c.editorial ? c.accent : const Color(0xFF4A3510), weight: FontWeight.w800, spacing: 1.6, maxWidth: 84);
  }

  void _pushPin() {
    final drop = _iv(t, 0.0, 0.32, Curves.easeInCubic);
    final wob = _iv(t, 0.32, 1.0, Curves.linear);
    final angle = drop >= 1 ? math.sin(wob * math.pi * 5) * math.exp(-wob * 4) * 0.12 : -0.04;
    _cv.save();
    _cv.translate(60, 40);
    _cv.rotate(angle);
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(-34, -6, 68, 62), Radius.circular(c.editorial ? 1 : 6));
    _shadow(Path()..addRRect(card));
    _cv.drawRRect(card, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRRect(card, _stroke(c.ink.withValues(alpha: 0.45), 1));
    for (var i = 0; i < 4; i++) {
      _cv.drawLine(Offset(-24, 14 + i * 10.0), Offset(i == 3 ? 6 : 24, 14 + i * 10.0), _stroke(c.ink.withValues(alpha: 0.28), 1.2));
    }
    _cv.restore();
    // Pin falls into the card's top centre.
    final y = _lerp(-30, 38, drop);
    _cv.drawLine(Offset(60, y), Offset(60, y + 10), _stroke(c.muted, 1.6));
    final head = Offset(60, y - 2);
    if (!c.editorial) {
      _cv.drawCircle(head + const Offset(1, 3), 8, Paint()..color = Colors.black.withValues(alpha: 0.2)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      _cv.drawCircle(head, 8, Paint()..shader = RadialGradient(colors: [Color.lerp(c.accent, Colors.white, 0.45)!, c.accent], center: const Alignment(-0.4, -0.4)).createShader(Rect.fromCircle(center: head, radius: 8)));
    } else {
      _cv.drawCircle(head, 7, _fill(c.paper));
      _cv.drawCircle(head, 7, _stroke(c.accent, 1.6));
    }
    if (drop >= 1) _splatter(const Offset(60, 38), wob * 2, c.accent, n: 6, reach: 14);
  }

  // ---------------------------------------------------------------- habits

  /// A potted plant at [stage] (1–7 grows it, 0 is a bare seed); [grow] eases the
  /// newest stage in, [bloom] opens the flower and [droop] bends it after a miss.
  void paintSprout(Canvas canvas, int stage, double grow, {double bloom = 0, double droop = 0}) {
    final s = stage.clamp(0, 7);
    final h = _lerp(math.max(0, s - 1) * 7.0, s * 7.0, grow);
    final leafColor = c.editorial ? c.ink : Color.lerp(c.accent, const Color(0xFF7C9CC4), 0.35)!;
    // Pot.
    final pot = Path()
      ..moveTo(40, 86)
      ..lineTo(80, 86)
      ..lineTo(74, 110)
      ..lineTo(46, 110)
      ..close();
    _shadow(pot, blur: 5, dy: 3, alpha: 0.2);
    _shape(pot, c.editorial ? c.paper : Color.lerp(c.accent, Colors.black, 0.25)!);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(37, 82, 46, 7), const Radius.circular(2)),
        c.editorial ? _stroke(c.ink, 1.2) : _fill(c.accent));
    if (s == 0) {
      canvas.drawOval(Rect.fromCenter(center: const Offset(60, 82), width: 6, height: 4), _fill(c.ink));
      return;
    }
    // Stem, bending toward the right as it droops.
    final top = Offset(60 + droop * 14, 84 - h + droop * h * 0.3);
    final stem = Path()
      ..moveTo(60, 84)
      ..quadraticBezierTo(58, 84 - h * 0.6, top.dx, top.dy);
    canvas.drawPath(stem, _stroke(leafColor, c.editorial ? 1.4 : 2.4));
    // Leaves alternate up the stem.
    final m = stem.computeMetrics().first;
    final leaves = math.min(s, 6);
    for (var i = 0; i < leaves; i++) {
      final along = (i + 1) / (leaves + 1);
      final appear = i == leaves - 1 ? grow : 1.0;
      final tan = m.getTangentForOffset(m.length * along);
      if (tan == null || appear <= 0) continue;
      final side = i.isEven ? 1.0 : -1.0;
      canvas.save();
      canvas.translate(tan.position.dx, tan.position.dy);
      canvas.rotate(side * (0.9 + droop * 0.6));
      canvas.scale(appear);
      final leaf = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(5 * side, -6, 0, -13)
        ..quadraticBezierTo(-5 * side, -6, 0, 0);
      if (c.editorial) {
        canvas.drawPath(leaf, _stroke(c.ink, 1.1));
      } else {
        canvas.drawPath(leaf, _fill(leafColor.withValues(alpha: 0.85)));
      }
      canvas.restore();
    }
    // Bud, then the bloom.
    if (s >= 6 || bloom > 0) {
      final open = bloom;
      final bud = c.editorial ? c.accent : const Color(0xFFE0A030);
      if (open <= 0) {
        canvas.drawOval(Rect.fromCenter(center: top, width: 6, height: 8), _fill(c.accent));
      } else {
        for (var i = 0; i < 6; i++) {
          final a = i / 6 * math.pi * 2;
          final p = top + Offset(math.cos(a), math.sin(a)) * 6 * open;
          canvas.drawCircle(p, 5 * open, c.editorial ? _stroke(c.accent, 1.2) : _fill(c.accent.withValues(alpha: 0.9)));
        }
        canvas.drawCircle(top, 3.6 * open, _fill(bud));
        if (!c.editorial) {
          for (var i = 0; i < 8; i++) {
            final a = i / 8 * math.pi * 2 + 0.2;
            final r = 14 + open * 10;
            canvas.drawCircle(top + Offset(math.cos(a), math.sin(a)) * r, 1.4 * (1 - _iv(t, 0.8, 1)), _fill(bud));
          }
        }
      }
    }
  }

  void _holePunch() {
    final n = event.stage.clamp(1, 10);
    final punch = _iv(t, 0.1, 0.3, Curves.easeInCubic);
    final chad = _iv(t, 0.3, 1.0, Curves.easeInQuad);
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(14, 34, 92, 56), Radius.circular(c.editorial ? 2 : 8));
    _shadow(Path()..addRRect(card));
    _cv.drawRRect(card, _fill(c.editorial ? c.paper : const Color(0xFFFBF8F2)));
    _cv.drawRRect(card, _stroke(c.ink.withValues(alpha: 0.55), 1.1));
    _text('DAILY CARD', const Offset(60, 42), 7, color: c.muted, spacing: 2);
    for (var i = 0; i < 10; i++) {
      final o = Offset(26 + (i % 5) * 17.0, 58 + (i ~/ 5) * 18.0);
      final done = i < n - 1 || (i == n - 1 && punch >= 1);
      _cv.drawCircle(o, 5.5, _stroke(c.ink.withValues(alpha: 0.35), 1));
      if (done) _cv.drawCircle(o, 4.4, _fill(c.editorial ? c.ink : const Color(0xFF15151B)));
    }
    final target = Offset(26 + ((n - 1) % 5) * 17.0, 58 + ((n - 1) ~/ 5) * 18.0);
    // Punch head comes down onto the slot.
    final head = Rect.fromCenter(center: target - Offset(0, 22 * (1 - punch) + 8), width: 18, height: 12);
    if (chad < 0.4) {
      _cv.drawRRect(RRect.fromRectAndRadius(head, const Radius.circular(3)), c.editorial ? _stroke(c.ink, 1.2) : _fill(c.accent));
    }
    if (chad > 0) {
      _cv.drawCircle(target + Offset(chad * 8, chad * 40), 4.4, c.editorial ? _stroke(c.ink, 1) : _fill(c.accent.withValues(alpha: 1 - chad * 0.6)));
    }
  }

  void _abacus() {
    final count = event.stage.clamp(1, 10);
    final slide = _iv(t, 0.05, 0.55, Curves.easeOutBack);
    final frame = RRect.fromRectAndRadius(const Rect.fromLTWH(10, 28, 100, 64), const Radius.circular(6));
    _cv.drawRRect(frame, _stroke(c.editorial ? c.ink : const Color(0xFF7A5230), c.editorial ? 1.4 : 4));
    for (var row = 0; row < 3; row++) {
      final y = 42.0 + row * 18;
      _cv.drawLine(Offset(14, y), Offset(106, y), _stroke(c.muted.withValues(alpha: 0.7), 1));
      final active = row == 1;
      final beads = active ? 10 : 6;
      for (var b = 0; b < beads; b++) {
        double x;
        if (!active) {
          x = 84 + (b - beads / 2) * 7.0;
        } else if (b < count - 1) {
          x = 22 + b * 8.4;
        } else if (b == count - 1) {
          x = _lerp(102 - (10 - count) * 8.4, 22 + b * 8.4, slide);
        } else {
          x = 102 - (9 - b) * 8.4;
        }
        final r = Rect.fromCenter(center: Offset(x, y), width: 8, height: 11);
        if (c.editorial) {
          _cv.drawOval(r, _fill(c.paper));
          _cv.drawOval(r, _stroke(active && b < count ? c.accent : c.ink, 1.2));
        } else {
          _cv.drawOval(r, _fill(active && b < count ? c.accent : const Color(0xFFB58A5A)));
          _cv.drawOval(r.deflate(2.5).shift(const Offset(-1, -1.5)), _fill(Colors.white.withValues(alpha: 0.25)));
        }
      }
    }
    _text('$count', const Offset(60, 106), 13, family: 'Bodoni Moda', weight: FontWeight.w800, color: c.accent);
  }

  // ---------------------------------------------------------------- journal & moodboard

  void _polaroid({required bool tape}) {
    final rise = _iv(t, 0.0, 0.3);
    final develop = _iv(t, tape ? 0.05 : 0.25, tape ? 0.45 : 0.95, Curves.easeInOut);
    final stretch = _iv(t, 0.45, 0.8, Curves.easeOutBack);
    _cv.save();
    _cv.translate(60, 62 + (1 - rise) * 14);
    _cv.rotate(tape ? -0.05 : 0.04);
    final frame = RRect.fromRectAndRadius(const Rect.fromLTWH(-36, -42, 72, 84), const Radius.circular(2));
    _shadow(Path()..addRRect(frame), blur: 8, dy: 5);
    _cv.drawRRect(frame, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRRect(frame, _stroke(c.ink.withValues(alpha: c.editorial ? 0.7 : 0.12), 1));
    const photo = Rect.fromLTWH(-30, -36, 60, 58);
    _cv.save();
    _cv.clipRect(photo);
    _cv.drawRect(photo, _fill(const Color(0xFF5E5E66)));
    if (develop > 0) {
      final scene = Paint()
        ..shader = ui.Gradient.linear(photo.topCenter, photo.bottomCenter, [
          Color.lerp(c.tint, const Color(0xFF9CC4E8), 0.5)!.withValues(alpha: develop),
          Color.lerp(c.tint, const Color(0xFFF4C27A), 0.4)!.withValues(alpha: develop),
        ]);
      _cv.drawRect(photo, scene);
      _cv.drawCircle(const Offset(10, -16), 7, _fill(const Color(0xFFFFF1C9).withValues(alpha: develop)));
      final hills = Path()
        ..moveTo(-30, 10)
        ..quadraticBezierTo(-12, -6, 4, 8)
        ..quadraticBezierTo(18, -2, 30, 6)
        ..lineTo(30, 22)
        ..lineTo(-30, 22)
        ..close();
      _cv.drawPath(hills, _fill(Color.lerp(c.tint, Colors.black, 0.35)!.withValues(alpha: develop)));
    }
    _cv.restore();
    if (event.label != null && event.label!.isNotEmpty) {
      _text(event.label!, const Offset(0, 32), 7.5, family: 'Courier Prime', color: c.ink.withValues(alpha: 0.75), maxWidth: 64);
    }
    _cv.restore();
    if (tape && stretch > 0) {
      _cv.save();
      _cv.translate(60, 22 + (1 - rise) * 14);
      _cv.rotate(-0.12);
      final w = 54 * stretch;
      final strip = Rect.fromLTWH(-27, -7, w, 14);
      final washi = c.editorial ? c.accent.withValues(alpha: 0.18) : c.accent.withValues(alpha: 0.55);
      final zig = Path()..moveTo(strip.left, strip.top);
      zig.lineTo(strip.right, strip.top);
      for (var i = 0; i <= 4; i++) {
        zig.lineTo(strip.right + (i.isEven ? 0 : -2), strip.top + i * 3.5);
      }
      zig.lineTo(strip.left, strip.bottom);
      zig.close();
      _cv.drawPath(zig, _fill(washi));
      if (c.editorial) _cv.drawPath(zig, _stroke(c.accent, 0.8));
      for (var x = strip.left + 4; x < strip.right - 2; x += 7) {
        _cv.drawLine(Offset(x, strip.top + 2), Offset(x + 3, strip.bottom - 2), _stroke(Colors.white.withValues(alpha: c.editorial ? 0 : 0.35), 1.4));
      }
      _cv.restore();
    }
  }

  void _pressedFlower() {
    final drop = _iv(t, 0.0, 0.38, Curves.easeOutCubic);
    final close = _iv(t, 0.45, 0.85, Curves.easeInOutCubic);
    final pageColor = c.editorial ? c.paper : const Color(0xFFFBF8F1);
    final right = Path()
      ..moveTo(60, 38)
      ..quadraticBezierTo(84, 32, 106, 38)
      ..lineTo(106, 96)
      ..quadraticBezierTo(84, 90, 60, 96)
      ..close();
    _shadow(right, blur: 6, dy: 4, alpha: 0.18);
    _cv.drawPath(right, _fill(pageColor));
    _cv.drawPath(right, _stroke(c.ink.withValues(alpha: 0.45), 1));
    // The pressed leaf, tinted by mood.
    _cv.save();
    _cv.translate(84, _lerp(10, 66, drop));
    _cv.rotate(_lerp(-1.2, 0.5, drop));
    final leaf = Path()
      ..moveTo(0, 12)
      ..quadraticBezierTo(10, 0, 0, -14)
      ..quadraticBezierTo(-10, 0, 0, 12);
    _cv.drawPath(leaf, c.editorial ? _stroke(c.tint, 1.2) : _fill(c.tint.withValues(alpha: 0.85)));
    _cv.drawLine(const Offset(0, 12), const Offset(0, -12), _stroke(c.editorial ? c.tint : Colors.white.withValues(alpha: 0.6), 0.8));
    for (var i = 0; i < 3; i++) {
      final y = 6.0 - i * 6;
      _cv.drawLine(Offset(0, y), Offset(4, y - 4), _stroke(c.editorial ? c.tint : Colors.white.withValues(alpha: 0.45), 0.6));
      _cv.drawLine(Offset(0, y), Offset(-4, y - 4), _stroke(c.editorial ? c.tint : Colors.white.withValues(alpha: 0.45), 0.6));
    }
    _cv.restore();
    // Left page swings over the spine to close the book.
    final sx = math.cos(close * math.pi);
    _cv.save();
    _cv.translate(60, 0);
    _cv.scale(sx, 1);
    final left = Path()
      ..moveTo(0, 38)
      ..quadraticBezierTo(-24, 32, -46, 38)
      ..lineTo(-46, 96)
      ..quadraticBezierTo(-24, 90, 0, 96)
      ..close();
    _cv.drawPath(left, _fill(sx < 0 ? (c.editorial ? c.paper : Color.lerp(c.tint, Colors.black, 0.3)!) : pageColor));
    _cv.drawPath(left, _stroke(c.ink.withValues(alpha: 0.5), 1));
    if (sx > 0) {
      for (var i = 0; i < 5; i++) {
        _cv.drawLine(Offset(-38, 48 + i * 9.0), Offset(-8, 48 + i * 9.0), _stroke(c.ink.withValues(alpha: 0.18), 1));
      }
    }
    _cv.restore();
    if (event.label != null && close >= 1) {
      _text(event.label!.toUpperCase(), const Offset(60, 108), 8, color: c.tint, spacing: 1.6, maxWidth: 100);
    }
  }

  void _inkBlot() {
    final grow = _iv(t, 0.0, 0.85);
    final color = c.tint;
    final rnd = math.Random(7);
    for (var i = 0; i < 7; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final d = rnd.nextDouble() * 16 * grow;
      final r = (14 + rnd.nextDouble() * 16) * Curves.easeOut.transform((grow * 1.2 - i * 0.06).clamp(0.0, 1.0));
      _cv.drawCircle(
        Offset(60 + math.cos(a) * d, 56 + math.sin(a) * d),
        r,
        Paint()
          ..color = color.withValues(alpha: c.editorial ? 0.16 : 0.28)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 + grow * 4),
      );
    }
    // Pigment collecting at the edge, the way watercolour dries.
    _cv.drawCircle(const Offset(60, 56), 30 * grow, _stroke(color.withValues(alpha: 0.35 * grow), 1.2));
    _text((event.label ?? event.mood ?? 'Mood').toUpperCase(), const Offset(60, 104), 9,
        color: Color.lerp(color, c.ink, 0.35)!.withValues(alpha: _iv(t, 0.4, 0.8)), spacing: 2.4, maxWidth: 100);
  }

  // ---------------------------------------------------------------- expenses

  void _coinJar() {
    final level = event.fraction.clamp(0.0, 1.0);
    final fill = _iv(t, 0.45, 0.95);
    final jar = Path()
      ..moveTo(36, 40)
      ..lineTo(84, 40)
      ..quadraticBezierTo(92, 46, 92, 58)
      ..lineTo(92, 100)
      ..quadraticBezierTo(92, 108, 84, 108)
      ..lineTo(36, 108)
      ..quadraticBezierTo(28, 108, 28, 100)
      ..lineTo(28, 58)
      ..quadraticBezierTo(28, 46, 36, 40)
      ..close();
    final lvl = _lerp(math.max(0, level - 0.08), level, fill);
    _cv.save();
    _cv.clipPath(jar);
    final top = 106 - lvl * 62;
    _cv.drawRect(Rect.fromLTRB(28, top, 92, 108), _fill(c.editorial ? c.accent.withValues(alpha: 0.18) : const Color(0xFFE2B048)));
    if (!c.editorial) {
      for (var y = top + 6; y < 108; y += 6) {
        for (var x = 32.0 + (y ~/ 6 % 2) * 4; x < 90; x += 8) {
          _cv.drawOval(Rect.fromCenter(center: Offset(x, y), width: 8, height: 3), _stroke(const Color(0xFFB8862A), 0.8));
        }
      }
    }
    _cv.restore();
    if (!c.editorial) _cv.drawPath(jar, _fill(Colors.white.withValues(alpha: 0.08)));
    _cv.drawPath(jar, _stroke(c.ink.withValues(alpha: 0.6), 1.4));
    _cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(32, 32, 56, 9), const Radius.circular(2)), c.editorial ? _stroke(c.ink, 1.2) : _fill(c.muted));
    if (!c.editorial) _cv.drawLine(const Offset(34, 60), const Offset(34, 96), _stroke(Colors.white.withValues(alpha: 0.4), 2));
    // Three coins drop in one after another.
    for (var i = 0; i < 3; i++) {
      final p = _iv(t, 0.05 + i * 0.12, 0.35 + i * 0.12, Curves.easeInQuad);
      if (p <= 0 || p >= 1) continue;
      final o = Offset(52.0 + i * 8, _lerp(-6, top - 4, p));
      final squash = (math.cos(p * math.pi * 6)).abs();
      final r = Rect.fromCenter(center: o, width: 14 * math.max(0.2, squash), height: 14);
      _cv.drawOval(r, c.editorial ? _fill(c.paper) : _fill(const Color(0xFFF2C14E)));
      _cv.drawOval(r, _stroke(c.editorial ? c.accent : const Color(0xFFB8862A), 1.2));
    }
    _text('${(level * 100).round()}%', const Offset(60, 74), 13, family: 'Bodoni Moda', weight: FontWeight.w800,
        color: (c.editorial ? c.ink : const Color(0xFF3A2A08)).withValues(alpha: fill));
  }

  void _gauge() {
    final reading = event.fraction.clamp(0.0, 1.2);
    final swing = _iv(t, 0.05, 0.55, Curves.elasticOut);
    final shake = t > 0.55 ? math.sin(t * 90) * 0.03 * (1 - _iv(t, 0.55, 1)) : 0.0;
    const o = Offset(60, 82);
    const r = 46.0;
    final rect = Rect.fromCircle(center: o, radius: r);
    _cv.drawArc(rect, math.pi, math.pi * 0.75, false, _stroke(c.ink.withValues(alpha: 0.3), 7));
    _cv.drawArc(rect, math.pi * 1.75, math.pi * 0.25, false, _stroke(c.editorial ? c.accent : const Color(0xFFD0485A), 7));
    for (var i = 0; i <= 10; i++) {
      final a = math.pi + i / 10 * math.pi;
      _cv.drawLine(o + Offset(math.cos(a), math.sin(a)) * (r - 12), o + Offset(math.cos(a), math.sin(a)) * (r - (i.isEven ? 18 : 15)), _stroke(c.ink.withValues(alpha: 0.5), 1));
    }
    final a = math.pi + (reading / 1.2 * math.pi) * swing + shake;
    final tip = o + Offset(math.cos(a), math.sin(a)) * (r - 8);
    _cv.drawLine(o, tip, _stroke(c.accent, 2.4));
    _cv.drawCircle(o, 5, _fill(c.ink));
    _text(event.label ?? 'OVER BUDGET', const Offset(60, 100), 9, color: c.accent, weight: FontWeight.w900, spacing: 2.2, maxWidth: 110);
  }

  void _shredder() {
    final feed = _iv(t, 0.05, 0.7, Curves.linear);
    const slot = 58.0;
    // Receipt descending into the slot (clipped at the slot).
    _cv.save();
    _cv.clipRect(const Rect.fromLTRB(0, 0, 120, slot));
    final top = _lerp(8, slot + 2, feed);
    final receipt = Rect.fromLTWH(38, top, 44, 48);
    _cv.drawRect(receipt, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRect(receipt, _stroke(c.ink.withValues(alpha: 0.5), 1));
    for (var i = 0; i < 4; i++) {
      _cv.drawLine(Offset(43, top + 10 + i * 8), Offset(i.isEven ? 76 : 66, top + 10 + i * 8), _stroke(c.ink.withValues(alpha: 0.3), 1));
    }
    _cv.restore();
    // Strips falling out below.
    final shred = _iv(t, 0.12, 0.85, Curves.linear);
    for (var i = 0; i < 8; i++) {
      final x = 40.0 + i * 5.6;
      final len = 40 * shred * (0.75 + 0.25 * ((i * 5) % 4) / 3);
      final strip = Path()..moveTo(x, slot + 14);
      for (var y = 0.0; y < len; y += 4) {
        strip.lineTo(x + math.sin((y + i * 3) * 0.4) * 1.6, slot + 14 + y);
      }
      _cv.drawPath(strip, _stroke(c.editorial ? c.ink.withValues(alpha: 0.6) : Colors.white, 3.4));
      if (!c.editorial) _cv.drawPath(strip, _stroke(c.ink.withValues(alpha: 0.18), 0.6));
    }
    // Machine.
    final body = Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, slot - 4, 72, 20), const Radius.circular(6)));
    _shadow(body);
    _shape(body, c.editorial ? c.paper : const Color(0xFF2A2A32));
    if (c.editorial) _cv.drawPath(body, _stroke(c.ink, 1.2));
    _cv.drawLine(const Offset(34, slot), const Offset(86, slot), _stroke(c.editorial ? c.ink : Colors.black, 2.4));
    _cv.drawCircle(const Offset(88, slot + 8), 2, _fill(feed < 1 ? c.accent : c.muted));
  }

  // ---------------------------------------------------------------- shopping & wardrobe

  void _tote() {
    final drop = _iv(t, 0.0, 0.45, Curves.easeInQuad);
    final settle = _iv(t, 0.45, 0.9, Curves.elasticOut);
    final sag = (event.stage.clamp(1, 12)) * 0.6 + settle * 2;
    final canvasColor = c.editorial ? c.paper : const Color(0xFFEFE6D6);
    // Handles.
    for (final x in [44.0, 76.0]) {
      final handle = Path()
        ..moveTo(x - 6, 54)
        ..quadraticBezierTo(x, 22, x + 6, 54);
      _cv.drawPath(handle, _stroke(c.editorial ? c.ink : const Color(0xFF8A7B63), 3));
    }
    // The item arcs in over the rim.
    if (drop < 1) {
      final p = Offset(_lerp(102, 62, drop), _lerp(20, 70, drop) - math.sin(drop * math.pi) * 18);
      _cv.save();
      _cv.translate(p.dx, p.dy);
      _cv.rotate(drop * 3);
      final item = RRect.fromRectAndRadius(const Rect.fromLTWH(-8, -8, 16, 16), const Radius.circular(3));
      _cv.drawRRect(item, c.editorial ? _stroke(c.accent, 1.4) : _fill(c.accent));
      _cv.restore();
    }
    final bag = Path()
      ..moveTo(30, 52)
      ..lineTo(90, 52)
      ..lineTo(94, 102 + sag * 0.3)
      ..quadraticBezierTo(60, 106 + sag, 26, 102 + sag * 0.3)
      ..close();
    _shadow(bag, blur: 6, dy: 4, alpha: 0.18);
    _shape(bag, canvasColor);
    if (c.editorial) _cv.drawPath(bag, _stroke(c.ink, 1.3));
    if (!c.editorial) {
      _cv.drawPath(bag, _stroke(const Color(0xFFCFC2A8), 1));
    }
    _text('${event.stage}', Offset(60, 80 + sag * 0.3), 16, family: 'Bodoni Moda', weight: FontWeight.w800, color: c.accent);
  }

  void _hanger() {
    final drop = _iv(t, 0.0, 0.3, Curves.easeOutBack);
    final sw = _iv(t, 0.2, 1.0, Curves.linear);
    final angle = math.sin(sw * math.pi * 4) * math.exp(-sw * 3.2) * 0.35;
    _cv.drawLine(const Offset(10, 22), const Offset(110, 22), _stroke(c.ink, 2.4));
    _cv.save();
    _cv.translate(60, 22 + (1 - drop) * -20);
    _cv.rotate(angle);
    // Hook.
    final hook = Path()
      ..moveTo(0, 14)
      ..lineTo(0, 6)
      ..arcTo(Rect.fromCircle(center: const Offset(-4, 4), radius: 4), 0, -math.pi, false);
    _cv.drawPath(hook, _stroke(c.muted, 1.8));
    final bar = Path()
      ..moveTo(0, 14)
      ..lineTo(-30, 30)
      ..lineTo(30, 30)
      ..close();
    _cv.drawPath(bar, _stroke(c.editorial ? c.ink : const Color(0xFF8A6A48), 2.4));
    // Garment.
    final shirt = Path()
      ..moveTo(-26, 30)
      ..lineTo(-38, 44)
      ..lineTo(-30, 52)
      ..lineTo(-22, 46)
      ..lineTo(-22, 86)
      ..lineTo(22, 86)
      ..lineTo(22, 46)
      ..lineTo(30, 52)
      ..lineTo(38, 44)
      ..lineTo(26, 30)
      ..quadraticBezierTo(0, 40, -26, 30)
      ..close();
    _shadow(shirt, blur: 6, dy: 4, alpha: 0.2);
    _shape(shirt, c.accent);
    if (c.editorial) _cv.drawPath(shirt, _stroke(c.accent, 1.3));
    if (event.label != null) {
      _text(event.label!, const Offset(0, 66), 7.5, color: c.editorial ? c.ink : Colors.white, maxWidth: 40);
    }
    _cv.restore();
  }

  void _tagPunch() {
    final swing = _iv(t, 0.3, 1.0, Curves.linear);
    final punch = _iv(t, 0.15, 0.32, Curves.easeInCubic);
    final angle = math.sin(swing * math.pi * 3) * math.exp(-swing * 3) * 0.2 + 0.08;
    _cv.save();
    _cv.translate(60, 16);
    _cv.drawLine(const Offset(0, 0), Offset(math.sin(angle) * 18, 18), _stroke(c.muted, 1.2));
    _cv.translate(math.sin(angle) * 18, 18);
    _cv.rotate(angle);
    final tag = Path()
      ..moveTo(-12, 0)
      ..lineTo(12, 0)
      ..lineTo(24, 12)
      ..lineTo(24, 86)
      ..lineTo(-24, 86)
      ..lineTo(-24, 12)
      ..close();
    _shadow(tag, blur: 5, dy: 3, alpha: 0.2);
    _shape(tag, c.editorial ? c.paper : const Color(0xFFF6F1E7));
    if (!c.editorial) _cv.drawPath(tag, _stroke(c.ink.withValues(alpha: 0.25), 1));
    _cv.drawCircle(const Offset(0, 8), 3, _stroke(c.ink.withValues(alpha: 0.6), 1));
    _text('WORN', const Offset(0, 24), 8, color: c.muted, spacing: 2);
    final n = event.stage.clamp(1, 8);
    for (var i = 0; i < 8; i++) {
      final o = Offset(-10 + (i % 2) * 20.0, 38 + (i ~/ 2) * 11.0);
      final done = i < n - 1 || (i == n - 1 && punch >= 1);
      _cv.drawCircle(o, 3.6, done ? _fill(c.editorial ? c.ink : const Color(0xFF15151B)) : _stroke(c.ink.withValues(alpha: 0.25), 0.8));
    }
    _cv.restore();
    _text('×${event.stage}', const Offset(96, 100), 14, family: 'Bodoni Moda', weight: FontWeight.w800, color: c.accent);
  }

  // ---------------------------------------------------------------- travel

  void _mapPin() {
    final open = _iv(t, 0.0, 0.25);
    final route = _iv(t, 0.2, 0.7, Curves.easeInOut);
    final pin = _iv(t, 0.62, 0.9, Curves.bounceOut);
    // Three folded panels.
    for (var i = 0; i < 3; i++) {
      final w = 32.0 * (0.4 + 0.6 * open);
      final x = 60 - w * 1.5 + i * w;
      final panel = Path()
        ..moveTo(x, 34 + (i.isOdd ? 3 : 0))
        ..lineTo(x + w, 34 + (i.isOdd ? 0 : 3))
        ..lineTo(x + w, 100 + (i.isOdd ? 0 : 3))
        ..lineTo(x, 100 + (i.isOdd ? 3 : 0))
        ..close();
      _cv.drawPath(panel, _fill(c.editorial ? c.paper : (i.isOdd ? const Color(0xFFE8EEF4) : const Color(0xFFF4F1EA))));
      _cv.drawPath(panel, _stroke(c.ink.withValues(alpha: 0.35), 0.9));
    }
    if (!c.editorial) {
      _cv.drawPath(
        Path()
          ..moveTo(20, 70)
          ..quadraticBezierTo(40, 60, 54, 74)
          ..quadraticBezierTo(70, 88, 100, 76),
        _stroke(const Color(0xFF9CC4E8), 3),
      );
    }
    final path = Path()
      ..moveTo(28, 90)
      ..cubicTo(44, 54, 64, 96, 86, 54);
    _cv.drawCircle(const Offset(28, 90), 3, _fill(c.ink));
    _cv.drawPath(_dashed(path, route, dash: 3.5, gap: 3), _stroke(c.accent, 1.6));
    if (pin > 0) {
      final tip = Offset(86, 54 - (1 - pin) * 30);
      _cv.drawOval(Rect.fromCenter(center: const Offset(86, 55), width: 10 * pin, height: 3 * pin), _fill(Colors.black.withValues(alpha: 0.2)));
      final drop = Path()
        ..moveTo(tip.dx, tip.dy)
        ..quadraticBezierTo(tip.dx - 11, tip.dy - 14, tip.dx, tip.dy - 22)
        ..quadraticBezierTo(tip.dx + 11, tip.dy - 14, tip.dx, tip.dy);
      _cv.drawPath(drop, c.editorial ? _fill(c.paper) : _fill(c.accent));
      _cv.drawPath(drop, _stroke(c.accent, 1.4));
      _cv.drawCircle(tip - const Offset(0, 14), 3, _fill(c.editorial ? c.accent : Colors.white));
    }
    if (event.label != null) {
      _text(event.label!.toUpperCase(), const Offset(60, 112), 8.5, color: c.ink, spacing: 1.8, maxWidth: 110);
    }
  }

  void _boardingPass() {
    final tear = _iv(t, 0.35, 0.85, Curves.easeInCubic);
    const stubX = 82.0;
    final passColor = c.editorial ? c.paper : Colors.white;
    final main = RRect.fromRectAndRadius(const Rect.fromLTWH(10, 38, 72, 48), const Radius.circular(6));
    _shadow(Path()..addRRect(main));
    _cv.drawRRect(main, _fill(passColor));
    _cv.drawRRect(main, _stroke(c.ink.withValues(alpha: c.editorial ? 0.7 : 0.15), 1));
    _cv.drawRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(10, 38, 72, 12), topLeft: const Radius.circular(6)),
        _fill(c.editorial ? c.accent.withValues(alpha: 0.12) : c.accent));
    _text('BOARDING PASS', const Offset(46, 44), 6.5, color: c.editorial ? c.accent : Colors.white, spacing: 1.8);
    _text((event.label ?? 'Departure').toUpperCase(), const Offset(46, 62), 10, family: 'Bodoni Moda', weight: FontWeight.w800, maxWidth: 66);
    _text('CHECKED IN', const Offset(46, 76), 6.5, color: c.muted, spacing: 1.6);
    // Stub tears off along the perforation.
    _cv.save();
    _cv.translate(stubX + tear * 22, 38 + tear * 30);
    _cv.rotate(tear * 0.5);
    final stub = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 28, 48), const Radius.circular(6));
    _cv.drawRRect(stub, _fill(passColor));
    _cv.drawRRect(stub, _stroke(c.ink.withValues(alpha: c.editorial ? 0.7 : 0.15), 1));
    _cv.drawRect(const Rect.fromLTWH(0, 0, 28, 12), _fill(c.editorial ? c.accent.withValues(alpha: 0.12) : c.accent));
    for (var i = 0; i < 6; i++) {
      _cv.drawLine(Offset(6.0 + i * 3, 20), Offset(6.0 + i * 3, 40), _stroke(c.ink.withValues(alpha: 0.7), i.isEven ? 1.6 : 0.8));
    }
    _cv.restore();
    _cv.drawPath(_dashed(Path()..moveTo(stubX, 40)..lineTo(stubX, 86), 1, dash: 2, gap: 2.5), _stroke(c.ink.withValues(alpha: 0.4 * (1 - tear)), 1));
  }

  // ---------------------------------------------------------------- app-wide

  void _crumple({required bool reverse}) {
    final raw = reverse ? 1 - t : t;
    final ball = reverse ? 1 - _iv(t, 0.45, 0.9) : _iv(t, 0.0, 0.38, Curves.easeInOut);
    final arc = reverse ? 1 - _iv(t, 0.0, 0.42, Curves.easeOut) : _iv(raw, 0.42, 0.85, Curves.easeIn);
    // Basket.
    final basket = Path()
      ..moveTo(78, 80)
      ..lineTo(108, 80)
      ..lineTo(104, 112)
      ..lineTo(82, 112)
      ..close();
    _cv.drawPath(basket, _fill(c.editorial ? c.paper : c.muted.withValues(alpha: 0.18)));
    _cv.drawPath(basket, _stroke(c.ink.withValues(alpha: 0.6), 1.2));
    for (var i = 1; i < 4; i++) {
      _cv.drawLine(Offset(80 + i * 6.5, 82), Offset(82 + i * 5.5, 110), _stroke(c.ink.withValues(alpha: 0.25), 0.8));
    }
    if (!reverse && arc >= 1) return;
    const start = Offset(46, 54);
    const end = Offset(93, 90);
    final pos = Offset(_lerp(start.dx, end.dx, arc), _lerp(start.dy, end.dy, arc) - math.sin(arc * math.pi) * 38);
    _cv.save();
    _cv.translate(pos.dx, pos.dy);
    _cv.rotate(arc * 5);
    final scale = 1 - arc * 0.35;
    _cv.scale(scale);
    // A sheet whose outline pulls in to a jagged ball.
    final pts = <Offset>[];
    const n = 16;
    for (var i = 0; i < n; i++) {
      final a = i / n * math.pi * 2 - math.pi / 4;
      // Square outline at ball=0.
      final sq = Offset(math.cos(a), math.sin(a)) / math.max(math.cos(a).abs(), math.sin(a).abs()) * 26;
      final jag = 12 + (i.isEven ? 3.0 : -2.0) + ((i * 7) % 5) * 0.6;
      final circle = Offset(math.cos(a), math.sin(a)) * jag;
      pts.add(Offset.lerp(sq, circle, ball)!);
    }
    final sheet = Path()..addPolygon(pts, true);
    _shadow(sheet, blur: 4, dy: 3, alpha: 0.2);
    _cv.drawPath(sheet, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawPath(sheet, _stroke(c.ink.withValues(alpha: 0.55), 1));
    // Creases.
    if (ball > 0.1) {
      final crease = _stroke(c.ink.withValues(alpha: 0.3 * ball), 0.8);
      for (var i = 0; i < 5; i++) {
        _cv.drawLine(pts[i * 3 % n] * 0.7, pts[(i * 3 + 7) % n] * 0.5, crease);
      }
    } else {
      for (var i = 0; i < 3; i++) {
        _cv.drawLine(Offset(-16, -10 + i * 9.0), Offset(i == 2 ? 4 : 16, -10 + i * 9.0), _stroke(c.ink.withValues(alpha: 0.3), 1.2));
      }
    }
    _cv.restore();
    if (reverse && ball <= 0) {
      final glow = _iv(t, 0.85, 1);
      for (var i = 0; i < 6; i++) {
        final a = i / 6 * math.pi * 2;
        _cv.drawCircle(start + Offset(math.cos(a), math.sin(a)) * (30 + glow * 8), 1.6 * (1 - glow), _fill(c.accent));
      }
    }
  }

  void _postbox() {
    final slide = _iv(t, 0.05, 0.45, Curves.easeInCubic);
    final flag = _iv(t, 0.5, 0.8, Curves.elasticOut);
    // Envelope slides in from the left into the slot.
    _cv.save();
    _cv.clipRect(const Rect.fromLTRB(0, 0, 47, 120));
    final env = Rect.fromLTWH(_lerp(-6, 46, slide), 38, 32, 20);
    _cv.drawRect(env, _fill(c.editorial ? c.paper : Colors.white));
    _cv.drawRect(env, _stroke(c.ink.withValues(alpha: 0.6), 1));
    _cv.drawPath(Path()..moveTo(env.left, env.top)..lineTo(env.center.dx, env.center.dy + 2)..lineTo(env.right, env.top), _stroke(c.ink.withValues(alpha: 0.5), 1));
    _cv.restore();
    // Box.
    final box = Path()
      ..moveTo(46, 108)
      ..lineTo(46, 40)
      ..arcToPoint(const Offset(94, 40), radius: const Radius.circular(24))
      ..lineTo(94, 108)
      ..close();
    _shadow(box);
    _shape(box, c.accent);
    if (c.editorial) _cv.drawPath(box, _stroke(c.accent, 1.4));
    _cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(52, 44, 36, 5), const Radius.circular(2)), _fill(c.editorial ? c.ink : Colors.black.withValues(alpha: 0.55)));
    _text('POST', const Offset(70, 70), 8, color: c.editorial ? c.accent : Colors.white, spacing: 2.4);
    _cv.drawLine(const Offset(70, 108), const Offset(70, 116), _stroke(c.ink, 3));
    // Flag on the side flips up.
    _cv.save();
    _cv.translate(94, 74);
    _cv.rotate(-math.pi / 2 * flag);
    _cv.drawLine(Offset.zero, const Offset(0, 20), _stroke(c.ink, 2));
    _cv.drawRect(const Rect.fromLTWH(0, 14, 10, 7), _fill(c.editorial ? c.accent : const Color(0xFFF2C14E)));
    _cv.restore();
  }

  void _padlock() {
    final open = _iv(t, 0.3, 0.6, Curves.easeOutBack);
    final shine = _iv(t, 0.55, 0.95);
    final brass = c.editorial ? c.paper : const Color(0xFFD2A24C);
    // Shackle lifts and swings.
    _cv.save();
    _cv.translate(76, 56 - open * 10);
    _cv.rotate(-open * 0.55);
    _cv.translate(-76, -56);
    final shackle = Path()
      ..moveTo(44, 58)
      ..lineTo(44, 40)
      ..arcToPoint(const Offset(76, 40), radius: const Radius.circular(16))
      ..lineTo(76, 58);
    _cv.drawPath(shackle, _stroke(c.editorial ? c.ink : const Color(0xFF9DA0A8), c.editorial ? 2 : 6));
    _cv.restore();
    final body = Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(34, 56, 52, 44), const Radius.circular(8)));
    _shadow(body);
    if (c.editorial) {
      _cv.drawPath(body, _fill(c.paper));
      _cv.drawPath(body, _stroke(c.ink, 1.4));
    } else {
      _cv.drawPath(body, Paint()..shader = ui.Gradient.linear(const Offset(34, 56), const Offset(86, 100), [Color.lerp(brass, Colors.white, 0.3)!, Color.lerp(brass, Colors.black, 0.25)!]));
      if (shine > 0 && shine < 1) {
        _cv.save();
        _cv.clipPath(body);
        final x = _lerp(20, 100, shine);
        _cv.drawPath(Path()..moveTo(x, 56)..lineTo(x + 10, 56)..lineTo(x - 4, 100)..lineTo(x - 14, 100)..close(), _fill(Colors.white.withValues(alpha: 0.4)));
        _cv.restore();
      }
    }
    _cv.drawCircle(const Offset(60, 74), 5, _fill(c.editorial ? c.ink : const Color(0xFF3A2A08)));
    _cv.drawRect(const Rect.fromLTWH(58.5, 76, 3, 10), _fill(c.editorial ? c.ink : const Color(0xFF3A2A08)));
    _text(open >= 1 ? 'UNLOCKED' : 'LOCKED', const Offset(60, 112), 8.5, color: open >= 1 ? c.accent : c.muted, spacing: 2.4);
  }

  void _safeDial() {
    // Right, left, right, then the bolt.
    double turn;
    if (t < 0.25) {
      turn = _iv(t, 0, 0.25, Curves.easeInOut) * 1.4;
    } else if (t < 0.5) {
      turn = 1.4 - _iv(t, 0.25, 0.5, Curves.easeInOut) * 2.2;
    } else {
      turn = -0.8 + _iv(t, 0.5, 0.7, Curves.easeInOut) * 1.1;
    }
    final handle = _iv(t, 0.72, 0.9, Curves.easeOutBack);
    final glow = _iv(t, 0.85, 1);
    const o = Offset(52, 60);
    final door = RRect.fromRectAndRadius(const Rect.fromLTWH(10, 14, 100, 92), const Radius.circular(10));
    _shadow(Path()..addRRect(door));
    _cv.drawRRect(door, _fill(c.editorial ? c.paper : const Color(0xFF2E2F36)));
    _cv.drawRRect(door, _stroke(c.editorial ? c.ink : const Color(0xFF4A4B55), 1.4));
    _cv.drawCircle(o, 30, _fill(c.editorial ? c.paper : const Color(0xFF9DA0A8)));
    _cv.drawCircle(o, 30, _stroke(c.ink.withValues(alpha: 0.6), 1.2));
    _cv.save();
    _cv.translate(o.dx, o.dy);
    _cv.rotate(turn * math.pi);
    for (var i = 0; i < 24; i++) {
      final a = i / 24 * math.pi * 2;
      _cv.drawLine(Offset(math.cos(a), math.sin(a)) * 24, Offset(math.cos(a), math.sin(a)) * (i % 6 == 0 ? 17 : 21),
          _stroke(c.editorial ? c.ink : const Color(0xFF2E2F36), i % 6 == 0 ? 1.6 : 0.8));
    }
    _cv.drawCircle(Offset.zero, 9, _fill(c.editorial ? c.paper : const Color(0xFF5A5C66)));
    _cv.drawCircle(Offset.zero, 9, _stroke(c.ink.withValues(alpha: 0.6), 1));
    _cv.restore();
    _cv.drawPath(Path()..moveTo(o.dx - 4, o.dy - 34)..lineTo(o.dx + 4, o.dy - 34)..lineTo(o.dx, o.dy - 28)..close(), _fill(c.accent));
    // Handle.
    _cv.save();
    _cv.translate(94, 60);
    _cv.rotate(handle * math.pi / 2);
    _cv.drawLine(const Offset(0, -12), const Offset(0, 12), _stroke(c.editorial ? c.ink : const Color(0xFFC9CBD2), 4));
    _cv.drawCircle(Offset.zero, 4, _fill(c.accent));
    _cv.restore();
    if (glow > 0) {
      _cv.drawRRect(door.inflate(2 + glow * 4), _stroke(c.accent.withValues(alpha: 0.5 * (1 - glow)), 2));
    }
  }

  void _libraryCard() {
    final write = _iv(t, 0.05, 0.45, Curves.linear);
    final stamp = _iv(t, 0.45, 0.62, Curves.easeInCubic);
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(8, 24, 104, 72), Radius.circular(c.editorial ? 1 : 4));
    _shadow(Path()..addRRect(card));
    _cv.drawRRect(card, _fill(c.editorial ? c.paper : const Color(0xFFF8F2E2)));
    _cv.drawRRect(card, _stroke(c.ink.withValues(alpha: 0.5), 1));
    _text('NOTtEodo LIBRARY', const Offset(60, 33), 7, color: c.accent, spacing: 2, weight: FontWeight.w900);
    _cv.drawLine(const Offset(12, 40), const Offset(108, 40), _stroke(c.accent.withValues(alpha: 0.6), 1));
    for (var i = 0; i < 4; i++) {
      _cv.drawLine(Offset(14, 54 + i * 12.0), const Offset(106, 0) + Offset(0, 54 + i * 12.0), _stroke(c.ink.withValues(alpha: 0.15), 0.8));
    }
    _cv.drawLine(const Offset(70, 42), const Offset(70, 94), _stroke(c.accent.withValues(alpha: 0.35), 0.8));
    final name = (event.label ?? 'Reader').trim();
    final shown = name.substring(0, (name.length * write).floor().clamp(0, name.length));
    final tp = TextPainter(
      text: TextSpan(text: shown, style: GoogleFonts.bodoniModa(fontStyle: FontStyle.italic, fontSize: 11, color: c.ink)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 52);
    tp.paint(_cv, const Offset(15, 42));
    if (stamp > 0) {
      final now = DateTime.now();
      const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
      final date = '${now.day.toString().padLeft(2, '0')} ${months[now.month - 1]} ${now.year}';
      _cv.save();
      _cv.translate(89, 56);
      _cv.rotate(-0.1);
      _cv.scale(1.8 - stamp * 0.8);
      final ink = c.accent.withValues(alpha: 0.25 + stamp * 0.65);
      _cv.drawRect(const Rect.fromLTWH(-17, -7, 34, 14), _stroke(ink, 1.2));
      _text(date, Offset.zero, 6, color: ink, family: 'Courier Prime', weight: FontWeight.w900, spacing: 0.4, maxWidth: 34);
      _cv.restore();
    }
  }

  void _flipbook() {
    const flips = 5;
    final f = t * flips;
    final i = f.floor().clamp(0, flips - 1);
    final p = Curves.easeInOut.transform(f - f.floor());
    const spine = 30.0;
    final pageColor = c.editorial ? c.paper : Colors.white;
    void page(double sx, int frame) {
      _cv.save();
      _cv.translate(spine, 0);
      _cv.scale(sx, 1);
      const r = Rect.fromLTWH(0, 34, 70, 52);
      _cv.drawRect(r, _fill(pageColor));
      _cv.drawRect(r, _stroke(c.ink.withValues(alpha: 0.5), 1));
      if (sx > 0.2) {
        // A ball bouncing across the frames.
        final x = 12 + frame * 11.0;
        final y = 76 - (math.sin(frame / flips * math.pi * 2).abs()) * 30;
        _cv.drawCircle(Offset(x, y), 5, _fill(c.accent));
        _cv.drawLine(const Offset(4, 82), const Offset(66, 82), _stroke(c.ink.withValues(alpha: 0.4), 1));
      }
      _cv.restore();
    }

    // Stack edges.
    for (var k = 3; k > 0; k--) {
      _cv.drawRect(Rect.fromLTWH(spine + k * 1.5, 34 + k * 1.5, 70, 52), _stroke(c.ink.withValues(alpha: 0.2), 0.8));
    }
    page(1, i + 1);
    page(math.cos(p * math.pi), i);
    _cv.drawLine(const Offset(spine, 30), const Offset(spine, 92), _stroke(c.ink, 2));
  }

  @override
  bool shouldRepaint(covariant CraftPainter old) => old.t != t || old.event != event || old.c.editorial != c.editorial;
}

/// A potted plant that shows a habit's streak: a stage per day up to seven, a bloom
/// at seven, and a droop (never wilting away) when yesterday was missed.
class HabitSproutGlyph extends StatelessWidget {
  final int streak;
  final bool drooping;
  final double size;
  final Color accent;
  final Color ink;
  final bool editorial;

  const HabitSproutGlyph({
    super.key,
    required this.streak,
    required this.drooping,
    required this.accent,
    required this.ink,
    this.editorial = false,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final ink = CraftInk(paper: Theme.of(context).scaffoldBackgroundColor, ink: this.ink, muted: this.ink, accent: accent, tint: accent, editorial: editorial);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _SproutPainter(streak, drooping, ink)),
    );
  }
}

class _SproutPainter extends CustomPainter {
  final int streak;
  final bool drooping;
  final CraftInk ink;
  _SproutPainter(this.streak, this.drooping, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final p = CraftPainter(CraftEvent(CraftCue.sprout, stage: streak), 1, ink);
    p._cv = canvas;
    final s = math.min(size.width, size.height) / 72;
    canvas.save();
    // Frame the pot and plant (y 30–112 of the grid) in the square.
    canvas.scale(s);
    canvas.translate(-24, -40);
    p.paintSprout(canvas, streak.clamp(0, 7), 1, bloom: streak >= 7 ? 1 : 0, droop: drooping ? 1 : 0);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SproutPainter old) => old.streak != streak || old.drooping != drooping || old.ink.accent != ink.accent;
}
