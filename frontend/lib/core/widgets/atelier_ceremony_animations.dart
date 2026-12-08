import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme/app_colors.dart';
import '../editorial/editorial_kit.dart';
import '../editorial/editorial_mode.dart';
import '../motion/motion.dart';
import 'sending_animation_overlay.dart';

/// Runs [task] inside an optical laser-scanning viewfinder ceremony (Cards pod in
/// Cards mode; unboxed contact-sheet proof on paper in Editorial mode).
Future<T> showOpticalScanCeremony<T>(
  BuildContext context, {
  String title = 'Scanning Document',
  String subtitle = 'Extracting structured details...',
  String? imagePath,
  required Future<T> Function() task,
}) async {
  HapticFeedback.lightImpact();
  if (EditorialMode.ceremoniesEnabled) {
    AppSoundFx.playScanSound();
  }

  if (!EditorialMode.ceremoniesEnabled || !context.mounted || Motion.reduced(context)) {
    return await task();
  }

  final isEditorial = EditorialMode.useEditorialCeremony;
  T? result;
  Object? caughtError;
  StackTrace? caughtTrace;

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: isEditorial
        ? overlayScrim(context).withValues(alpha: 0.96)
        : Colors.black.withValues(alpha: 0.56),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, __) {
      return _OpticalScanDialog(
        title: title,
        subtitle: subtitle,
        imagePath: imagePath,
        isEditorial: isEditorial,
        work: () async {
          try {
            result = await task();
          } catch (e, st) {
            caughtError = e;
            caughtTrace = st;
          }
        },
        onDone: () {
          if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
        },
      );
    },
  );

  if (caughtError != null) {
    Error.throwWithStackTrace(caughtError!, caughtTrace!);
  }
  return result as T;
}

class _OpticalScanDialog extends StatefulWidget {
  final String title;
  final String subtitle;
  final String? imagePath;
  final bool isEditorial;
  final Future<void> Function() work;
  final VoidCallback onDone;

  const _OpticalScanDialog({
    required this.title,
    required this.subtitle,
    required this.imagePath,
    required this.isEditorial,
    required this.work,
    required this.onDone,
  });

  @override
  State<_OpticalScanDialog> createState() => _OpticalScanDialogState();
}

