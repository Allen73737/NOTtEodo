import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/automation/automations.dart';
import '../../../core/editorial/editorial_kit.dart';
import '../../../core/places/places.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/entry_editor.dart' show noteSpaces, taskPriorities;
import '../../places/presentation/places_page.dart';

/// Every automation in one place, grouped by the part of life it helps with.
class AutomationsPage extends ConsumerWidget {
  const AutomationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ed = Ed.of(context);
    final p = ref.watch(automationPrefsProvider);
    final n = ref.read(automationPrefsProvider.notifier);
    final habits = ref.watch(habitsProvider).where((h) => !isSampleId(h.id)).toList();
    final places = ref.watch(savedPlacesProvider);
    final placeRules = ref.watch(placeRulesProvider).where((r) => r.enabled).length;
    final on = [
      p.carryOver, p.autoPlan, p.notesToTasks, p.repeatHints, p.stuckTasks, p.weeklyHabitReview, p.tripTagging,
      p.journalPrompt, p.weeklyDigest, p.staleNotes, p.restock, p.packingLists, p.outfitOfDay,
    ].where((x) => x).length + p.habitTicks.length + p.rules.where((r) => r.enabled).length + placeRules;

    Widget toggle(String title, String meta, bool value, AutomationPrefs Function(bool) change, {Widget? below}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(title, style: ed.entry),
              subtitle: Text(meta, style: ed.meta),
              value: value,
              onChanged: (v) => n.set(change(v)),
            ),
            if (value && below != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: below),
          ],
        );

    Widget built(String title, String meta) => EditorialEntry(id: 'auto-built-$title', leading: '✓', leadingColor: ed.accent, title: title, meta: meta);

    Future<void> pickMinute(int current, AutomationPrefs Function(int) change) async {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60));
      if (t != null) n.set(change(t.hour * 60 + t.minute));
    }

    String hm(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60).format(context);

    return Scaffold(
      backgroundColor: ed.paper,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back, color: ed.ink), onPressed: () => Navigator.of(context).maybePop()),
          ),
          Expanded(
            child: EditorialPage(
              kicker: 'Settings',
              title: 'Automations',
              standfirst: '$on running. They work quietly in the background and tell you what they did.',
              slivers: [
                SliverList.list(children: [
                  const EditorialSectionLabel('Places'),
                  EditorialEntry(
                    id: 'auto-places',
                    leading: '📍',
                    title: 'Place reminders & check-ins',
                    meta: places.isEmpty
                        ? 'Remind, speak, or tick things off when you reach the gym, church or a shop'
                        : '${places.length} ${places.length == 1 ? 'place' : 'places'} · $placeRules active',
                    trailing: '→',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlacesPage())),
                  ),

                  const EditorialSectionLabel('Tasks'),
                  toggle('Carry over unfinished tasks', 'Tasks left from earlier days move to today, at the same time.', p.carryOver, (v) => p.copyWith(carryOver: v)),
                  toggle('Plan my free time', 'Each morning, tasks without a date go into free half-hours between your events, most important first.', p.autoPlan,
                      (v) => p.copyWith(autoPlan: v)),
                  toggle('Tasks from notes', 'Lines like “- [ ] call the bank Friday” or “TODO: renew passport” in a note become tasks, with the date.',
                      p.notesToTasks, (v) => p.copyWith(notesToTasks: v)),
                  toggle('Spot repeating tasks', 'Suggests Repeat when you add the same task in three different weeks.', p.repeatHints, (v) => p.copyWith(repeatHints: v)),
                  toggle('Tasks that keep slipping', 'A 10 am nudge for tasks moved three days in a row: break it down, time it, or drop it.', p.stuckTasks,
                      (v) => p.copyWith(stuckTasks: v)),

                  const EditorialSectionLabel('Habits'),
                  if (habits.isEmpty) Text('Add a habit to let it tick itself.', style: ed.meta),
                  for (final h in habits)
                    EditorialEntry(
                      id: 'auto-habit-${h.id}',
                      leading: (p.habitTicks[h.id] ?? HabitAutoTick.none) == HabitAutoTick.none ? '○' : '✓',
                      leadingColor: ed.accent,
                      title: h.title,
                      meta: 'Ticks itself: ${(p.habitTicks[h.id] ?? HabitAutoTick.none).label.toLowerCase()}',
                      trailing: '→',
                      onTap: () => showEditorialMenu(
                        context,
                        title: h.title,
                        subtitle: 'Tick it off automatically…',
                        items: [
                          for (final t in HabitAutoTick.values) EditorialMenuItem(t.label, () => n.setHabitTick(h.id, t)),
                        ],
                      ),
                    ),
                  Text('Tip: for gym, church or class, use a place check-in instead (Places, above).', style: ed.meta),
                  toggle('Weekly habit review', 'Sunday 6 pm: your strongest habit and the one slipping.', p.weeklyHabitReview, (v) => p.copyWith(weeklyHabitReview: v)),
                  built('Reminders at each habit’s time', 'Already on: set a time on a habit and it reminds you, only if it is not done yet.'),

                  const EditorialSectionLabel('Money'),
                  toggle('Tag trip spending', 'Expenses logged during a trip’s dates are added to that trip.', p.tripTagging, (v) => p.copyWith(tripTagging: v)),
                  built('Recurring bills', 'Already on: mark an expense “every month” and it adds itself each month.'),
                  built('Budget warnings', 'Already on: set a monthly budget in Settings › Money to be warned near the limit.'),
                  built('Receipt to expense', 'Already on: scan a receipt in the expense editor to fill in amount, store and items.'),

                  const EditorialSectionLabel('Notes & journal'),
                  toggle('Evening journal prompt', 'A gentle question written from your day, skipped if you already wrote.', p.journalPrompt,
                      (v) => p.copyWith(journalPrompt: v),
                      below: EditorialAction(label: 'At ${hm(p.journalMinute)}', onTap: () => pickMinute(p.journalMinute, (m) => p.copyWith(journalMinute: m)))),
                  toggle('Weekly digest', 'Sunday 7 pm: tasks done, notes, journal entries and spending for the week.', p.weeklyDigest, (v) => p.copyWith(weeklyDigest: v)),
                  toggle('Old notes check', 'On Mondays, a note when 3+ notes have not been opened in 3 months.', p.staleNotes, (v) => p.copyWith(staleNotes: v)),
                  built('Automatic spaces', 'Already on with Smart suggestions: new notes and tasks are filed into a space.'),

                  const EditorialSectionLabel('Shopping, travel, wardrobe'),
                  toggle('Restock reminders', 'Things you buy regularly come back to the list when you usually run out.', p.restock, (v) => p.copyWith(restock: v)),
                  toggle('Packing lists for new trips', 'A starter list from the trip’s length and destination (beach, snow, work, trek).', p.packingLists,
                      (v) => p.copyWith(packingLists: v)),
                  toggle('Outfit of the day', 'A morning pick from your wardrobe: the outfit you have not worn for longest.', p.outfitOfDay, (v) => p.copyWith(outfitOfDay: v),
                      below: EditorialAction(label: 'At ${hm(p.outfitMinute)}', onTap: () => pickMinute(p.outfitMinute, (m) => p.copyWith(outfitMinute: m)))),

                  EditorialSectionLabel('Your rules', count: p.rules.length, actionLabel: 'Add', onAction: () => showRuleSheet(context)),
                  if (p.rules.isEmpty) Text('Make your own: “When I add a task with ‘urgent’, set it to High priority.”', style: ed.meta),
                  for (final r in p.rules)
                    EditorialEntry(
                      id: 'auto-rule-${r.id}',
                      leading: '⚡',
                      title: describeRule(r, habits),
                      done: !r.enabled,
                      trailingWidget: Switch(value: r.enabled, onChanged: (v) => n.upsertRule(r.copyWith(enabled: v))),
                      onTap: () => showRuleSheet(context, editing: r),
                    ),

                  const EditorialSectionLabel('Always on'),
                  built('Bin clears itself', 'Deleted things wait 30 days in the Bin, then go for good.'),
                  built('Morning and evening notes', 'Your day’s plan in the morning and a recap at night. Times in Settings › Notifications.'),
                  built('Home-screen widget', 'Shows what is next and keeps itself up to date.'),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

String describeRule(AutomationRule r, List<HabitItem> habits) {
  String habitName(String id) => habits.where((h) => h.id == id).firstOrNull?.title ?? 'a habit';
  final cond = StringBuffer('When ${r.when.label}');
  if (r.when == RuleTrigger.habitDone && r.habitId.isNotEmpty) cond.write(' “${habitName(r.habitId)}”');
  if (r.contains.trim().isNotEmpty) cond.write(' with “${r.contains.trim()}”');
  if (r.when == RuleTrigger.expenseAdded && r.minAmount > 0) cond.write(' of ${r.minAmount.toStringAsFixed(0)} or more');
  final act = switch (r.then) {
    RuleAction.notify => 'notify me${r.value.isEmpty ? '' : ': “${r.value}”'}',
    RuleAction.setPriority => 'set it to ${r.value}',
    RuleAction.setSpace => 'move it to ${r.value}',
    RuleAction.addTask => 'add the task “${r.value}”',
    RuleAction.addShopping => 'add “${r.value}” to shopping',
    RuleAction.tickHabit => 'tick off ${habitName(r.value)}',
    RuleAction.addEvent => 'put its date in my planner',
  };
  return '$cond, $act.';
}

Future<void> showRuleSheet(BuildContext context, {AutomationRule? editing}) {
  final ed = Ed.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ed.paper,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _RuleSheet(editing: editing),
  );
}

class _RuleSheet extends ConsumerStatefulWidget {
  final AutomationRule? editing;
  const _RuleSheet({this.editing});

  @override
  ConsumerState<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends ConsumerState<_RuleSheet> {
  late AutomationRule _r = widget.editing ?? AutomationRule(id: newId());
  late final _contains = TextEditingController(text: _r.contains);
  late final _amount = TextEditingController(text: _r.minAmount > 0 ? _r.minAmount.toStringAsFixed(0) : '');
  late final _value = TextEditingController(text: _needsText(_r.then) ? _r.value : '');

  static bool _needsText(RuleAction a) => a == RuleAction.notify || a == RuleAction.addTask || a == RuleAction.addShopping;

  @override
  void dispose() {
    _contains.dispose();
    _amount.dispose();
    _value.dispose();
    super.dispose();
  }

  List<RuleAction> get _actions => [
        for (final a in RuleAction.values)
          if (!a.needsTask || _r.when.isTask) a,
      ];

  AutomationRule get _current => _r.copyWith(
        contains: _contains.text.trim(),
        minAmount: double.tryParse(_amount.text.trim()) ?? 0,
        value: _needsText(_r.then) ? _value.text.trim() : _r.value,
      );

  bool get _valid {
    final c = _current;
    return switch (c.then) {
      RuleAction.notify || RuleAction.addEvent => true,
      _ => c.value.isNotEmpty,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ed = Ed.of(context);
    final habits = ref.watch(habitsProvider).where((h) => !isSampleId(h.id)).toList();
    final r = _r;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(t.toUpperCase(), style: ed.label));
    Widget chips<T>(List<T> values, T? selected, String Function(T) name, void Function(T) pick) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final v in values) ChoiceChip(label: Text(name(v)), selected: v == selected, onSelected: (_) => pick(v))],
        );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.editing == null ? 'New rule' : 'Edit rule', style: ed.title),
              label('When'),
              chips(RuleTrigger.values, r.when, (t) => t.label, (t) {
                setState(() {
                  _r = r.copyWith(when: t);
                  if (_r.then.needsTask && !t.isTask) _r = _r.copyWith(then: RuleAction.notify, value: '');
                });
              }),
              if (r.when == RuleTrigger.habitDone) ...[
                label('Which habit'),
                chips<String>(['', ...habits.map((h) => h.id)], r.habitId, (id) => id.isEmpty ? 'Any' : habits.firstWhere((h) => h.id == id).title,
                    (id) => setState(() => _r = r.copyWith(habitId: id))),
              ] else
                TextField(
                  controller: _contains,
                  style: ed.body,
                  decoration: const InputDecoration(labelText: 'Only if it mentions (optional)', hintText: 'e.g. urgent, gym, rent'),
                ),
              if (r.when == RuleTrigger.expenseAdded)
                TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  style: ed.body,
                  decoration: const InputDecoration(labelText: 'Only if the amount is at least (optional)'),
                ),
              label('Then'),
              chips(_actions, r.then, (a) => a.label, (a) => setState(() => _r = r.copyWith(then: a, value: ''))),
              const SizedBox(height: 8),
              if (_needsText(r.then))
                TextField(
                  controller: _value,
                  style: ed.body,
                  decoration: InputDecoration(
                    labelText: switch (r.then) {
                      RuleAction.notify => 'Notification title (optional)',
                      RuleAction.addTask => 'Task to add',
                      _ => 'Item to add',
                    },
                  ),
                ),
              if (r.then == RuleAction.setPriority) chips(taskPriorities, r.value, (s) => s, (s) => setState(() => _r = r.copyWith(value: s))),
              if (r.then == RuleAction.setSpace) chips(noteSpaces, r.value, (s) => s, (s) => setState(() => _r = r.copyWith(value: s))),
              if (r.then == RuleAction.tickHabit)
                habits.isEmpty
                    ? Text('Add a habit first.', style: ed.meta)
                    : chips<String>([for (final h in habits) h.id], r.value, (id) => habits.firstWhere((h) => h.id == id).title,
                        (id) => setState(() => _r = r.copyWith(value: id))),
              if (r.then == RuleAction.addEvent) Text('Uses dates written like “tomorrow 5pm” or “Friday”.', style: ed.meta),
              const SizedBox(height: 22),
              Row(children: [
                if (widget.editing != null)
                  EditorialAction(
                    label: 'Delete',
                    muted: true,
                    onTap: () {
                      ref.read(automationPrefsProvider.notifier).removeRule(r.id);
                      Navigator.pop(context);
                    },
                  ),
                const Spacer(),
                EditorialAction(label: 'Cancel', muted: true, onTap: () => Navigator.pop(context)),
                const SizedBox(width: 18),
                EditorialAction(
                  label: 'Save',
                  onTap: () {
                    if (!_valid) return;
                    ref.read(automationPrefsProvider.notifier).upsertRule(_current);
                    Navigator.pop(context);
                  },
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
