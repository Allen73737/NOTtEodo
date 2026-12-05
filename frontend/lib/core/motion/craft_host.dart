import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_colors.dart';
import '../editorial/editorial_kit.dart';
import '../editorial/editorial_mode.dart';
import '../services/local_store.dart';
import '../state/sanctuary_state.dart';
import '../widgets/atelier_ceremony_animations.dart';
import '../widgets/sending_animation_overlay.dart';
import 'craft_bus.dart';
import 'craft_painter.dart';
import 'reveal.dart';

enum _Buzz { light, medium, heavy, selection }

/// How long a cue runs, what it sounds like, and whether it is a milestone (larger,
/// centred, over a light scrim) rather than a quick note above the dock.
class _Spec {
  final int ms;
  final String sound;
  final _Buzz buzz;
  final bool milestone;
  const _Spec(this.ms, this.sound, [this.buzz = _Buzz.light, this.milestone = false]);
}

const _specs = <CraftCue, _Spec>{
  CraftCue.inkTick: _Spec(560, 'tick', _Buzz.selection),
  CraftCue.doneStamp: _Spec(1100, 'stamp', _Buzz.heavy, true),
  CraftCue.stickyPeel: _Spec(640, 'peel'),
  CraftCue.calendarTear: _Spec(620, 'tear', _Buzz.selection),
  CraftCue.cardFly: _Spec(640, 'thud'),
  CraftCue.typewriter: _Spec(1000, 'typewriter'),
  CraftCue.folderTuck: _Spec(760, 'folder'),
  CraftCue.pushPin: _Spec(620, 'pin', _Buzz.medium),
  CraftCue.sprout: _Spec(700, 'sprout'),
  CraftCue.bloom: _Spec(1300, 'bloom', _Buzz.heavy, true),
  CraftCue.holePunch: _Spec(700, 'punch', _Buzz.medium),
  CraftCue.abacusBead: _Spec(520, 'bead', _Buzz.selection),
  CraftCue.polaroid: _Spec(1150, 'shutter'),
  CraftCue.washiTape: _Spec(900, 'tape'),
  CraftCue.pressedFlower: _Spec(1000, 'page'),
  CraftCue.inkBlot: _Spec(900, 'blot'),
  CraftCue.coinJar: _Spec(900, 'jar', _Buzz.medium),
  CraftCue.budgetGauge: _Spec(1100, 'gauge', _Buzz.heavy, true),
  CraftCue.shredder: _Spec(900, 'shred', _Buzz.medium),
  CraftCue.toteBag: _Spec(620, 'rustle'),
  CraftCue.hangerSwing: _Spec(760, 'hanger'),
  CraftCue.tagPunch: _Spec(640, 'punch', _Buzz.medium),
  CraftCue.passportStamp: _Spec(780, 'stamp', _Buzz.heavy, true),
  CraftCue.mapPin: _Spec(1000, 'pin', _Buzz.medium),
  CraftCue.boardingPass: _Spec(950, 'tear', _Buzz.medium, true),
  CraftCue.crumple: _Spec(780, 'crumple', _Buzz.medium),
  CraftCue.uncrumple: _Spec(640, 'uncrumple'),
  CraftCue.postbox: _Spec(900, 'mail'),
  CraftCue.padlock: _Spec(800, 'unlock', _Buzz.medium),
  CraftCue.safeDial: _Spec(1300, 'dial', _Buzz.medium),
  CraftCue.libraryCard: _Spec(1300, 'card', _Buzz.medium, true),
  CraftCue.flipbook: _Spec(1100, 'flip'),
};

void _buzz(_Buzz b) {
  switch (b) {
    case _Buzz.light:
      HapticFeedback.lightImpact();
    case _Buzz.medium:
      HapticFeedback.mediumImpact();
    case _Buzz.heavy:
      HapticFeedback.heavyImpact();
    case _Buzz.selection:
      HapticFeedback.selectionClick();
  }
}

