import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/device_notification_service.dart';
import '../services/local_store.dart';
import '../services/nlp_date_parser.dart';
import '../state/sanctuary_state.dart';
import '../utils/date_labels.dart';
import '../widgets/app_toast_engine.dart';

// =============================================================================
// Settings
// =============================================================================

/// What can make a habit tick itself.
enum HabitAutoTick { none, journal, expense, note, tasks3, focus }

extension HabitAutoTickLabel on HabitAutoTick {
  String get label => switch (this) {
        HabitAutoTick.none => 'Only when I tick it',
        HabitAutoTick.journal => 'When I write a journal entry',
        HabitAutoTick.expense => 'When I log an expense',
        HabitAutoTick.note => 'When I write a note',
        HabitAutoTick.tasks3 => 'When I finish 3 tasks in a day',
        HabitAutoTick.focus => 'When I add a planner event',
      };
}

/// Every automation switch and its options, kept encrypted with the rest of the data.
class AutomationPrefs {
  final bool carryOver;
  final bool autoPlan;
  final bool notesToTasks;
  final bool repeatHints;
  final bool stuckTasks;
  final Map<String, HabitAutoTick> habitTicks;
  final bool weeklyHabitReview;
  final bool tripTagging;
  final bool journalPrompt;
  final int journalMinute;
  final bool weeklyDigest;
  final bool staleNotes;
  final bool restock;
  final bool packingLists;
  final bool outfitOfDay;
  final int outfitMinute;
  final List<AutomationRule> rules;

  const AutomationPrefs({
    this.carryOver = true,
    this.autoPlan = false,
    this.notesToTasks = true,
    this.repeatHints = true,
    this.stuckTasks = true,
    this.habitTicks = const {},
    this.weeklyHabitReview = true,
    this.tripTagging = true,
    this.journalPrompt = false,
    this.journalMinute = 21 * 60,
    this.weeklyDigest = true,
    this.staleNotes = true,
    this.restock = true,
    this.packingLists = true,
    this.outfitOfDay = false,
    this.outfitMinute = 7 * 60 + 30,
    this.rules = const [],
  });

  AutomationPrefs copyWith({
    bool? carryOver,
    bool? autoPlan,
    bool? notesToTasks,
    bool? repeatHints,
    bool? stuckTasks,
    Map<String, HabitAutoTick>? habitTicks,
    bool? weeklyHabitReview,
    bool? tripTagging,
    bool? journalPrompt,
    int? journalMinute,
    bool? weeklyDigest,
    bool? staleNotes,
    bool? restock,
    bool? packingLists,
    bool? outfitOfDay,
    int? outfitMinute,
    List<AutomationRule>? rules,
  }) =>
      AutomationPrefs(
        carryOver: carryOver ?? this.carryOver,
        autoPlan: autoPlan ?? this.autoPlan,
        notesToTasks: notesToTasks ?? this.notesToTasks,
        repeatHints: repeatHints ?? this.repeatHints,
        stuckTasks: stuckTasks ?? this.stuckTasks,
        habitTicks: habitTicks ?? this.habitTicks,
        weeklyHabitReview: weeklyHabitReview ?? this.weeklyHabitReview,
        tripTagging: tripTagging ?? this.tripTagging,
        journalPrompt: journalPrompt ?? this.journalPrompt,
        journalMinute: journalMinute ?? this.journalMinute,
        weeklyDigest: weeklyDigest ?? this.weeklyDigest,
        staleNotes: staleNotes ?? this.staleNotes,
        restock: restock ?? this.restock,
        packingLists: packingLists ?? this.packingLists,
        outfitOfDay: outfitOfDay ?? this.outfitOfDay,
        outfitMinute: outfitMinute ?? this.outfitMinute,
        rules: rules ?? this.rules,
      );

  Map<String, dynamic> toJson() => {
        'carryOver': carryOver,
        'autoPlan': autoPlan,
        'notesToTasks': notesToTasks,
        'repeatHints': repeatHints,
        'stuckTasks': stuckTasks,
        'habitTicks': {for (final e in habitTicks.entries) e.key: e.value.name},
        'weeklyHabitReview': weeklyHabitReview,
        'tripTagging': tripTagging,
        'journalPrompt': journalPrompt,
        'journalMinute': journalMinute,
        'weeklyDigest': weeklyDigest,
        'staleNotes': staleNotes,
        'restock': restock,
        'packingLists': packingLists,
        'outfitOfDay': outfitOfDay,
        'outfitMinute': outfitMinute,
        'rules': [for (final r in rules) r.toJson()],
      };

