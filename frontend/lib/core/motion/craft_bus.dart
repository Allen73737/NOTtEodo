import 'dart:async';

import '../rewards/reward_bus.dart';

/// The small physical moments that answer a hands-on action.
enum CraftCue {
  // Tasks & planner
  inkTick,
  doneStamp,
  stickyPeel,
  calendarTear,
  cardFly,
  // Notes
  typewriter,
  folderTuck,
  pushPin,
  // Habits
  sprout,
  bloom,
  holePunch,
  abacusBead,
  // Journal & moodboard
  polaroid,
  washiTape,
  pressedFlower,
  inkBlot,
  // Expenses
  coinJar,
  budgetGauge,
  shredder,
  // Shopping & wardrobe
  toteBag,
  hangerSwing,
  tagPunch,
  // Travel
  passportStamp,
  mapPin,
  boardingPass,
  // App-wide
  crumple,
  uncrumple,
  postbox,
  padlock,
  safeDial,
  libraryCard,
  flipbook,
}

/// One cue with what it shows: a short [label], a [stage] (plant growth, beads,
/// punches) and a [fraction] (jar level, gauge reading), and a [mood] for tints.
class CraftEvent {
  final CraftCue cue;
  final String? label;
  final int stage;
  final double fraction;
  final String? mood;

  const CraftEvent(this.cue, {this.label, this.stage = 0, this.fraction = 0, this.mood});
}

/// Carries [CraftEvent]s from the state notifiers to the craft host in the shell.
/// Silent whenever [RewardBus.quietly] is running (assistant work, imports, restores).
abstract final class CraftBus {
  static final StreamController<CraftEvent> _controller = StreamController<CraftEvent>.broadcast();
  static int _hushed = 0;

  static Stream<CraftEvent> get stream => _controller.stream;

  static void emit(CraftCue cue, {String? label, int stage = 0, double fraction = 0, String? mood}) {
    if (RewardBus.isMuted || _hushed > 0) return;
    _controller.add(CraftEvent(cue, label: label, stage: stage, fraction: fraction, mood: mood));
  }

  /// Runs [body] without craft cues, for actions that already play a ceremony.
  static T hushed<T>(T Function() body) {
    _hushed++;
    try {
      return body();
    } finally {
      _hushed--;
    }
  }
}