class _OpticalScanDialogState extends State<_OpticalScanDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _workDone = false;
  bool _animDone = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _ctrl.forward().whenComplete(() {
      _animDone = true;
      _maybeClose();
    });
    widget.work().whenComplete(() {
      _workDone = true;
      _maybeClose();
    });
  }

  void _maybeClose() {
    if (_animDone && _workDone && mounted) {
      HapticFeedback.selectionClick();
      widget.onDone();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasFile = !kIsWeb &&
        widget.imagePath != null &&
        widget.imagePath!.isNotEmpty &&
        File(widget.imagePath!).existsSync();

    if (widget.isEditorial) {
      final ed = Ed.of(context);
      return Center(
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) {
                  final t = _ctrl.value;
                  final sweepY = math.sin(t * math.pi);
                  final locked = t > 0.85 && _workDone;

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        locked ? 'PROOF LOCKED' : 'OPTICAL SCAN',
                        style: ed.label.copyWith(color: ed.accent),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 136,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasFile)
                              Opacity(
                                opacity: 0.78,
                                child: Image.file(
                                  File(widget.imagePath!),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => ColoredBox(color: ed.ink.withValues(alpha: 0.04)),
                                ),
                              )
                            else
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(color: ed.ink.withValues(alpha: 0.14), width: 0.8),
                                ),
                                child: Icon(LucideIcons.fileText, size: 36, color: ed.faint),
                              ),
                            CustomPaint(
                              painter: _LaserReticlePainter(
                                sweepNorm: sweepY,
                                progress: t,
                                accent: ed.accent,
                                locked: locked,
                                lockedColor: ed.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(locked ? 'Scan complete.' : widget.title, style: ed.title.copyWith(fontSize: 24)),
                      const SizedBox(height: 4),
                      Text(widget.subtitle, style: ed.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 14),
                      Container(
                        height: 1.5,
                        width: 320 * Curves.easeOutCubic.transform(t),
                        color: ed.accent,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    final bg = isDark ? const Color(0xFF0B0B0F) : Colors.white;
    final border = isDark ? const Color(0xFF2C2C2C) : const Color(0xFFE4E4EA);
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141418);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    const crimson = Color(0xFFD0485A);

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 276,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) {
              final t = _ctrl.value;
              final sweepY = math.sin(t * math.pi);
              final locked = t > 0.85 && _workDone;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 126,
                    width: double.infinity,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (hasFile)
                            Opacity(
                              opacity: 0.72,
                              child: Image.file(
                                File(widget.imagePath!),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(color: const Color(0xFF141418)),
                              ),
                            )
                          else
                            Container(
                              color: isDark ? const Color(0xFF131319) : const Color(0xFFF4F4F8),
                              child: Icon(
                                LucideIcons.fileText,
                                size: 42,
                                color: muted.withValues(alpha: 0.35),
                              ),
                            ),
                          CustomPaint(
                            painter: _LaserReticlePainter(
                              sweepNorm: sweepY,
                              progress: t,
                              accent: crimson,
                              locked: locked,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    locked ? 'Scan Complete' : widget.title,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.dmSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    widget.subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(fontSize: 11.5, color: muted),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LaserReticlePainter extends CustomPainter {
  final double sweepNorm;
  final double progress;
  final Color accent;
  final bool locked;
  final Color lockedColor;

  const _LaserReticlePainter({
    required this.sweepNorm,
    required this.progress,
    required this.accent,
    required this.locked,
    this.lockedColor = Colors.white,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final inset = 14.0 - (Curves.easeOutCubic.transform(progress) * 4.0);
    const arm = 16.0;
    final bracketPaint = Paint()
      ..color = locked ? lockedColor : accent
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // 4 Corner brackets
    canvas.drawPath(
      Path()
        ..moveTo(inset, inset + arm)
        ..lineTo(inset, inset)
        ..lineTo(inset + arm, inset)
        ..moveTo(size.width - inset - arm, inset)
        ..lineTo(size.width - inset, inset)
        ..lineTo(size.width - inset, inset + arm)
        ..moveTo(inset, size.height - inset - arm)
        ..lineTo(inset, size.height - inset)
        ..lineTo(inset + arm, size.height - inset)
        ..moveTo(size.width - inset - arm, size.height - inset)
        ..lineTo(size.width - inset, size.height - inset)
        ..lineTo(size.width - inset, size.height - inset - arm),
      bracketPaint,
    );

    // Sweeping horizontal laser beam + glow
    final y = 12.0 + sweepNorm * (size.height - 24.0);
    final glowRect = Rect.fromLTWH(8, y - 10, size.width - 16, 20);
    final glowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: 0.0),
          accent.withValues(alpha: 0.42),
          accent.withValues(alpha: 0.0),
        ],
      ).createShader(glowRect);
    canvas.drawRect(glowRect, glowPaint);

    final beamPaint = Paint()
      ..color = accent
      ..strokeWidth = 2.2;
    canvas.drawLine(Offset(10, y), Offset(size.width - 10, y), beamPaint);
  }

  @override
  bool shouldRepaint(covariant _LaserReticlePainter old) =>
      old.sweepNorm != sweepNorm || old.progress != progress || old.locked != locked;
}

/// Shared dialog presenter that switches between dimensional Cards pod and flat
/// borderless ink-on-paper Editorial presentation cleanly.
Future<void> _presentAutoCeremony(
  BuildContext context, {
  required Duration duration,
  required VoidCallback soundFx,
  required VoidCallback? haptic,
  required Widget Function(
    BuildContext context,
    double t,
    bool isEditorial,
    Ed ed,
    Color ink,
    Color muted,
    Color crimson,
  ) builder,
  bool force = false,
}) async {
  haptic?.call();
  if (!force && !EditorialMode.ceremoniesEnabled) return;
  soundFx();
  if (!context.mounted || Motion.reduced(context)) return;

  final isEditorial = EditorialMode.useEditorialCeremony;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: isEditorial
        ? overlayScrim(context).withValues(alpha: 0.96)
        : Colors.black.withValues(alpha: 0.46),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, __) => _CeremonyAutoDialog(
      duration: duration,
      isEditorial: isEditorial,
      onDone: () {
        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
      },
      builder: builder,
    ),
  );
}

/// The shared ceremony frame (a sculpted pod in Cards, ink on paper in Editorial) for
/// other ceremonies, such as the craft animations. [force] plays it even when tactile
/// ceremonies are off; the caller has its own switch.
Future<void> showCeremonyFrame(
  BuildContext context, {
  required Duration duration,
  required VoidCallback soundFx,
  VoidCallback? haptic,
  bool force = false,
  required Widget Function(BuildContext context, double t, bool isEditorial, Ed ed, Color ink, Color muted, Color crimson) builder,
}) =>
    _presentAutoCeremony(context, duration: duration, soundFx: soundFx, haptic: haptic, builder: builder, force: force);

/// 3D Flipping Coin & Ledger Slot Ceremony (Cards) or Engraved Mint Impression (Editorial).
Future<void> showVaultCoinCeremony(
  BuildContext context, {
  required String title,
  required String amountText,
  String badge = 'LOGGED',
  String subtitle = 'Recorded cleanly to your ledger',
}) {
  return _presentAutoCeremony(
    context,
    duration: const Duration(milliseconds: 760),
    soundFx: AppSoundFx.playCoinSound,
    haptic: HapticFeedback.mediumImpact,
    builder: (context, t, isEditorial, ed, ink, muted, crimson) {
      final dropT = Curves.bounceOut.transform((t / 0.65).clamp(0.0, 1.0));
      final spinAngle = (1.0 - (t / 0.65).clamp(0.0, 1.0)) * math.pi * 3.0;
      final ringT = ((t - 0.35) / 0.65).clamp(0.0, 1.0);

      if (isEditorial) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(badge, style: ed.label.copyWith(color: ed.accent)),
                const Spacer(),
                SizedBox(
                  height: 44,
                  width: 44,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (ringT > 0)
                        Container(
                          width: 28 + ringT * 16,
                          height: 28 + ringT * 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: ed.accent.withValues(alpha: (1.0 - ringT) * 0.55),
                              width: 1,
                            ),
                          ),
                        ),
                      Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.001)
                          ..rotateY(spinAngle),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: ed.accent, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            amountText.isNotEmpty ? amountText.substring(0, 1) : 'N',
                            style: ed.title.copyWith(fontSize: 16, color: ed.accent),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(amountText, style: ed.display.copyWith(fontSize: 38, color: ed.ink)),
            const SizedBox(height: 6),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ed.title.copyWith(fontSize: 22)),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: ed.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: 16),
            Container(
              height: 1.5,
              width: 320 * Curves.easeOutCubic.transform(t),
              color: ed.accent,
            ),
          ],
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 92,
            width: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (ringT > 0)
                  Container(
                    width: 54 + ringT * 36,
                    height: 54 + ringT * 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: crimson.withValues(alpha: (1.0 - ringT) * 0.55),
                        width: 2,
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(0, (1.0 - dropT) * -28),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.001)
                      ..rotateY(spinAngle),
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            crimson,
                            const Color(0xFF5A1620),
                          ],
                        ),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.45), width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: crimson.withValues(alpha: 0.4),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        amountText.isNotEmpty ? amountText.substring(0, 1) : 'N',
                        style: GoogleFonts.bodoniModa(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: crimson.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: crimson.withValues(alpha: 0.45)),
            ),
            child: Text(
              badge,
              style: GoogleFonts.dmSans(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
                color: crimson,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            amountText,
            style: GoogleFonts.bodoniModa(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 13.5, fontWeight: FontWeight.w700, color: ink),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.dmSans(fontSize: 11.5, color: muted),
            ),
          ],
        ],
      );
    },
  );
}