  factory AutomationPrefs.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const AutomationPrefs();
    bool b(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    int i(String k, int d) => j[k] is int ? j[k] as int : d;
    final ticks = <String, HabitAutoTick>{};
    final raw = j['habitTicks'];
    if (raw is Map) {
      raw.forEach((k, v) {
        final t = HabitAutoTick.values.where((x) => x.name == v).firstOrNull;
        if (t != null && t != HabitAutoTick.none) ticks[k as String] = t;
      });
    }
    return AutomationPrefs(
      carryOver: b('carryOver', true),
      autoPlan: b('autoPlan', false),
      notesToTasks: b('notesToTasks', true),
      repeatHints: b('repeatHints', true),
      stuckTasks: b('stuckTasks', true),
      habitTicks: ticks,
      weeklyHabitReview: b('weeklyHabitReview', true),
      tripTagging: b('tripTagging', true),
      journalPrompt: b('journalPrompt', false),
      journalMinute: i('journalMinute', 21 * 60),
      weeklyDigest: b('weeklyDigest', true),
      staleNotes: b('staleNotes', true),
      restock: b('restock', true),
      packingLists: b('packingLists', true),
      outfitOfDay: b('outfitOfDay', false),
      outfitMinute: i('outfitMinute', 7 * 60 + 30),
      rules: [
        for (final r in (j['rules'] as List? ?? const []))
          if (r is Map) AutomationRule.fromJson(r.cast<String, dynamic>()),
      ],
    );
  }
}

class AutomationPrefsNotifier extends StateNotifier<AutomationPrefs> {
  AutomationPrefsNotifier() : super(AutomationPrefs.fromJson(LocalStore().readMap('automations')));

  void set(AutomationPrefs p) {
    state = p;
    LocalStore().writeMap('automations', p.toJson());
  }

  void update(AutomationPrefs Function(AutomationPrefs p) change) => set(change(state));

  void setHabitTick(String habitId, HabitAutoTick t) {
    final m = {...state.habitTicks};
    t == HabitAutoTick.none ? m.remove(habitId) : m[habitId] = t;
    set(state.copyWith(habitTicks: m));
  }

  void upsertRule(AutomationRule r) {
    final exists = state.rules.any((e) => e.id == r.id);
    set(state.copyWith(rules: exists ? [for (final e in state.rules) e.id == r.id ? r : e] : [...state.rules, r]));
  }

  void removeRule(String id) => set(state.copyWith(rules: state.rules.where((e) => e.id != id).toList()));
}

final automationPrefsProvider = StateNotifierProvider<AutomationPrefsNotifier, AutomationPrefs>((ref) => AutomationPrefsNotifier());

// =============================================================================
// "When X, do Y" rules
// =============================================================================

enum RuleTrigger { taskAdded, taskDone, expenseAdded, noteAdded, habitDone, journalAdded, shoppingAdded }

extension RuleTriggerLabel on RuleTrigger {
  String get label => switch (this) {
        RuleTrigger.taskAdded => 'I add a task',
        RuleTrigger.taskDone => 'I finish a task',
        RuleTrigger.expenseAdded => 'I log an expense',
        RuleTrigger.noteAdded => 'I write a note',
        RuleTrigger.habitDone => 'I tick off a habit',
        RuleTrigger.journalAdded => 'I write in my journal',
        RuleTrigger.shoppingAdded => 'I add to my shopping list',
      };

  bool get isTask => this == RuleTrigger.taskAdded || this == RuleTrigger.taskDone;
}

enum RuleAction { notify, setPriority, setSpace, addTask, addShopping, tickHabit, addEvent }

extension RuleActionLabel on RuleAction {
  String get label => switch (this) {
        RuleAction.notify => 'Send me a notification',
        RuleAction.setPriority => 'Set the task’s priority',
        RuleAction.setSpace => 'Move the task to a space',
        RuleAction.addTask => 'Add a task',
        RuleAction.addShopping => 'Add to my shopping list',
        RuleAction.tickHabit => 'Tick off a habit',
        RuleAction.addEvent => 'Put a date it mentions in my planner',
      };

  /// Actions that change the task that set the rule off.
  bool get needsTask => this == RuleAction.setPriority || this == RuleAction.setSpace;
}

class AutomationRule {
  final String id;
  final RuleTrigger when;

  /// Words that must appear (case-insensitive); empty = any.
  final String contains;

  /// For expenses: the least amount that counts; 0 = any.
  final double minAmount;

  /// For "I tick off a habit": which habit; empty = any.
  final String habitId;
  final RuleAction then;

  /// The action's value: message, priority, space, task title, item name, or habit id.
  final String value;
  final bool enabled;

  const AutomationRule({
    required this.id,
    this.when = RuleTrigger.taskAdded,
    this.contains = '',
    this.minAmount = 0,
    this.habitId = '',
    this.then = RuleAction.notify,
    this.value = '',
    this.enabled = true,
  });

  AutomationRule copyWith({RuleTrigger? when, String? contains, double? minAmount, String? habitId, RuleAction? then, String? value, bool? enabled}) => AutomationRule(
        id: id,
        when: when ?? this.when,
        contains: contains ?? this.contains,
        minAmount: minAmount ?? this.minAmount,
        habitId: habitId ?? this.habitId,
        then: then ?? this.then,
        value: value ?? this.value,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'when': when.name,
        'contains': contains,
        'minAmount': minAmount,
        'habitId': habitId,
        'then': then.name,
        'value': value,
        'enabled': enabled,
      };