OverlayEntry? _active;
CraftCue? _activeCue;
bool _activeMilestone = false;
final Set<CraftCue> _waiting = {};
VoidCallback? _finishActive;

/// Plays [event] over the app without blocking touches. A repeat of a running or
/// waiting cue is dropped, and a quick cue never cuts a milestone short.
Future<void> playCraft(BuildContext context, CraftEvent event) async {
  final spec = _specs[event.cue]!;
  if (!EditorialMode.ceremoniesEnabled || _waiting.contains(event.cue)) return;
  if (_active != null && (_activeCue == event.cue || (_activeMilestone && !spec.milestone))) return;

  // The passport stamp already has its own ceremony.
  if (event.cue == CraftCue.passportStamp) {
    _buzz(spec.buzz);
    await showPassportStampCeremony(context, destination: event.label ?? 'Journey', badge: 'ARRIVED', subtitle: 'Trip complete. Welcome home.');
    return;
  }

  _waiting.add(event.cue);
  try {
    await _afterPopups(context);
  } finally {
    _waiting.remove(event.cue);
  }
  if (!context.mounted) return;
  if (_active != null && _activeMilestone && !spec.milestone) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _buzz(spec.buzz);
  AppSoundFx.playCraftSound(spec.sound);

  _finishActive?.call();
  final done = Completer<void>();
  late final OverlayEntry entry;
  void finish() {
    if (identical(_active, entry)) {
      _active = null;
      _activeCue = null;
      _activeMilestone = false;
      _finishActive = null;
    }
    if (entry.mounted) entry.remove();
    if (!done.isCompleted) done.complete();
  }

  // Read now: the caller (a lock screen, say) may be gone before the stage rebuilds.
  final reduced = Motion.reduced(context);
  entry = OverlayEntry(
    builder: (ctx) => _CraftStage(event: event, spec: spec, reduced: reduced, onDone: finish),
  );
  _finishActive = finish;
  _active = entry;
  _activeCue = event.cue;
  _activeMilestone = spec.milestone;
  overlay.insert(entry);
  return done.future;
}

