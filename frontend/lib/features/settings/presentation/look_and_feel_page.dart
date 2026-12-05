import 'package:flutter/material.dart';
import '../../../core/motion/craft_bus.dart';
import '../../../core/motion/craft_host.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/editorial/editorial_chrome.dart' show editorialModuleNames;
import '../../../core/editorial/editorial_kit.dart';
import '../../../core/editorial/editorial_mode.dart';
import '../../../core/editorial/view_style_chooser.dart';
import '../../../core/motion/motion.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/sending_animation_overlay.dart';
import '../../expenses/presentation/paper_receipt_sheet.dart';

/// Every look-and-feel choice on one page: view, colour, type, size, spacing, motion,
/// gestures, the dock and which sections show. Changes apply as you tap them.
class LookAndFeelPage extends ConsumerWidget {
  const LookAndFeelPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ed = Ed.of(context);
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    final p = UiPrefs.of(s);

    void setUi(String key, Object? value) {
      HapticFeedback.selectionClick();
      n.setUi(key, value);
      // Plain helpers (edBox, type) read statics: rebuild everything so the change shows at once.
      rebuildAllWidgets(context);
    }

    Widget choice(String label, bool selected, VoidCallback onTap, {String? note, TextStyle? style}) => Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 28, child: Text(selected ? '●' : '○', style: ed.entry.copyWith(color: selected ? ed.accent : ed.faint))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: Motion.standard,
                          style: (style ?? ed.entry).copyWith(color: selected ? ed.ink : ed.muted),
                          child: Text(label),
                        ),
                        if (note != null) Text(note, style: ed.meta),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    Widget toggle(String label, String note, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Text(label, style: ed.entry), Text(note, style: ed.meta)],
                  ),
                ),
                Switch.adaptive(value: value, activeTrackColor: ed.accent, onChanged: onChanged),
              ],
            ),
          ),
        );

    const modules = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

    return EditorialDetail(
      kicker: 'Settings',
      title: 'Look & feel',
      standfirst: 'Make the pages yours. Every change applies straight away and follows your account.',
      children: [
        const EditorialSectionLabel('View'),
        for (final style in const ['editorial', 'bento'])
          choice(viewStyleName(style), s.cardStyle == style, () => toggleViewStyle(context, ref, to: style), note: viewStyleDescription(style)),
        EditorialAction(
          label: 'Compare them side by side  →',
          muted: true,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ViewStyleChooser())),
        ),

        const EditorialSectionLabel('Accent colour'),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final a in UiPrefs.accents)
              Semantics(
                button: true,
                selected: p.accent == a,
                label: a,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => setUi('accent', a),
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: Motion.standard,
                        curve: Motion.settle,
                        width: p.accent == a ? 34 : 26,
                        height: p.accent == a ? 34 : 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: ed.dark ? accentColors[a]!.$2 : accentColors[a]!.$1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('${a[0].toUpperCase()}${a.substring(1)}', style: ed.meta.copyWith(fontSize: 12, color: p.accent == a ? ed.ink : ed.muted)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Used for marks, links and highlights in the Editorial view.', style: ed.meta),
        ),

        const EditorialSectionLabel('Text size'),
        EditorialTabs(
          options: const ['Smaller', 'Regular', 'Larger', 'Largest', 'Sovereign'],
          selected: switch (p.textScale.toLowerCase()) {
            'sovereign' => 'Sovereign',
            'largest' => 'Largest',
            'larger' => 'Larger',
            'smaller' || 'compact' => 'Smaller',
            _ => 'Regular',
          },
          onSelected: (v) => setUi('textScale', v.toLowerCase()),
        ),
        Text('The quick brown fox writes today’s plan.', style: ed.body),
        Text('Added on top of your phone’s own text size.', style: ed.meta),

        const EditorialSectionLabel('Headlines'),
        for (final h in UiPrefs.headlines.entries)
          choice(
            '${h.key[0].toUpperCase()}${h.key.substring(1)}',
            p.headline == h.key,
            () => setUi('headline', h.key),
            note: h.value,
            style: GoogleFonts.getFont(h.value, fontSize: 22, fontWeight: FontWeight.w600),
          ),

        const EditorialSectionLabel('Spacing'),
        EditorialTabs(
          options: const ['Compact', 'Comfortable', 'Airy'],
          selected: '${p.density[0].toUpperCase()}${p.density.substring(1)}',
          onSelected: (v) => setUi('density', v.toLowerCase()),
        ),

        const EditorialSectionLabel('Light and dark'),
        EditorialTabs(
          options: const ['System', 'Light', 'Dark'],
          selected: switch (s.themeMode) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', _ => 'System' },
          onSelected: (v) => n.setThemeMode(switch (v) { 'Light' => ThemeMode.light, 'Dark' => ThemeMode.dark, _ => ThemeMode.system }),
        ),

        const EditorialSectionLabel('Feel'),
        toggle('Calm motion', 'Fewer and shorter animations.', s.reducedMotion, n.setReducedMotion),
        toggle('Tactile ceremonies', 'Paper bills, plane dispatches, wax seals, stamps, ink ticks, crumpled paper and the other desk-top moments.', p.tactileCeremonies, (v) => setUi('tactileCeremonies', v)),
        toggle('Swipe actions', 'Swipe right to finish, left to delete.', p.swipeActions, (v) => setUi('swipeActions', v)),
        toggle('Ask before deleting', 'Confirm a swipe that deletes.', p.confirmDeletes, (v) => setUi('confirmDeletes', v)),
        toggle('Celebrate wins', 'A small moment when you finish a habit or a day.', p.celebrate, (v) => setUi('celebrate', v)),
        toggle('Daily edition masthead', 'Living gazette header with issue number, volume and day cadence (off by default).', p.dailyEdition, (v) => setUi('dailyEdition', v)),
        toggle('Pinch to switch views', 'Pinch inward on Cards to flatten into Editorial; spread outward to restore Cards.', p.pinchToSwitchView, (v) => setUi('pinchToSwitchView', v)),

        const EditorialSectionLabel('Ceremony finish'),
        for (final entry in const [
          ('adaptive', 'Match view', 'Words & ink impressions in Editorial; sculpted pods in Cards.'),
          ('editorial', 'Paper press', 'Always render borderless ink-on-paper stamps, seals and press feeds.'),
          ('cards', 'Sculpted cards', 'Always render dimensional obsidian & crimson tactile pods.'),
        ])
          choice(
            entry.$2,
            p.ceremonyFinish == entry.$1,
            () => setUi('ceremonyFinish', entry.$1),
            note: entry.$3,
          ),

        const EditorialSectionLabel('Ceremony showcase'),
        Text('Tap any tactile animation to preview how it performs in the active finish.', style: ed.meta),
        const SizedBox(height: 6),
        Wrap(
          spacing: 18,
          runSpacing: 2,
          children: [
            EditorialAction(
              label: 'Paper bill',
              muted: !p.tactileCeremonies,
              onTap: () => showPaperReceiptDialog(
                context,
                currencySymbol: s.currencySymbol,
                headerLabel: 'ATELIER SPECIMEN SLIP',
                bill: SplitBillRecord(
                  id: 'preview_slip',
                  title: 'NOTtEodo Press',
                  paidBy: 'You',
                  splitMode: 'equal',
                  billDate: DateTime.now(),
                  subtotal: 480,
                  items: const [
                    BillLineItem(id: '1', title: 'Espresso & notebook', amount: 240),
                    BillLineItem(id: '2', title: 'Archival linen paper', amount: 240),
                  ],
                  shares: const [SplitParticipantShare(name: 'You', amount: 480, settled: true)],
                ),
              ),
            ),
            EditorialAction(
              label: 'Paper plane',
              muted: !p.tactileCeremonies,
              onTap: () => runWithSendingAnimation(
                context,
                title: 'Dispatch Complete',
                subtitle: 'Clean editorial delivery test',
                action: () async {},
              ),
            ),
            EditorialAction(
              label: 'Laser scan',
              muted: !p.tactileCeremonies,
              onTap: () => showOpticalScanCeremony(
                context,
                title: 'Scanning Proof',
                subtitle: 'Lineage & typography verification',
                task: () async {},
              ),
            ),
            EditorialAction(
              label: 'Coin drop',
              muted: !p.tactileCeremonies,
              onTap: () => showVaultCoinCeremony(
                context,
                title: 'Ledger Reconciled',
                amountText: '${s.currencySymbol}480',
                badge: 'VERIFIED',
              ),
            ),
            EditorialAction(
              label: 'Passport stamp',
              muted: !p.tactileCeremonies,
              onTap: () => showPassportStampCeremony(
                context,
                destination: 'Kyoto',
                badge: 'CLEARED',
                subtitle: 'Custom stationery border impression',
              ),
            ),
            EditorialAction(
              label: 'Wax seal',
              muted: !p.tactileCeremonies,
              onTap: () => showVaultSealCeremony(
                context,
                title: 'Archive Locked',
                badge: 'SEALED',
                subtitle: 'Private edition secured behind PIN',
              ),
            ),
            EditorialAction(
              label: 'Boutique tag',
              muted: !p.tactileCeremonies,
              onTap: () => showBoutiqueTagCeremony(
                context,
                title: 'Linen Suit',
                badge: 'CURATED',
                subtitle: 'Added to personal lookbook',
              ),
            ),
            for (final (label, event) in const [
              ('Ink tick', CraftEvent(CraftCue.inkTick)),
              ('Done stamp', CraftEvent(CraftCue.doneStamp, label: 'All clear today')),
              ('Sticky peel', CraftEvent(CraftCue.stickyPeel)),
              ('Calendar tear', CraftEvent(CraftCue.calendarTear, stage: 14, label: '15')),
              ('Card flight', CraftEvent(CraftCue.cardFly, label: 'Tomorrow')),
              ('Typewriter', CraftEvent(CraftCue.typewriter, label: 'Morning pages')),
              ('Folder tuck', CraftEvent(CraftCue.folderTuck, label: 'Ideas')),
              ('Push-pin', CraftEvent(CraftCue.pushPin)),
              ('Sprout', CraftEvent(CraftCue.sprout, stage: 4)),
              ('Bloom', CraftEvent(CraftCue.bloom, stage: 7)),
              ('Hole punch', CraftEvent(CraftCue.holePunch, stage: 6)),
              ('Abacus bead', CraftEvent(CraftCue.abacusBead, stage: 5)),
              ('Polaroid', CraftEvent(CraftCue.polaroid, label: 'Kyoto, spring')),
              ('Washi tape', CraftEvent(CraftCue.washiTape)),
              ('Pressed flower', CraftEvent(CraftCue.pressedFlower, label: 'Grateful', mood: 'Grateful')),
              ('Ink blot', CraftEvent(CraftCue.inkBlot, label: 'Calm', mood: 'Calm')),
              ('Coin jar', CraftEvent(CraftCue.coinJar, fraction: 0.62)),
              ('Budget gauge', CraftEvent(CraftCue.budgetGauge, fraction: 1.08)),
              ('Shredder', CraftEvent(CraftCue.shredder)),
              ('Tote bag', CraftEvent(CraftCue.toteBag, stage: 3)),
              ('Hanger', CraftEvent(CraftCue.hangerSwing)),
              ('Worn tag', CraftEvent(CraftCue.tagPunch, stage: 4)),
              ('Map pin', CraftEvent(CraftCue.mapPin, label: 'Lisbon')),
              ('Boarding pass', CraftEvent(CraftCue.boardingPass, label: 'Lisbon')),
              ('Crumple', CraftEvent(CraftCue.crumple)),
              ('Restore', CraftEvent(CraftCue.uncrumple)),
              ('Postbox', CraftEvent(CraftCue.postbox)),
              ('Padlock', CraftEvent(CraftCue.padlock)),
              ('Safe dial', CraftEvent(CraftCue.safeDial)),
              ('Library card', CraftEvent(CraftCue.libraryCard, label: 'Allen')),
              ('Flip-book', CraftEvent(CraftCue.flipbook)),
            ])
              EditorialAction(label: label, muted: !p.tactileCeremonies, onTap: () => playCraft(context, event)),
          ],
        ),

        const EditorialSectionLabel('Start on'),
        EditorialTabs(
          options: const ['Today', 'Notes', 'Tasks', 'Planner'],
          selected: const ['Today', 'Notes', 'Tasks', 'Planner'][s.defaultStartScreen.clamp(0, 3)],
          onSelected: (v) => n.setDefaultStartScreen(const ['Today', 'Notes', 'Tasks', 'Planner'].indexOf(v)),
        ),

        EditorialSectionLabel('Dock', count: p.dock.length),
        Text('Pick four places for the Editorial dock, in the order you tap them.', style: ed.meta),
        Wrap(
          spacing: 18,
          children: [
            for (final m in [0, ...modules])
              EditorialAction(
                label: p.dock.contains(m) ? '${p.dock.indexOf(m) + 1}  ${editorialModuleNames[m]}' : editorialModuleNames[m]!,
                muted: !p.dock.contains(m),
                onTap: () {
                  final dock = [...p.dock];
                  if (!dock.remove(m)) {
                    if (dock.length >= 4) dock.removeAt(0);
                    dock.add(m);
                  }
                  setUi('dock', dock.isEmpty ? null : dock);
                },
              ),
          ],
        ),

        const EditorialSectionLabel('Show in the menu'),
        for (final m in modules)
          toggle(editorialModuleNames[m]!, p.hiddenModules.contains(m) ? 'Hidden' : 'Shown', !p.hiddenModules.contains(m), (show) {
            final hidden = {...p.hiddenModules};
            show ? hidden.remove(m) : hidden.add(m);
            setUi('hidden', hidden.isEmpty ? null : hidden.toList());
          }),

        const SizedBox(height: 24),
        EditorialAction(
          label: 'Reset look & feel',
          muted: true,
          onTap: () {
            for (final k in ['accent', 'textScale', 'headline', 'density', 'swipeActions', 'confirmDeletes', 'celebrate', 'dailyEdition', 'pinchToSwitchView', 'tactileCeremonies', 'ceremonyFinish', 'dock', 'hidden']) {
              n.setUi(k, null);
            }
            rebuildAllWidgets(context);
          },
        ),
      ],
    );
  }
}