  factory AutomationRule.fromJson(Map<String, dynamic> j) => AutomationRule(
        id: j['id'] as String? ?? newId(),
        when: RuleTrigger.values.where((x) => x.name == j['when']).firstOrNull ?? RuleTrigger.taskAdded,
        contains: j['contains'] as String? ?? '',
        minAmount: (j['minAmount'] as num?)?.toDouble() ?? 0,
        habitId: j['habitId'] as String? ?? '',
        then: RuleAction.values.where((x) => x.name == j['then']).firstOrNull ?? RuleAction.notify,
        value: j['value'] as String? ?? '',
        enabled: j['enabled'] as bool? ?? true,
      );

  bool matchesText(String text) {
    final words = contains.trim().toLowerCase();
    return words.isEmpty || text.toLowerCase().contains(words);
  }
}

// =============================================================================
// Pure helpers (kept free of Riverpod so they are easy to test)
// =============================================================================

class AutomationLogic {
  AutomationLogic._();

  static DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Open tasks due before today, moved to today at the same clock time.
  static List<(TaskItem, DateTime)> carryOverPlan(List<TaskItem> tasks, DateTime now) {
    final today = startOfDay(now);
    return [
      for (final t in tasks)
        if (!t.completed && t.dueAt != null && t.dueAt!.isBefore(today) && t.repeat == TaskRepeat.none)
          (t, DateTime(today.year, today.month, today.day, t.dueAt!.hour, t.dueAt!.minute)),
    ];
  }

  /// Checklist lines in a note that should become tasks: "- [ ] call bank", "TODO: x".
  static final _todoLine = RegExp(r'^\s*(?:[-*•]\s*\[\s?\]\s+|\[\s?\]\s+|todo[:\-\s]+)(.+)$', caseSensitive: false);

  static List<String> todoLines(String text) => [
        for (final line in const LineSplitter().convert(text))
          if (_todoLine.firstMatch(line) case final m?) m.group(1)!.trim(),
      ].where((s) => s.length > 1).toList();

  static String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// A task title added in 3+ different weeks with no repeat set.
  static bool looksRecurring(String title, List<TaskItem> tasks) {
    final n = norm(title);
    if (n.isEmpty) return false;
    final same = tasks.where((t) => norm(t.title) == n).toList();
    if (same.any((t) => t.repeat != TaskRepeat.none)) return false;
    final weeks = {for (final t in same) startOfDay(t.createdAt).difference(DateTime(2020)).inDays ~/ 7};
    return weeks.length >= 3;
  }

  /// Free 30-minute slots today between [from] and 21:00 that avoid planner events.
  static List<DateTime> freeSlots(List<PlannerEvent> events, DateTime from, {int count = 6}) {
    final day = startOfDay(from);
    var t = DateTime(day.year, day.month, day.day, from.hour, from.minute < 30 ? 30 : 0).add(Duration(hours: from.minute < 30 ? 0 : 1));
    if (t.hour < 9) t = DateTime(day.year, day.month, day.day, 9);
    final end = DateTime(day.year, day.month, day.day, 21);
    final busy = [
      for (final e in events)
        if (DateLabels.isSameDay(e.startsAt, day)) (e.startsAt, e.startsAt.add(Duration(minutes: e.durationMinutes))),
    ];
    final out = <DateTime>[];
    while (t.isBefore(end) && out.length < count) {
      final slotEnd = t.add(const Duration(minutes: 30));
      final clash = busy.any((b) => t.isBefore(b.$2) && slotEnd.isAfter(b.$1));
      if (!clash) out.add(t);
      // Leave a gap between planned tasks.
      t = t.add(Duration(minutes: clash ? 30 : 60));
    }
    return out;
  }

  static int priorityRank(String p) => switch (p) {
        'Urgent & Critical' => 0,
        'High Priority' => 1,
        'Medium Priority' => 2,
        _ => 3,
      };

  /// Average days between purchases of an item, when bought at least twice.
  static double? restockDays(List<int> boughtAtMillis) {
    if (boughtAtMillis.length < 2) return null;
    final sorted = [...boughtAtMillis]..sort();
    var total = 0;
    for (var i = 1; i < sorted.length; i++) {
      total += sorted[i] - sorted[i - 1];
    }
    final days = total / (sorted.length - 1) / Duration.millisecondsPerDay;
    return days < 1 ? null : days;
  }

