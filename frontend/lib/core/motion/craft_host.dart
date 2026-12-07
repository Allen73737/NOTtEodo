import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../editorial/editorial_mode.dart';
import '../services/local_store.dart';
import '../state/sanctuary_state.dart';
import '../widgets/atelier_ceremony_animations.dart';
import '../widgets/sending_animation_overlay.dart';
import 'craft_bus.dart';
import 'craft_painter.dart';

enum _Buzz { light, medium, heavy, selection }

/// How long a cue's drawing takes and what it sounds and feels like.
class _Spec {
  final int ms;
  final String sound;
  final _Buzz buzz;
  const _Spec(this.ms, this.sound, [this.buzz = _Buzz.light]);
}

const _specs = <CraftCue, _Spec>{
  CraftCue.inkTick: _Spec(560, 'tick', _Buzz.selection),
  CraftCue.doneStamp: _Spec(900, 'stamp', _Buzz.heavy),
  CraftCue.stickyPeel: _Spec(640, 'peel'),
  CraftCue.calendarTear: _Spec(620, 'tear', _Buzz.selection),
  CraftCue.cardFly: _Spec(640, 'thud'),
  CraftCue.typewriter: _Spec(1000, 'typewriter'),
  CraftCue.folderTuck: _Spec(760, 'folder'),
  CraftCue.pushPin: _Spec(620, 'pin', _Buzz.medium),
  CraftCue.sprout: _Spec(760, 'sprout'),
  CraftCue.bloom: _Spec(1100, 'bloom', _Buzz.heavy),
  CraftCue.holePunch: _Spec(700, 'punch', _Buzz.medium),
  CraftCue.abacusBead: _Spec(560, 'bead', _Buzz.selection),
  CraftCue.polaroid: _Spec(1100, 'shutter'),
  CraftCue.washiTape: _Spec(900, 'tape'),
  CraftCue.pressedFlower: _Spec(1000, 'page'),
  CraftCue.inkBlot: _Spec(900, 'blot'),
  CraftCue.coinJar: _Spec(900, 'jar', _Buzz.medium),
  CraftCue.budgetGauge: _Spec(1000, 'gauge', _Buzz.heavy),
  CraftCue.shredder: _Spec(900, 'shred', _Buzz.medium),
  CraftCue.toteBag: _Spec(640, 'rustle'),
  CraftCue.hangerSwing: _Spec(800, 'hanger'),
  CraftCue.tagPunch: _Spec(660, 'punch', _Buzz.medium),
  CraftCue.passportStamp: _Spec(780, 'stamp', _Buzz.heavy),
  CraftCue.mapPin: _Spec(1000, 'pin', _Buzz.medium),
  CraftCue.boardingPass: _Spec(950, 'tear', _Buzz.medium),
  CraftCue.crumple: _Spec(800, 'crumple', _Buzz.medium),
  CraftCue.uncrumple: _Spec(680, 'uncrumple'),
  CraftCue.postbox: _Spec(900, 'mail'),
  CraftCue.padlock: _Spec(800, 'unlock', _Buzz.medium),
  CraftCue.safeDial: _Spec(1200, 'dial', _Buzz.medium),
  CraftCue.libraryCard: _Spec(1200, 'card', _Buzz.medium),
  CraftCue.flipbook: _Spec(1000, 'flip'),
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

/// The words under a drawing, in the voice of the other ceremonies: a badge, a title
/// and one quiet line.
(String, String, String) _copy(CraftEvent e) {
  final label = (e.label ?? '').trim();
  String or(String fallback) => label.isEmpty ? fallback : label;
  return switch (e.cue) {
    CraftCue.inkTick => ('DONE', 'Task complete', 'Crossed off in ink'),
    CraftCue.doneStamp => ('ALL CLEAR', 'Nothing left today', 'Every task for today is done'),
    CraftCue.stickyPeel => ('MOVED TO BIN', 'Task removed', 'You can restore it for 30 days'),
    CraftCue.calendarTear => ('NEXT DAY', 'Day ${or('ahead')}', 'Turning the page'),
    CraftCue.cardFly => ('RESCHEDULED', 'Moved to ${or('later')}', 'Carried forward on the calendar'),
    CraftCue.typewriter => ('NEW NOTE', or('Untitled'), 'Typed into your notes'),
    CraftCue.folderTuck => ('FILED', or('Group'), 'Tucked into this group'),
    CraftCue.pushPin => ('PINNED', 'Note pinned', 'Kept at the top of your notes'),
    CraftCue.sprout => ('GROWING', or('Habit'), 'One more leaf on the plant'),
    CraftCue.bloom => ('IN BLOOM', or('Habit'), 'Seven days in a row'),
    CraftCue.holePunch => ('PUNCHED', or('Habit'), 'Target reached for today'),
    CraftCue.abacusBead => ('COUNTED', '${e.stage} today', 'One more toward your target'),
    CraftCue.polaroid => ('DEVELOPED', or('New cover'), 'A fresh cover photo'),
    CraftCue.washiTape => ('PINNED UP', or('New pin'), 'Taped to your moodboard'),
    CraftCue.pressedFlower => ('PRESSED', 'Entry saved', label.isEmpty ? 'Kept in your journal' : 'Feeling ${label.toLowerCase()}'),
    CraftCue.inkBlot => ('MOOD', or('Mood'), 'The page takes your colour'),
    CraftCue.coinJar => ('SAVED', or('Savings'), '${(e.fraction * 100).round()}% of the way there'),
    CraftCue.budgetGauge => ('OVER BUDGET', or('Monthly budget'), 'Spending has passed the limit'),
    CraftCue.shredder => ('SHREDDED', 'Expense removed', 'You can restore it for 30 days'),
    CraftCue.toteBag => ('IN THE BAG', '${e.stage} picked up', 'Ticked off your list'),
    CraftCue.hangerSwing => ('HUNG UP', or('New outfit'), 'Added to your wardrobe'),
    CraftCue.tagPunch => ('WORN', 'Worn ${e.stage} ${e.stage == 1 ? 'time' : 'times'}', 'Logged for today'),
    CraftCue.passportStamp => ('ARRIVED', or('Journey'), 'Trip complete. Welcome home.'),
    CraftCue.mapPin => ('NEW TRIP', or('Destination'), 'Pinned on your map'),
    CraftCue.boardingPass => ('CHECKED IN', or('Departure'), 'Everything is packed'),
    CraftCue.crumple => ('MOVED TO BIN', 'Removed', 'You can restore it for 30 days'),
    CraftCue.uncrumple => ('RESTORED', 'Back where it was', 'Smoothed out and put back'),
    CraftCue.postbox => ('SYNCED', 'Sent to the cloud', 'Your devices are up to date'),
    CraftCue.padlock => ('UNLOCKED', 'Welcome back', 'Your space is open'),
    CraftCue.safeDial => ('VAULT OPEN', 'Private vault', 'Opened with your PIN'),
    CraftCue.libraryCard => ('SIGNED IN', or('Welcome'), 'Your library card is stamped'),
    CraftCue.flipbook => ('REFRESHED', 'Up to date', 'Synced with the cloud'),
  };
}

final Set<CraftCue> _waiting = {};

/// Plays [event] in the shared ceremony frame when craft animations are on (always
/// for [force], used by the showcase). Waits for an open dialog or sheet to close
/// first, and drops a cue that is already queued.
Future<void> playCraft(BuildContext context, CraftEvent event, {bool force = false}) async {
  if (!force && !EditorialMode.craftFlourishes) return;
  if (_waiting.contains(event.cue)) return;
  final spec = _specs[event.cue]!;

  if (event.cue == CraftCue.passportStamp) {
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

  final (badge, title, line) = _copy(event);
  // The drawing plays, then holds for a moment so the words can be read.
  final total = spec.ms + 520;
  await showCeremonyFrame(
    context,
    duration: Duration(milliseconds: total),
    force: true,
    haptic: () => _buzz(spec.buzz),
    soundFx: () => AppSoundFx.playCraftSound(spec.sound),
    builder: (context, t, isEditorial, ed, ink, muted, crimson) {
      final scene = (t * total / spec.ms).clamp(0.0, 1.0);
      final accent = isEditorial ? ed.accent : crimson;
      final craftInk = CraftInk(
        paper: isEditorial ? ed.paper : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0C0C10) : Colors.white),
        ink: isEditorial ? ed.ink : ink,
        muted: isEditorial ? ed.muted : muted,
        accent: accent,
        tint: moodTint(event.mood, accent),
        editorial: isEditorial,
      );
      final drawing = SizedBox.square(dimension: isEditorial ? 132 : 112, child: CustomPaint(painter: CraftPainter(event, scene, craftInk)));

      if (isEditorial) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(badge, style: ed.label.copyWith(color: ed.accent)),
            const SizedBox(height: 10),
            Center(child: drawing),
            const SizedBox(height: 12),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ed.title.copyWith(fontSize: 22)),
            const SizedBox(height: 4),
            Text(line, style: ed.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 16),
            Container(height: 1.5, width: 300 * Curves.easeOutCubic.transform(t), color: ed.accent),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          drawing,
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: crimson.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: crimson.withValues(alpha: 0.45)),
            ),
            child: Text(badge, style: GoogleFonts.dmSans(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.0, color: crimson)),
          ),
          const SizedBox(height: 8),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w800, color: ink)),
          const SizedBox(height: 2),
          Text(line, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.dmSans(fontSize: 11.5, color: muted)),
        ],
      );
    },
  );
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

/// Pull-to-refresh: a flip-book riffles while [onRefresh] runs when craft animations
/// are on, otherwise the usual spinner in the accent colour.
class FlipbookRefresh extends StatelessWidget {
  final Widget child;
  final Future<void> Function() onRefresh;

  const FlipbookRefresh({super.key, required this.child, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    if (!EditorialMode.craftFlourishes) {
      return RefreshIndicator(color: accentFor(Theme.of(context).brightness == Brightness.dark), onRefresh: onRefresh, child: child);
    }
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