/// Octagonal Customs Passport Ink-Stamp Slam Ceremony (Cards) or Ink Impression on Paper (Editorial).
Future<void> showPassportStampCeremony(
  BuildContext context, {
  required String destination,
  String badge = 'APPROVED',
  String subtitle = 'Itinerary stamped cleanly',
}) {
  return _presentAutoCeremony(
    context,
    duration: const Duration(milliseconds: 780),
    soundFx: AppSoundFx.playStampSound,
    haptic: HapticFeedback.heavyImpact,
    builder: (context, t, isEditorial, ed, ink, muted, crimson) {
      final impactT = Curves.easeInCubic.transform((t / 0.36).clamp(0.0, 1.0));
      final scale = 2.1 - impactT * 1.1;
      final inkBloom = ((t - 0.32) / 0.68).clamp(0.0, 1.0);
      final stampInk = isEditorial ? ed.accent : crimson;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 112,
            width: 210,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (inkBloom > 0)
                  CustomPaint(
                    size: const Size(200, 110),
                    painter: _InkSplatterPainter(progress: inkBloom, color: stampInk),
                  ),
                Transform.scale(
                  scale: scale,
                  child: Transform.rotate(
                    angle: -0.11,
                    child: Opacity(
                      opacity: (0.25 + impactT * 0.75).clamp(0.0, 1.0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(isEditorial ? 4 : 12),
                          border: Border.all(color: stampInk, width: isEditorial ? 1.8 : 2.5),
                          color: isEditorial ? Colors.transparent : stampInk.withValues(alpha: 0.08),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'NOTtEodo · $badge',
                              style: GoogleFonts.courierPrime(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.4,
                                color: stampInk,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              destination.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.bodoniModa(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                color: stampInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: isEditorial
                ? ed.meta
                : GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted),
          ),
          if (isEditorial) ...[
            const SizedBox(height: 14),
            Container(
              height: 1.5,
              width: 240 * Curves.easeOutCubic.transform(t),
              color: ed.accent,
            ),
          ],
        ],
      );
    },
  );
}

class _InkSplatterPainter extends CustomPainter {
  final double progress;
  final Color color;
  const _InkSplatterPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()..color = color.withValues(alpha: (1.0 - progress) * 0.55);
    for (int i = 0; i < 12; i++) {
      final a = (i / 12.0) * math.pi * 2;
      final dist = 36.0 + progress * 46.0;
      final r = (1.0 - progress) * 3.5 + 1.0;
      canvas.drawCircle(center + Offset(math.cos(a) * dist, math.sin(a) * dist * 0.65), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _InkSplatterPainter old) => old.progress != progress;
}

/// Liquid Crimson Wax Seal Press (Cards) or Debossed Monogram Ring on Paper (Editorial).
Future<void> showVaultSealCeremony(
  BuildContext context, {
  required String title,
  String badge = 'SEALED',
  String subtitle = 'Secured inside your private archive',
}) {
  return _presentAutoCeremony(
    context,
    duration: const Duration(milliseconds: 740),
    soundFx: AppSoundFx.playSealSound,
    haptic: HapticFeedback.mediumImpact,
    builder: (context, t, isEditorial, ed, ink, muted, crimson) {
      final waxT = Curves.easeOutCubic.transform((t / 0.55).clamp(0.0, 1.0));
      final pressT = Curves.easeOutBack.transform(((t - 0.25) / 0.55).clamp(0.0, 1.0));

      if (isEditorial) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(badge, style: ed.label.copyWith(color: ed.accent)),
                const Spacer(),
                SizedBox(
                  height: 60,
                  width: 60,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: 0.45 + waxT * 0.55,
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: ed.accent, width: 1.5),
                          ),
                        ),
                      ),
                      Transform.scale(
                        scale: 1.4 - pressT * 0.4,
                        child: Opacity(
                          opacity: pressT.clamp(0.0, 1.0),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: ed.ink.withValues(alpha: 0.35), width: 1),
                            ),
                            alignment: Alignment.center,
                            child: Text('N', style: ed.title.copyWith(fontSize: 20, color: ed.accent)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ed.title),
            const SizedBox(height: 4),
            Text(subtitle, style: ed.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 16),
            Container(
              height: 1.5,
              width: 300 * Curves.easeOutCubic.transform(t),
              color: ed.accent,
            ),
          ],
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 94,
            width: 94,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(
                  scale: 0.35 + waxT * 0.65,
                  child: Container(
                    width: 74,
                    height: 74,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [crimson, const Color(0xFF5A141E)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: crimson.withValues(alpha: 0.45),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                Transform.scale(
                  scale: 1.5 - pressT * 0.5,
                  child: Opacity(
                    opacity: pressT.clamp(0.0, 1.0),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'N',
                        style: GoogleFonts.bodoniModa(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            badge,
            style: GoogleFonts.dmSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: crimson,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w800, color: ink),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 11.5, color: muted),
          ),
        ],
      );
    },
  );
}

