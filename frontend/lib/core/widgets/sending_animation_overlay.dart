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

/// Bridges native synthesized sound effects (thermal receipt printer + dispatch whoosh)
/// via `notteodo/printer`, safely no-oping in unit tests and non-Android hosts.
class AppSoundFx {
  AppSoundFx._();

  static const MethodChannel _channel = MethodChannel('notteodo/printer');

  static Future<void> playPrintSound({int durationMs = 1850}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playPrintSound', {'durationMs': durationMs});
    } catch (_) {}
  }

  static Future<void> stopPrintSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('stopPrintSound');
    } catch (_) {}
  }

  static Future<void> playSendSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playSendSound');
    } catch (_) {}
  }

  static Future<void> playScanSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playScanSound');
    } catch (_) {}
  }

  static Future<void> playCoinSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playCoinSound');
    } catch (_) {}
  }

  static Future<void> playStampSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playStampSound');
    } catch (_) {}
  }

  static Future<void> playSealSound() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playSealSound');
    } catch (_) {}
  }

  /// One of the craft flourish sounds (tick, peel, tear, typewriter, crumple, ...).
  static Future<void> playCraftSound(String id) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('playCraftSound', {'id': id});
    } catch (_) {}
  }
}

/// Plays a crisp tactile sending / dispatch flight animation and sound before
/// triggering [action] (sharing, exporting, sending reminders, etc.).
Future<T> runWithSendingAnimation<T>(
  BuildContext context, {
  required String title,
  String subtitle = 'Dispatching cleanly...',
  required Future<T> Function() action,
}) async {
  HapticFeedback.lightImpact();

  if (EditorialMode.ceremoniesEnabled) {
    AppSoundFx.playSendSound();
  }

  if (EditorialMode.ceremoniesEnabled && context.mounted && !Motion.reduced(context)) {
    final isEditorial = EditorialMode.useEditorialCeremony;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: isEditorial
          ? overlayScrim(context).withValues(alpha: 0.96)
          : Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogCtx, _, __) {
        return _SendingDispatchModal(
          title: title,
          subtitle: subtitle,
          isEditorial: isEditorial,
          onDone: () {
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
          },
        );
      },
    );
  }

  return await action();
}

class _SendingDispatchModal extends StatefulWidget {
  final String title;
  final String subtitle;
  final bool isEditorial;
  final VoidCallback onDone;

  const _SendingDispatchModal({
    required this.title,
    required this.subtitle,
    required this.isEditorial,
    required this.onDone,
  });

  @override
  State<_SendingDispatchModal> createState() => _SendingDispatchModalState();
}

class _SendingDispatchModalState extends State<_SendingDispatchModal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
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
    if (widget.isEditorial) {
      return _buildEditorialDispatch(context);
    }
    return _buildCardsDispatch(context);
  }

  Widget _buildEditorialDispatch(BuildContext context) {
    final ed = Ed.of(context);
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) {
                final t = _ctrl.value;
                final launchT = Curves.easeOutCubic.transform((t / 0.72).clamp(0.0, 1.0));
                final ruleT = Curves.easeOutCubic.transform((t / 0.82).clamp(0.0, 1.0));

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t >= 0.68 ? 'DISPATCHED' : 'DISPATCHING',
                      style: ed.label.copyWith(color: ed.accent),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      t >= 0.68 ? widget.title : 'Sending across paper…',
                      style: ed.title,
                    ),
                    const SizedBox(height: 6),
                    Text(widget.subtitle, style: ed.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 36,
                      width: double.infinity,
                      child: LayoutBuilder(
                        builder: (_, box) {
                          final w = box.maxWidth;
                          final planeX = (launchT * (w - 22)).clamp(0.0, math.max(0.0, w - 22)).toDouble();
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              Container(
                                height: 1,
                                width: w,
                                color: ed.ink.withValues(alpha: 0.14),
                              ),
                              Container(
                                height: 1.5,
                                width: w * ruleT,
                                color: ed.accent,
                              ),
                              if (t < 0.74)
                                Positioned(
                                  left: planeX,
                                  child: Opacity(
                                    opacity: (1.0 - ((t - 0.55) / 0.19).clamp(0.0, 1.0)),
                                    child: Icon(LucideIcons.send, size: 18, color: ed.accent),
                                  ),
                                ),
                              if (t >= 0.68)
                                Positioned(
                                  right: 0,
                                  child: Icon(LucideIcons.check, size: 18, color: ed.accent),
                                ),
                            ],
                          );
                        },
                      ),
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

  Widget _buildCardsDispatch(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E0E12) : Colors.white;
    final border = isDark ? const Color(0xFF272730) : const Color(0xFFE4E4EA);
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141418);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final crimson = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 260,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.18),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) {
              final t = _ctrl.value;
              final launchT = Curves.easeOutCubic.transform((t / 0.72).clamp(0.0, 1.0));
              final checkT = Curves.easeOutBack.transform(((t - 0.62) / 0.38).clamp(0.0, 1.0));

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 88,
                    height: 88,
                    child: CustomPaint(
                      painter: _DispatchOrbitPainter(
                        progress: t,
                        accent: crimson,
                        track: border,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (t < 0.75)
                            Transform.translate(
                              offset: Offset(
                                -10 + launchT * 26,
                                10 - launchT * 26,
                              ),
                              child: Transform.scale(
                                scale: 1.0 + math.sin(launchT * math.pi) * 0.18,
                                child: Opacity(
                                  opacity: (1.0 - ((t - 0.55) / 0.2).clamp(0.0, 1.0)),
                                  child: Icon(LucideIcons.send, size: 24, color: crimson),
                                ),
                              ),
                            ),
                          if (t >= 0.60)
                            Transform.scale(
                              scale: checkT.clamp(0.0, 1.15),
                              child: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: crimson,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(LucideIcons.check, size: 18, color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    t >= 0.68 ? widget.title : 'Sending...',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.dmSans(
                      fontSize: 15,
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

class _DispatchOrbitPainter extends CustomPainter {
  final double progress;
  final Color accent;
  final Color track;

  const _DispatchOrbitPainter({
    required this.progress,
    required this.accent,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 6;

    // Subtle expanding dispatch ripple
    final rippleR = radius * (0.55 + 0.55 * progress);
    final ripplePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = accent.withValues(alpha: (1.0 - progress) * 0.45);
    canvas.drawCircle(center, rippleR, ripplePaint);

    // Outer progress ring
    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = track;
    canvas.drawCircle(center, radius, basePaint);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..color = accent;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      progress * 2 * math.pi,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DispatchOrbitPainter old) => old.progress != progress;
}