  /// A starter packing list from the trip's length and destination words.
  static List<String> packingFor(TravelTrip t) {
    final nights = (t.startDate != null && t.endDate != null) ? t.endDate!.difference(t.startDate!).inDays.clamp(1, 30) : 3;
    final d = '${t.destination} ${t.title}'.toLowerCase();
    final items = <String>[
      'Passport / ID',
      'Phone charger',
      'Power bank',
      'Medicines',
      'Toothbrush & toiletries',
      '${nights.clamp(1, 10)} sets of clothes',
      'Sleepwear',
      'Wallet & cards',
    ];
    if (RegExp(r'beach|goa|island|sea|coast|maldives|bali|resort').hasMatch(d)) items.addAll(['Swimwear', 'Sunscreen', 'Sunglasses', 'Flip-flops']);
    if (RegExp(r'snow|ski|manali|kashmir|alps|winter|mountain|hill').hasMatch(d)) items.addAll(['Warm jacket', 'Gloves', 'Woollen socks', 'Lip balm']);
    if (RegExp(r'work|business|conference|meeting|office').hasMatch(d)) items.addAll(['Laptop & charger', 'Formal outfit', 'Notebook']);
    if (RegExp(r'trek|hike|camp|trail').hasMatch(d)) items.addAll(['Walking shoes', 'Water bottle', 'Torch', 'First-aid kit']);
    if (t.flight.trim().isNotEmpty) items.add('Boarding pass');
    if (nights >= 5) items.add('Laundry bag');
    return items;
  }

  /// The outfit worn least recently (never-worn first).
  static WardrobeOutfit? outfitOfDay(List<WardrobeOutfit> outfits) {
    if (outfits.isEmpty) return null;
    String last(WardrobeOutfit o) => o.wornDays.isEmpty ? '' : (o.wornDays.toList()..sort()).last;
    final sorted = [...outfits]..sort((a, b) => last(a).compareTo(last(b)));
    return sorted.first;
  }
}

// =============================================================================
// Engine
// =============================================================================

/// Scheduled notification ids owned by automations.
class _Ids {
  static const stuck = 81001;
  static const journal = 81002;
  static const habitReview = 81003;
  static const digest = 81004;
  static const outfit = 81005;
}

/// Runs every automation: a daily pass when the app opens, and reactions to changes.
class AutomationHost extends ConsumerStatefulWidget {
  final Widget child;
  const AutomationHost({super.key, required this.child});

  @override
  ConsumerState<AutomationHost> createState() => _AutomationHostState();
}

class _AutomationHostState extends ConsumerState<AutomationHost> with WidgetsBindingObserver {
  /// Set while automations change data, so their own changes do not set rules off again.
  bool _applying = false;
  Timer? _daily;
  Timer? _packing;

