import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/editorial/editorial_chrome.dart' show editorialModuleNames;
import '../../../core/editorial/editorial_kit.dart';
import '../../../core/editorial/editorial_mode.dart';
import '../../../core/editorial/view_style_chooser.dart';
import '../../../core/motion/craft_bus.dart';
import '../../../core/motion/craft_host.dart';
import '../../../core/motion/motion.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/bento_pod.dart';
import '../../../core/widgets/card_kit.dart';
import '../../../core/widgets/sending_animation_overlay.dart';
import '../../expenses/presentation/paper_receipt_sheet.dart';
import 'settings_subpages.dart';

/// Every look-and-feel choice on one page: view, colour, type, size, spacing, motion,
/// gestures, the dock and which sections show. Changes apply as you tap them.
///
/// The page follows the view it is opened from: ruled sections on paper in the
/// Editorial view, glass cards in the Cards view.
class LookAndFeelPage extends ConsumerWidget {
  const LookAndFeelPage({super.key});

  static const _craftPreviews = [
    ('Ink tick', CraftEvent(CraftCue.inkTick)),
    ('Done stamp', CraftEvent(CraftCue.doneStamp)),
    ('Sticky peel', CraftEvent(CraftCue.stickyPeel)),
    ('Calendar tear', CraftEvent(CraftCue.calendarTear, stage: 14, label: '15')),
    ('Card flight', CraftEvent(CraftCue.cardFly, label: 'Tomorrow')),
    ('Typewriter', CraftEvent(CraftCue.typewriter, label: 'Morning pages')),
    ('Folder tuck', CraftEvent(CraftCue.folderTuck, label: 'Ideas')),
    ('Push-pin', CraftEvent(CraftCue.pushPin)),
    ('Sprout', CraftEvent(CraftCue.sprout, stage: 4, label: 'Read 20 pages')),
    ('Bloom', CraftEvent(CraftCue.bloom, stage: 7, label: 'Read 20 pages')),
    ('Hole punch', CraftEvent(CraftCue.holePunch, stage: 6, label: 'Drink water')),
    ('Abacus bead', CraftEvent(CraftCue.abacusBead, stage: 5)),
    ('Polaroid', CraftEvent(CraftCue.polaroid, label: 'Kyoto, spring')),
    ('Washi tape', CraftEvent(CraftCue.washiTape, label: 'Studio corner')),
    ('Pressed flower', CraftEvent(CraftCue.pressedFlower, label: 'Grateful', mood: 'Grateful')),
    ('Ink blot', CraftEvent(CraftCue.inkBlot, label: 'Calm', mood: 'Calm')),
    ('Coin jar', CraftEvent(CraftCue.coinJar, fraction: 0.62, label: 'New camera')),
    ('Budget gauge', CraftEvent(CraftCue.budgetGauge, fraction: 1.08)),
    ('Shredder', CraftEvent(CraftCue.shredder)),
    ('Tote bag', CraftEvent(CraftCue.toteBag, stage: 3)),
    ('Hanger', CraftEvent(CraftCue.hangerSwing, label: 'Linen suit')),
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
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ed = Ed.of(context);
    final c = CardInk.of(context);
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    final p = UiPrefs.of(s);
    final cards = s.cardStyle != 'editorial';

    final ink = cards ? c.ink : ed.ink;
    final muted = cards ? c.muted : ed.muted;
    final accent = cards ? c.mark : ed.accent;
    final meta = cards ? c.meta : ed.meta;
    final entry = cards ? c.body : ed.entry;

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
                  if (cards)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 12),
                      child: AnimatedContainer(
                        duration: Motion.standard,
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: selected ? accent : c.hairline, width: selected ? 5.5 : 1.6),
                        ),
                      ),
                    )
                  else
                    SizedBox(width: 28, child: Text(selected ? '●' : '○', style: ed.entry.copyWith(color: selected ? ed.accent : ed.faint))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: Motion.standard,
                          style: (style ?? entry).copyWith(color: selected ? ink : muted),
                          child: Text(label),
                        ),
                        if (note != null) Text(note, style: meta),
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
                    children: [Text(label, style: entry), Text(note, style: meta)],
                  ),
                ),
                Switch.adaptive(value: value, activeTrackColor: cards ? c.fill : ed.accent, onChanged: onChanged),
              ],
            ),
          ),
        );

    Widget tabs(List<String> options, String selected, ValueChanged<String> onSelected) => cards
        ? CardTabs(options: options, selected: selected, onSelected: onSelected)
        : EditorialTabs(options: options, selected: selected, onSelected: onSelected);

    /// A tappable word: an underlined link in Editorial, a pill in Cards.
    Widget chip(String label, VoidCallback onTap, {bool on = true}) {
      if (!cards) return EditorialAction(label: label, muted: !on, onTap: onTap);
      return Semantics(
        button: true,
        selected: on,
        child: Pressable(
          pressedScale: 0.94,
          hoverLift: 0,
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.standard,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: on ? c.fill.withValues(alpha: 0.10) : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? c.fill.withValues(alpha: 0.45) : c.hairline),
            ),
            child: Text(label, style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? ink : muted)),
          ),
        ),
      );
    }

    Widget chips(List<Widget> items) => Padding(
          padding: EdgeInsets.only(top: cards ? 6 : 0),
          child: Wrap(spacing: cards ? 8 : 18, runSpacing: cards ? 8 : 2, children: items),
        );

    Widget link(String label, VoidCallback onTap) =>
        cards ? Padding(padding: const EdgeInsets.only(top: 8), child: CardLink(label: label, onTap: onTap)) : EditorialAction(label: label, muted: true, onTap: onTap);

    const modules = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

    final sections = <(String, int?, List<Widget>)>[
      ('View', null, [
        for (final style in const ['editorial', 'bento'])
          choice(viewStyleName(style), s.cardStyle == style, () => toggleViewStyle(context, ref, to: style), note: viewStyleDescription(style)),
        link('Compare them side by side  →', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ViewStyleChooser()))),
      ]),
      ('Accent colour', null, [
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
                      Text('${a[0].toUpperCase()}${a.substring(1)}', style: meta.copyWith(fontSize: 12, color: p.accent == a ? ink : muted)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Used for marks, links and highlights in the Editorial view.', style: meta),
        ),
      ]),
      ('Text size', null, [
        tabs(
          const ['Smaller', 'Regular', 'Larger', 'Largest', 'Huge'],
          switch (p.textScale.toLowerCase()) {
            'sovereign' => 'Huge',
            'largest' => 'Largest',
            'larger' => 'Larger',
            'smaller' || 'compact' => 'Smaller',
            _ => 'Regular',
          },
          // "Huge" is stored under its original key so saved settings keep working.
          (v) => setUi('textScale', v == 'Huge' ? 'sovereign' : v.toLowerCase()),
        ),
        const SizedBox(height: 6),
        Text('The quick brown fox writes today’s plan.', style: cards ? c.body : ed.body),
        Text('Added on top of your phone’s own text size.', style: meta),
      ]),
      ('Headlines', null, [
        for (final h in UiPrefs.headlines.entries)
          choice(
            '${h.key[0].toUpperCase()}${h.key.substring(1)}',
            p.headline == h.key,
            () => setUi('headline', h.key),
            note: h.value,
            style: GoogleFonts.getFont(h.value, fontSize: 22, fontWeight: FontWeight.w600),
          ),
      ]),
      ('Spacing', null, [
        tabs(const ['Compact', 'Comfortable', 'Airy'], '${p.density[0].toUpperCase()}${p.density.substring(1)}', (v) => setUi('density', v.toLowerCase())),
      ]),
      ('Light and dark', null, [
        tabs(
          const ['System', 'Light', 'Dark'],
          switch (s.themeMode) { ThemeMode.light => 'Light', ThemeMode.dark => 'Dark', _ => 'System' },
          (v) => n.setThemeMode(switch (v) { 'Light' => ThemeMode.light, 'Dark' => ThemeMode.dark, _ => ThemeMode.system }),
        ),
      ]),
      ('Feel', null, [
        toggle('Calm motion', 'Fewer and shorter animations.', s.reducedMotion, n.setReducedMotion),
        toggle('Tactile ceremonies', 'Paper bills, plane dispatches, wax seals, passport stamps and scan beams.', p.tactileCeremonies, (v) => setUi('tactileCeremonies', v)),
        toggle('Craft animations', 'Ink ticks, crumpled paper, growing plants and other small moments on everyday actions (off by default).', p.craftFlourishes, (v) => setUi('craftFlourishes', v)),
        toggle('Swipe actions', 'Swipe right to finish, left to delete.', p.swipeActions, (v) => setUi('swipeActions', v)),
        toggle('Ask before deleting', 'Confirm a swipe that deletes.', p.confirmDeletes, (v) => setUi('confirmDeletes', v)),
        toggle('Celebrate wins', 'A small moment when you finish a habit or a day.', p.celebrate, (v) => setUi('celebrate', v)),
        toggle('Daily edition masthead', 'A newspaper-style header with the date and issue number (off by default).', p.dailyEdition, (v) => setUi('dailyEdition', v)),
        toggle('Pinch to switch views', 'Pinch inward on Cards to flatten into Editorial; spread outward to restore Cards.', p.pinchToSwitchView, (v) => setUi('pinchToSwitchView', v)),
      ]),
      ('Ceremony finish', null, [
        for (final e in const [
          ('adaptive', 'Match view', 'Words & ink impressions in Editorial; sculpted pods in Cards.'),
          ('editorial', 'Paper press', 'Always render borderless ink-on-paper stamps, seals and press feeds.'),
          ('cards', 'Sculpted cards', 'Always show raised black-and-red cards.'),
        ])
          choice(e.$2, p.ceremonyFinish == e.$1, () => setUi('ceremonyFinish', e.$1), note: e.$3),
      ]),
      ('Ceremony showcase', null, [
        Text('Tap any tactile animation to preview how it performs in the active finish.', style: meta),
        const SizedBox(height: 6),
        chips([
          chip('Paper bill', on: p.tactileCeremonies, () => showPaperReceiptDialog(
                context,
                currencySymbol: s.currencySymbol,
                headerLabel: 'SAMPLE RECEIPT',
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
              )),
          chip('Paper plane', on: p.tactileCeremonies, () => runWithSendingAnimation(
                context,
                title: 'Dispatch Complete',
                subtitle: 'Clean editorial delivery test',
                action: () async {},
              )),
          chip('Laser scan', on: p.tactileCeremonies, () => showOpticalScanCeremony(
                context,
                title: 'Scanning Proof',
                subtitle: 'Lineage & typography verification',
                task: () async {},
              )),
          chip('Coin drop', on: p.tactileCeremonies, () => showVaultCoinCeremony(
                context,
                title: 'Ledger Reconciled',
                amountText: '${s.currencySymbol}480',
                badge: 'VERIFIED',
              )),
          chip('Passport stamp', on: p.tactileCeremonies, () => showPassportStampCeremony(
                context,
                destination: 'Kyoto',
                badge: 'CLEARED',
                subtitle: 'Custom stationery border impression',
              )),
          chip('Wax seal', on: p.tactileCeremonies, () => showVaultSealCeremony(
                context,
                title: 'Archive Locked',
                badge: 'SEALED',
                subtitle: 'Private edition secured behind PIN',
              )),
          chip('Boutique tag', on: p.tactileCeremonies, () => showBoutiqueTagCeremony(
                context,
                title: 'Linen Suit',
                badge: 'CURATED',
                subtitle: 'Added to personal lookbook',
              )),
        ]),
      ]),
      ('Craft animations', null, [
        Text(
          p.craftFlourishes
              ? 'Tap any to preview. They play on everyday actions in the active finish.'
              : 'Off. Tap any to preview, then switch on Craft animations under Feel to use them.',
          style: meta,
        ),
        const SizedBox(height: 6),
        chips([
          for (final (label, event) in _craftPreviews) chip(label, on: p.craftFlourishes, () => playCraft(context, event, force: true)),
        ]),
      ]),
      ('Start on', null, [
        tabs(
          const ['Today', 'Notes', 'Tasks', 'Planner'],
          const ['Today', 'Notes', 'Tasks', 'Planner'][s.defaultStartScreen.clamp(0, 3)],
          (v) => n.setDefaultStartScreen(const ['Today', 'Notes', 'Tasks', 'Planner'].indexOf(v)),
        ),
      ]),
      ('Dock', p.dock.length, [
        Text('Pick four places for the Editorial dock, in the order you tap them.', style: meta),
        chips([
          for (final m in [0, ...modules])
            chip(
              p.dock.contains(m) ? '${p.dock.indexOf(m) + 1}  ${editorialModuleNames[m]}' : editorialModuleNames[m]!,
              on: p.dock.contains(m),
              () {
                final dock = [...p.dock];
                if (!dock.remove(m)) {
                  if (dock.length >= 4) dock.removeAt(0);
                  dock.add(m);
                }
                setUi('dock', dock.isEmpty ? null : dock);
              },
            ),
        ]),
      ]),
      ('Show in the menu', null, [
        for (final m in modules)
          toggle(editorialModuleNames[m]!, p.hiddenModules.contains(m) ? 'Hidden' : 'Shown', !p.hiddenModules.contains(m), (show) {
            final hidden = {...p.hiddenModules};
            show ? hidden.remove(m) : hidden.add(m);
            setUi('hidden', hidden.isEmpty ? null : hidden.toList());
          }),
      ]),
    ];

    void reset() {
      for (final k in ['accent', 'textScale', 'headline', 'density', 'swipeActions', 'confirmDeletes', 'celebrate', 'dailyEdition', 'pinchToSwitchView', 'tactileCeremonies', 'craftFlourishes', 'ceremonyFinish', 'dock', 'hidden']) {
        n.setUi(k, null);
      }
      rebuildAllWidgets(context);
    }

    if (cards) {
      return SettingsSubpageScaffold(
        categoryLabel: 'Personal',
        title: 'Look & feel',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('Make the pages yours. Every change applies straight away and follows your account.', style: c.meta.copyWith(fontSize: 14)),
            ),
            for (final (title, count, children) in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: BentoPod(
                  style: PodTextureStyle.glass,
                  padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CardLabel(title, trailing: count?.toString()),
                      const SizedBox(height: 4),
                      ...children,
                    ],
                  ),
                ),
              ),
            Center(child: CardLink(label: 'Reset look & feel', onTap: reset)),
          ],
        ),
      );
    }

    return EditorialDetail(
      kicker: 'Settings',
      title: 'Look & feel',
      standfirst: 'Make the pages yours. Every change applies straight away and follows your account.',
      children: [
        for (final (title, count, children) in sections) ...[
          EditorialSectionLabel(title, count: count),
          ...children,
        ],
        const SizedBox(height: 24),
        EditorialAction(label: 'Reset look & feel', muted: true, onTap: reset),
      ],
    );
  }
}