/// Pendulum Swinging Hangtag Ceremony (Cards) or Hairline Atelier Slip on Paper (Editorial).
Future<void> showBoutiqueTagCeremony(
  BuildContext context, {
  required String title,
  String badge = 'CURATED',
  String subtitle = 'Added cleanly to your collection',
}) {
  return _presentAutoCeremony(
    context,
    duration: const Duration(milliseconds: 760),
    soundFx: AppSoundFx.playSealSound,
    haptic: HapticFeedback.lightImpact,
    builder: (context, t, isEditorial, ed, ink, muted, crimson) {
      final swingAngle = math.sin(t * math.pi * 4.0) * math.exp(-t * 2.5) * 0.24;
      final dropY = (1.0 - Curves.easeOutBack.transform((t / 0.45).clamp(0.0, 1.0))) * -18;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final tagAccent = isEditorial ? ed.accent : crimson;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.translate(
            offset: Offset(0, dropY),
            child: Transform.rotate(
              alignment: Alignment.topCenter,
              angle: swingAngle,
              child: Column(
                children: [
                  Container(width: isEditorial ? 1.2 : 2, height: 18, color: tagAccent),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    decoration: BoxDecoration(
                      color: isEditorial
                          ? ed.paper
                          : (isDark ? const Color(0xFF141419) : const Color(0xFFF6F6FA)),
                      borderRadius: BorderRadius.circular(isEditorial ? 4 : 12),
                      border: Border.all(color: tagAccent, width: isEditorial ? 1.2 : 1.6),
                    ),
                    child: Column(
                      children: [
                        Icon(LucideIcons.shoppingBag, size: 22, color: tagAccent),
                        const SizedBox(height: 4),
                        Text(
                          badge,
                          style: (isEditorial ? ed.label : GoogleFonts.dmSans(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.1))
                              .copyWith(fontSize: 10, color: tagAccent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: isEditorial
                ? ed.title.copyWith(fontSize: 22)
                : GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w800, color: ink),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: isEditorial ? ed.meta : GoogleFonts.dmSans(fontSize: 11.5, color: muted),
          ),
          if (isEditorial) ...[
            const SizedBox(height: 14),
            Container(
              height: 1.5,
              width: 240 * Curves.easeOutCubic.transform(t),
              color: ed.accent,
            ),
          ],
        ],
      );
    },
  );
}

class _CeremonyAutoDialog extends StatefulWidget {
  final Duration duration;
  final bool isEditorial;
  final VoidCallback onDone;
  final Widget Function(
    BuildContext context,
    double t,
    bool isEditorial,
    Ed ed,
    Color ink,
    Color muted,
    Color crimson,
  ) builder;

  const _CeremonyAutoDialog({
    required this.duration,
    required this.isEditorial,
    required this.onDone,
    required this.builder,
  });

  @override
  State<_CeremonyAutoDialog> createState() => _CeremonyAutoDialogState();
}

class _CeremonyAutoDialogState extends State<_CeremonyAutoDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _ctrl.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ed = Ed.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF000000) : Colors.white;
    final border = isDark ? const Color(0xFF2C2C2C) : const Color(0xFFE4E4EA);
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141418);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final crimson = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

    if (widget.isEditorial) {
      return Center(
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (ctx, _) => widget.builder(ctx, _ctrl.value, true, ed, ink, muted, crimson),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 272,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.16),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (ctx, _) => widget.builder(ctx, _ctrl.value, false, ed, ink, muted, crimson),
          ),
        ),
      ),
    );
  }
}