  Map<String, dynamic> get _mem => LocalStore().readMap('automationState') ?? {};
  void _saveMem(Map<String, dynamic> m) => LocalStore().writeMap('automationState', m);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _daily = Timer(const Duration(seconds: 5), _dailyPass);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _daily?.cancel();
    _packing?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _daily?.cancel();
      _daily = Timer(const Duration(seconds: 2), _dailyPass);
    }
  }

  void _toast(String title, String message, {ToastType type = ToastType.info}) => AppToastEngine().notify(title: title, message: message, type: type);

  void _apply(void Function() change) {
    _applying = true;
    try {
      change();
    } finally {
      _applying = false;
    }
  }

  // --- Daily pass ------------------------------------------------------------------

  Future<void> _dailyPass() async {
    if (!mounted || !LocalStore().isReady) return;
    final p = ref.read(automationPrefsProvider);
    final now = DateTime.now();
    final todayKey = DateLabels.dayKey(now);
    final mem = _mem;
    final firstToday = mem['lastDaily'] != todayKey;

    if (firstToday) {
      if (p.carryOver) _carryOver(now, mem);
      if (p.restock) _restock(now, mem);
      if (p.staleNotes && now.weekday == DateTime.monday) _staleNotes(now);
      if (p.autoPlan) _autoPlan(now);
      mem['lastDaily'] = todayKey;
      _saveMem(mem);
    }
    // Notifications are rescheduled on every open so their words stay current.
    await _scheduleNotifications(p, now, mem);
  }

  void _carryOver(DateTime now, Map<String, dynamic> mem) {
    final plan = AutomationLogic.carryOverPlan(ref.read(tasksProvider), now);
    if (plan.isEmpty) return;
    final carried = Map<String, dynamic>.from(mem['carried'] as Map? ?? {});
    _apply(() {
      final n = ref.read(tasksProvider.notifier);
      for (final (t, to) in plan) {
        n.edit(t.id, (x) => x.copyWith(dueAt: to));
        carried[t.id] = ((carried[t.id] as int?) ?? 0) + 1;
      }
    });
    // Forget tasks that no longer exist or are done.
    final open = {for (final t in ref.read(tasksProvider)) if (!t.completed) t.id};
    carried.removeWhere((k, _) => !open.contains(k));
    mem['carried'] = carried;
    _toast(
      plan.length == 1 ? 'Moved 1 unfinished task to today' : 'Moved ${plan.length} unfinished tasks to today',
      plan.take(3).map((e) => e.$1.title).join(', ') + (plan.length > 3 ? '…' : ''),
    );
  }

  void _autoPlan(DateTime now) {
    final open = ref.read(tasksProvider).where((t) => !t.completed && t.dueAt == null).toList()
      ..sort((a, b) => AutomationLogic.priorityRank(a.priority).compareTo(AutomationLogic.priorityRank(b.priority)));
    if (open.isEmpty) return;
    final slots = AutomationLogic.freeSlots(ref.read(eventsProvider), now, count: 4);
    final planned = <String>[];
    _apply(() {
      final n = ref.read(tasksProvider.notifier);
      for (var i = 0; i < slots.length && i < open.length; i++) {
        n.edit(open[i].id, (x) => x.copyWith(dueAt: slots[i]));
        planned.add('${DateLabels.time(slots[i])} ${open[i].title}');
      }
    });
    if (planned.isNotEmpty) _toast('Planned ${planned.length} tasks into your free time', planned.join(' · '));
  }

  void _restock(DateTime now, Map<String, dynamic> mem) {
    final bought = Map<String, dynamic>.from(mem['bought'] as Map? ?? {});
    final list = ref.read(shoppingProvider);
    final added = <String>[];
    _apply(() {
      final n = ref.read(shoppingProvider.notifier);
      for (final e in bought.entries) {
        final times = [for (final x in (e.value as List? ?? const [])) (x as num).toInt()];
        final every = AutomationLogic.restockDays(times);
        if (every == null) continue;
        final last = DateTime.fromMillisecondsSinceEpoch(times.reduce((a, b) => a > b ? a : b));
        if (now.difference(last).inHours < every * 24) continue;
        final existing = list.where((i) => AutomationLogic.norm(i.name) == e.key).toList();
        if (existing.any((i) => !i.checked)) continue;
        if (existing.isNotEmpty) {
          n.toggleItem(existing.first.id);
          added.add(existing.first.name);
        }
      }
    });
    if (added.isNotEmpty) _toast('Back on your shopping list', '${added.join(', ')} · you usually buy these about now');
  }

  void _staleNotes(DateTime now) {
    final stale = ref.read(notesProvider).where((n) => !n.isPinned && now.difference(n.updatedAt).inDays >= 90).length;
    if (stale >= 3) _toast('$stale notes untouched for 3 months', 'Have a look in Notes and archive what you no longer need.');
  }

  Future<void> _scheduleNotifications(AutomationPrefs p, DateTime now, Map<String, dynamic> mem) async {
    final dn = DeviceNotificationService();
    DateTime at(int minute, {int addDays = 0}) {
      final d = AutomationLogic.startOfDay(now).add(Duration(days: addDays));
      return d.add(Duration(minutes: minute));
    }

    DateTime nextOrToday(int minute) {
      final t = at(minute);
      return t.isAfter(now) ? t : at(minute, addDays: 1);
    }

    DateTime nextSunday(int minute) {
      final daysAhead = (DateTime.sunday - now.weekday) % 7;
      final t = at(minute, addDays: daysAhead);
      return t.isAfter(now) ? t : t.add(const Duration(days: 7));
    }

    // Stuck tasks: moved three days running.
    await dn.cancelNotification(_Ids.stuck);
    if (p.stuckTasks) {
      final carried = Map<String, dynamic>.from(mem['carried'] as Map? ?? {});
      final stuck = ref.read(tasksProvider).where((t) => !t.completed && ((carried[t.id] as int?) ?? 0) >= 3).toList();
      if (stuck.isNotEmpty) {
        await dn.scheduleReminder(
          id: _Ids.stuck,
          title: stuck.length == 1 ? '“${stuck.first.title}” keeps slipping' : '${stuck.length} tasks keep slipping',
          body: 'Moved 3+ days in a row: ${stuck.take(3).map((t) => t.title).join(', ')}. Break it into smaller steps, give it a time, or let it go.',
          scheduledTime: nextOrToday(10 * 60),
          target: 'tasks',
          tag: 'Tasks',
        );
      }
    }

    // Evening journal prompt, written from the day.
    await dn.cancelNotification(_Ids.journal);
    if (p.journalPrompt) {
      final today = AutomationLogic.startOfDay(now);
      final done = ref.read(tasksProvider).where((t) => t.completedAt != null && !t.completedAt!.isBefore(today)).length;
      final habitsDone = ref.read(habitsProvider).where((h) => h.isDoneOn(now)).length;
      final wroteToday = ref.read(journalProvider).any((m) => !m.createdAt.isBefore(today));
      if (!wroteToday) {
        await dn.scheduleReminder(
          id: _Ids.journal,
          title: 'A minute for your journal?',
          body: done + habitsDone == 0
              ? 'What was one good thing about today?'
              : 'You finished $done ${done == 1 ? 'task' : 'tasks'} and $habitsDone ${habitsDone == 1 ? 'habit' : 'habits'} today. How did it feel?',
          scheduledTime: nextOrToday(p.journalMinute),
          target: 'journal',
          tag: 'Journal',
          channelId: 'notteodo_daily_engagement',
        );
      }
    }

    // Sunday: habit review.
    await dn.cancelNotification(_Ids.habitReview);
    if (p.weeklyHabitReview) {
      final habits = ref.read(habitsProvider).where((h) => !isSampleId(h.id)).toList();
      if (habits.isNotEmpty) {
        final weekStart = AutomationLogic.startOfDay(now).subtract(Duration(days: now.weekday - 1));
        int doneThisWeek(HabitItem h) => [for (var i = 0; i < 7; i++) weekStart.add(Duration(days: i))].where(h.isDoneOn).length;
        final ranked = [...habits]..sort((a, b) => doneThisWeek(b).compareTo(doneThisWeek(a)));
        final best = ranked.first;
        final worst = ranked.last;
        await dn.scheduleReminder(
          id: _Ids.habitReview,
          title: 'Your habits this week',
          body: habits.length == 1
              ? '${best.title}: ${doneThisWeek(best)} of 7 days.'
              : 'Strongest: ${best.title} (${doneThisWeek(best)}/7). Slipping: ${worst.title} (${doneThisWeek(worst)}/7). Make it easier or change its days?',
          scheduledTime: nextSunday(18 * 60),
          target: 'habits',
          tag: 'Weekly',
          channelId: 'notteodo_daily_engagement',
        );
      }
    }

    // Sunday evening: the week in one line.
    await dn.cancelNotification(_Ids.digest);
    if (p.weeklyDigest) {
      final weekAgo = now.subtract(const Duration(days: 7));
      final tasksDone = ref.read(tasksProvider).where((t) => t.completedAt != null && t.completedAt!.isAfter(weekAgo)).length;
      final notes = ref.read(notesProvider).where((n) => n.createdAt.isAfter(weekAgo)).length;
      final spent = ref.read(expensesProvider).expenses.where((e) => e.spentAt.isAfter(weekAgo)).fold<double>(0, (s, e) => s + e.amount);
      final entries = ref.read(journalProvider).where((m) => m.createdAt.isAfter(weekAgo)).length;
      await dn.scheduleReminder(
        id: _Ids.digest,
        title: 'Your week in NOTtEodo',
        body: '$tasksDone tasks done · $notes new notes · $entries journal entries · ${spent.toStringAsFixed(0)} spent. Open for your weekly digest.',
        scheduledTime: nextSunday(19 * 60),
        target: 'home',
        tag: 'Weekly',
        channelId: 'notteodo_daily_engagement',
      );
    }

    // Morning outfit pick.
    await dn.cancelNotification(_Ids.outfit);
    if (p.outfitOfDay) {
      final o = AutomationLogic.outfitOfDay(ref.read(wardrobeProvider).where((o) => !isSampleId(o.id)).toList());
      if (o != null) {
        await dn.scheduleReminder(
          id: _Ids.outfit,
          title: 'Today’s outfit: ${o.title}',
          body: o.items.isEmpty ? 'The one you have not worn for the longest.' : '${o.items} · not worn for a while.',
          scheduledTime: nextOrToday(p.outfitMinute),
          target: 'wardrobe',
          tag: 'Wardrobe',
          channelId: 'notteodo_daily_engagement',
        );
      }
    }
  }

  // --- Reactions to changes -----------------------------------------------------------

  void _onTasks(List<TaskItem>? prev, List<TaskItem> next) {
    if (_applying || prev == null) return;
    final p = ref.read(automationPrefsProvider);
    final before = {for (final t in prev) t.id: t};
    final added = next.where((t) => !before.containsKey(t.id)).toList();
    final finished = next.where((t) => t.completed && before[t.id] != null && !before[t.id]!.completed).toList();

    if (p.repeatHints) {
      final mem = _mem;
      final hinted = {...(mem['hinted'] as List? ?? const []).cast<String>()};
      for (final t in added) {
        final key = AutomationLogic.norm(t.title);
        if (!hinted.contains(key) && AutomationLogic.looksRecurring(t.title, next)) {
          hinted.add(key);
          _toast('“${t.title}” keeps coming back', 'Open it and set Repeat, so it adds itself from now on.');
        }
      }
      mem['hinted'] = hinted.toList();
      _saveMem(mem);
    }

    if (finished.isNotEmpty) {
      final today = AutomationLogic.startOfDay(DateTime.now());
      final doneToday = next.where((t) => t.completedAt != null && !t.completedAt!.isBefore(today)).length;
      if (doneToday >= 3) _tickHabits(HabitAutoTick.tasks3);
    }

    for (final t in added) {
      _runRules(RuleTrigger.taskAdded, text: '${t.title} ${t.notes}', task: t);
    }
    for (final t in finished) {
      _runRules(RuleTrigger.taskDone, text: '${t.title} ${t.notes}', task: t);
    }
  }

  void _onNotes(List<NoteItem>? prev, List<NoteItem> next) {
    if (_applying || prev == null) return;
    final p = ref.read(automationPrefsProvider);
    final before = {for (final n in prev) n.id: n};
    final added = next.where((n) => !before.containsKey(n.id)).toList();
    final changed = next.where((n) => before[n.id] != null && before[n.id]!.updatedAt != n.updatedAt).toList();

    if (added.isNotEmpty) _tickHabits(HabitAutoTick.note);

    if (p.notesToTasks) {
      final mem = _mem;
      final seen = {...(mem['noteLines'] as List? ?? const []).cast<String>()};
      final made = <String>[];
      _apply(() {
        final tasks = ref.read(tasksProvider.notifier);
        for (final n in [...added, ...changed]) {
          for (final line in AutomationLogic.todoLines(n.body)) {
            final key = '${n.id}:${AutomationLogic.norm(line)}';
            if (seen.contains(key)) continue;
            seen.add(key);
            final due = NlpDateParser.tryParse(line);
            tasks.addTask(title: line, dueAt: due, notes: 'From the note “${n.title}”');
            made.add(line);
          }
        }
      });
      if (made.isNotEmpty) {
        // Keep the memory bounded.
        final list = seen.toList();
        mem['noteLines'] = list.length > 2000 ? list.sublist(list.length - 2000) : list;
        _saveMem(mem);
        _toast(made.length == 1 ? 'Added a task from your note' : 'Added ${made.length} tasks from your note', made.take(3).join(', '), type: ToastType.success);
      }
    }

    for (final n in added) {
      _runRules(RuleTrigger.noteAdded, text: '${n.title} ${n.body}');
    }
  }

  void _onExpenses(ExpensesState? prev, ExpensesState next) {
    if (_applying || prev == null) return;
    final p = ref.read(automationPrefsProvider);
    final before = {for (final e in prev.expenses) e.id};
    final added = next.expenses.where((e) => !before.contains(e.id)).toList();
    if (added.isEmpty) return;
    _tickHabits(HabitAutoTick.expense);

    if (p.tripTagging) {
      final trips = ref.read(travelProvider);
      _apply(() {
        for (final e in added) {
          if (e.tripId != null) continue;
          final trip = trips.where((t) {
            if (t.startDate == null || t.endDate == null) return false;
            final s = AutomationLogic.startOfDay(t.startDate!);
            final end = AutomationLogic.startOfDay(t.endDate!).add(const Duration(days: 1));
            return !e.spentAt.isBefore(s) && e.spentAt.isBefore(end);
          }).firstOrNull;
          if (trip != null) {
            ref.read(expensesProvider.notifier).updateExpense(e.id, tripId: trip.id);
            _toast('Added to ${trip.title}', '“${e.title}” was spent during the trip.');
          }
        }
      });
    }

    for (final e in added) {
      _runRules(RuleTrigger.expenseAdded, text: '${e.title} ${e.note} ${e.category}', amount: e.amount);
    }
  }

  void _onHabits(List<HabitItem>? prev, List<HabitItem> next) {
    if (_applying || prev == null) return;
    final now = DateTime.now();
    final before = {for (final h in prev) h.id: h};
    for (final h in next) {
      final was = before[h.id];
      if (was != null && !was.isDoneOn(now) && h.isDoneOn(now)) {
        _runRules(RuleTrigger.habitDone, text: h.title, habitId: h.id);
      }
    }
  }

  void _onJournal(List<MemoirItem>? prev, List<MemoirItem> next) {
    if (_applying || prev == null) return;
    final before = {for (final m in prev) m.id};
    final added = next.where((m) => !before.contains(m.id)).toList();
    if (added.isEmpty) return;
    _tickHabits(HabitAutoTick.journal);
    for (final m in added) {
      _runRules(RuleTrigger.journalAdded, text: '${m.title} ${m.excerpt}');
    }
  }

  void _onShopping(List<ShoppingItem>? prev, List<ShoppingItem> next) {
    if (_applying || prev == null) return;
    final before = {for (final i in prev) i.id: i};
    final justBought = next.where((i) => i.checked && before[i.id] != null && !before[i.id]!.checked).toList();
    if (justBought.isNotEmpty && ref.read(automationPrefsProvider).restock) {
      final mem = _mem;
      final bought = Map<String, dynamic>.from(mem['bought'] as Map? ?? {});
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final i in justBought) {
        final key = AutomationLogic.norm(i.name);
        final list = [...(bought[key] as List? ?? const [])];
        // Ticking twice the same day is one shop.
        if (list.isEmpty || now - (list.last as num).toInt() > Duration.millisecondsPerDay / 2) list.add(now);
        bought[key] = list.length > 12 ? list.sublist(list.length - 12) : list;
      }
      mem['bought'] = bought;
      _saveMem(mem);
    }
    for (final i in next.where((i) => !before.containsKey(i.id))) {
      _runRules(RuleTrigger.shoppingAdded, text: '${i.name} ${i.store}');
    }
  }

  void _onTrips(List<TravelTrip>? prev, List<TravelTrip> next) {
    if (_applying || prev == null || !ref.read(automationPrefsProvider).packingLists) return;
    final before = {for (final t in prev) t.id};
    final added = next.where((t) => !before.contains(t.id) && t.packingList.isEmpty).toList();
    if (added.isEmpty) return;
    // Let the editor finish saving the trip first.
    _packing?.cancel();
    _packing = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _apply(() {
        final n = ref.read(travelProvider.notifier);
        for (final t in added) {
          final fresh = ref.read(travelProvider).where((x) => x.id == t.id).firstOrNull;
          if (fresh == null || fresh.packingList.isNotEmpty) continue;
          for (final item in AutomationLogic.packingFor(fresh)) {
            n.addPackingItem(t.id, item);
          }
          _toast('Packing list ready for ${t.title}', 'A starter list based on the trip. Edit it in Travel.', type: ToastType.success);
        }
      });
    });
  }

  void _onEvents(List<PlannerEvent>? prev, List<PlannerEvent> next) {
    if (_applying || prev == null) return;
    if (next.length > prev.length) _tickHabits(HabitAutoTick.focus);
  }

  void _tickHabits(HabitAutoTick kind) {
    final ticks = ref.read(automationPrefsProvider).habitTicks;
    final ids = [for (final e in ticks.entries) if (e.value == kind) e.key];
    if (ids.isEmpty) return;
    final now = DateTime.now();
    final done = <String>[];
    _apply(() {
      final n = ref.read(habitsProvider.notifier);
      for (final h in ref.read(habitsProvider)) {
        if (!ids.contains(h.id) || h.isDoneOn(now)) continue;
        h.isCounted ? n.bump(h.id) : n.toggleHabit(h.id);
        done.add(h.title);
      }
    });
    if (done.isNotEmpty) _toast('Habit ticked off', done.join(', '), type: ToastType.success);
  }

  void _runRules(RuleTrigger trigger, {required String text, TaskItem? task, double amount = 0, String habitId = ''}) {
    final rules = ref.read(automationPrefsProvider).rules.where((r) => r.enabled && r.when == trigger);
    for (final r in rules) {
      if (!r.matchesText(text)) continue;
      if (trigger == RuleTrigger.expenseAdded && amount < r.minAmount) continue;
      if (trigger == RuleTrigger.habitDone && r.habitId.isNotEmpty && r.habitId != habitId) continue;
      _apply(() => _do(r, text: text, task: task));
    }
  }

  void _do(AutomationRule r, {required String text, TaskItem? task}) {
    final v = r.value.trim();
    switch (r.then) {
      case RuleAction.notify:
        DeviceNotificationService().showSystemNotification(title: v.isEmpty ? 'Automation' : v, message: text.trim());
      case RuleAction.setPriority:
        if (task != null && v.isNotEmpty) ref.read(tasksProvider.notifier).edit(task.id, (t) => t.copyWith(priority: v));
      case RuleAction.setSpace:
        if (task != null && v.isNotEmpty) ref.read(tasksProvider.notifier).edit(task.id, (t) => t.copyWith(space: v));
      case RuleAction.addTask:
        if (v.isNotEmpty) ref.read(tasksProvider.notifier).addTask(title: v);
      case RuleAction.addShopping:
        if (v.isNotEmpty) ref.read(shoppingProvider.notifier).addItem(name: v, store: '', price: 0);
      case RuleAction.tickHabit:
        {
          final h = ref.read(habitsProvider).where((h) => h.id == v).firstOrNull;
          if (h != null && !h.isDoneOn(DateTime.now())) {
            h.isCounted ? ref.read(habitsProvider.notifier).bump(h.id) : ref.read(habitsProvider.notifier).toggleHabit(h.id);
          }
        }
      case RuleAction.addEvent:
        {
          final when = NlpDateParser.tryParse(text);
          if (when != null) {
            ref.read(eventsProvider.notifier).addEvent(title: text.trim().split('\n').first, startsAt: when);
            _toast('Added to your planner', DateLabels.relative(when));
          }
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<TaskItem>>(tasksProvider, _onTasks);
    ref.listen<List<NoteItem>>(notesProvider, _onNotes);
    ref.listen<ExpensesState>(expensesProvider, _onExpenses);
    ref.listen<List<HabitItem>>(habitsProvider, _onHabits);
    ref.listen<List<MemoirItem>>(journalProvider, _onJournal);
    ref.listen<List<ShoppingItem>>(shoppingProvider, _onShopping);
    ref.listen<List<TravelTrip>>(travelProvider, _onTrips);
    ref.listen<List<PlannerEvent>>(eventsProvider, _onEvents);
    ref.listen<AutomationPrefs>(automationPrefsProvider, (_, __) => _dailyPass());
    return widget.child;
  }
}