/// Waits (up to about two seconds) while a dialog or sheet is on top, so a cue fired
/// by a save lands after that save's own ceremony instead of under it.
Future<void> _afterPopups(BuildContext context) async {
  for (var i = 0; i < 14; i++) {
    if (!context.mounted) return;
    final nav = Navigator.maybeOf(context, rootNavigator: true);
    var popup = false;
    nav?.popUntil((route) {
      popup = route is PopupRoute;
      return true;
    });
    if (!popup) return;
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

/// Shortcut for UI-level moments (planner days, locks, sign-in, refresh).
Future<void> playCraftCue(BuildContext context, CraftCue cue, {String? label, int stage = 0, double fraction = 0, String? mood}) =>
    playCraft(context, CraftEvent(cue, label: label, stage: stage, fraction: fraction, mood: mood));

class _CraftStage extends StatefulWidget {
  final CraftEvent event;
  final _Spec spec;
  final bool reduced;
  final VoidCallback onDone;

  const _CraftStage({required this.event, required this.spec, required this.reduced, required this.onDone});

  @override
  State<_CraftStage> createState() => _CraftStageState();
}

class _CraftStageState extends State<_CraftStage> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    // Calm motion: the finished picture fades in and out instead of playing.
    _ctrl = AnimationController(vsync: this, duration: Duration(milliseconds: widget.reduced ? 700 : widget.spec.ms + 260));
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
    final editorial = EditorialMode.useEditorialCeremony;
    final ed = Ed.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final crimson = dark ? const Color(0xFFD0485A) : AppColors.secondary;
    final accent = editorial ? ed.accent : crimson;
    final ink = CraftInk(
      paper: editorial ? ed.paper : (dark ? const Color(0xFF15151B) : Colors.white),
      ink: editorial ? ed.ink : (dark ? const Color(0xFFF4F4F5) : const Color(0xFF141418)),
      muted: editorial ? ed.muted : (dark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E)),
      accent: accent,
      tint: moodTint(widget.event.mood, accent),
      editorial: editorial,
    );
    final milestone = widget.spec.milestone;
    final side = milestone ? 210.0 : 150.0;
    final total = _ctrl.duration!.inMilliseconds;

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final ms = _ctrl.value * total;
          // 130ms in, the scene, 130ms out.
          final fade = (ms / 130).clamp(0.0, 1.0) * ((total - ms) / 130).clamp(0.0, 1.0);
          final t = widget.reduced ? 1.0 : ((ms - 130) / widget.spec.ms).clamp(0.0, 1.0);
          final card = Container(
            width: side,
            height: side,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: ink.paper.withValues(alpha: editorial ? 0.97 : 1),
              borderRadius: BorderRadius.circular(editorial ? 2 : 28),
              border: Border.all(color: editorial ? ed.ink.withValues(alpha: 0.18) : (dark ? const Color(0xFF25252E) : const Color(0xFFE4E4EA))),
              boxShadow: editorial
                  ? null
                  : [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.55 : 0.16), blurRadius: 30, offset: const Offset(0, 12))],
            ),
            child: CustomPaint(painter: CraftPainter(widget.event, t, ink)),
          );
          return Stack(
            children: [
              if (milestone) Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: 0.22 * fade))),
              Align(
                alignment: milestone ? Alignment.center : const Alignment(0, 0.5),
                child: Opacity(
                  opacity: fade,
                  child: Transform.scale(scale: 0.9 + 0.1 * Curves.easeOutBack.transform(fade), child: card),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Plays [CraftBus] cues for the whole app, and stamps the passport once for each
/// trip that has ended since the last visit.
class CraftHost extends ConsumerStatefulWidget {
  final Widget child;
  const CraftHost({super.key, required this.child});

  @override
  ConsumerState<CraftHost> createState() => _CraftHostState();
}

class _CraftHostState extends ConsumerState<CraftHost> {
  static const _stampedKey = 'craft_stamped_trips';
  StreamSubscription<CraftEvent>? _sub;
  Timer? _tripTimer;

  @override
  void initState() {
    super.initState();
    _sub = CraftBus.stream.listen((e) {
      if (mounted) playCraft(context, e);
    });
    _tripTimer = Timer(const Duration(milliseconds: 2600), _stampEndedTrips);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tripTimer?.cancel();
    super.dispose();
  }

  void _stampEndedTrips() {
    if (!mounted) return;
    final today = DateTime.now();
    final ended = ref
        .read(travelProvider)
        .where((t) => t.endDate != null && t.endDate!.isBefore(DateTime(today.year, today.month, today.day)))
        .toList();
    final saved = LocalStore().readString(_stampedKey);
    // First run: everything already finished counts as stamped, so nothing replays.
    if (saved == null) {
      LocalStore().writeString(_stampedKey, ended.map((t) => t.id).join(','));
      return;
    }
    final known = saved.split(',').toSet();
    final fresh = ended.where((t) => !known.contains(t.id)).toList();
    if (fresh.isEmpty) return;
    LocalStore().writeString(_stampedKey, [...known, ...fresh.map((t) => t.id)].where((id) => id.isNotEmpty).join(','));
    final trip = fresh.last;
    playCraftCue(context, CraftCue.passportStamp, label: trip.destination.isNotEmpty ? trip.destination : trip.title);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Pull-to-refresh that riffles a flip-book while [onRefresh] runs, in place of the
/// stock spinner.
class FlipbookRefresh extends StatelessWidget {
  final Widget child;
  final Future<void> Function() onRefresh;

  const FlipbookRefresh({super.key, required this.child, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: Colors.transparent,
      backgroundColor: Colors.transparent,
      elevation: 0,
      strokeWidth: 0.01,
      onRefresh: () async {
        await Future.wait([onRefresh(), playCraftCue(context, CraftCue.flipbook)]);
      },
      child: child,
    );
  }
}
