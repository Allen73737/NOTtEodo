import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme/app_colors.dart';
import '../editorial/editorial_kit.dart';
import '../editorial/editorial_mode.dart';
import '../motion/motion.dart';
import 'bento_pod.dart';
import 'card_kit.dart';

/// Pieces for pages that follow the chosen view: words on paper in the Editorial view,
/// cards in the Cards view. A page built from these looks at home in both without
/// writing it twice.

/// Text styles and colours for the current view.
class Dx {
  final bool cards;
  final Color paper;
  final Color ink;
  final Color muted;
  final Color accent;
  final TextStyle title;
  final TextStyle entry;
  final TextStyle body;
  final TextStyle meta;
  final TextStyle label;

  const Dx._(this.cards, this.paper, this.ink, this.muted, this.accent, this.title, this.entry, this.body, this.meta, this.label);

  factory Dx.of(BuildContext context) {
    final ed = Ed.of(context);
    if (EditorialMode.active) return Dx._(false, ed.paper, ed.ink, ed.muted, ed.accent, ed.title, ed.entry, ed.body, ed.meta, ed.label);
    final c = CardInk.of(context);
    return Dx._(
      true,
      c.dark ? AppColors.darkBackground : AppColors.background,
      c.ink,
      c.muted,
      c.mark,
      GoogleFonts.bodoniModa(fontSize: 26, height: 1.12, fontWeight: FontWeight.w700, color: c.ink),
      c.body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600),
      c.body.copyWith(fontWeight: FontWeight.w400),
      c.meta,
      c.label.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
    );
  }
}

/// A whole page: masthead and sections, with a way back.
class DualPage extends StatelessWidget {
  final String kicker;
  final String title;
  final String? standfirst;
  final String? actionLabel;
  final VoidCallback? onAction;
  final List<Widget> children;

  const DualPage({super.key, required this.kicker, required this.title, this.standfirst, this.actionLabel, this.onAction, required this.children});

  @override
  Widget build(BuildContext context) {
    final d = Dx.of(context);
    if (!d.cards) {
      return Scaffold(
        backgroundColor: d.paper,
        body: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back, color: d.ink), onPressed: () => Navigator.of(context).maybePop()),
            ),
            Expanded(
              child: EditorialPage(
                kicker: kicker,
                title: title,
                standfirst: standfirst,
                actionLabel: actionLabel,
                onAction: onAction,
                slivers: [SliverList.list(children: children)],
              ),
            ),
          ]),
        ),
      );
    }
    final c = CardInk.of(context);
    return Scaffold(
      backgroundColor: d.paper,
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: 'Back',
                child: Pressable(
                  pressedScale: 0.85,
                  hoverLift: 0,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: SizedBox(width: 44, height: 44, child: Align(alignment: Alignment.centerLeft, child: Icon(LucideIcons.arrowLeft, color: c.ink, size: 21))),
                ),
              ),
              const SizedBox(height: 10),
              Text(kicker, style: c.label),
              const SizedBox(height: 2),
              Text(title, style: GoogleFonts.bodoniModa(fontSize: 34, fontWeight: FontWeight.bold, color: c.ink, height: 1.08)),
              if (standfirst != null) ...[const SizedBox(height: 8), Text(standfirst!, style: c.meta.copyWith(fontSize: 14))],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 14),
                CardAction(label: actionLabel!, icon: LucideIcons.plus, onTap: onAction!),
              ],
              const SizedBox(height: 18),
              ...children,
            ].revealed(),
          ),
        ),
      ),
    );
  }
}

/// A titled group: a small-capitals label over its lines, or one card.
class DualSection extends StatelessWidget {
  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;
  final List<Widget> children;

  const DualSection(this.title, {super.key, this.count, this.actionLabel, this.onAction, required this.children});

  @override
  Widget build(BuildContext context) {
    // Switch rows and list tiles draw their ripple on a Material; the page and card
    // backgrounds would hide it, so each section gives them their own.
    if (EditorialMode.active) {
      return Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [EditorialSectionLabel(title, count: count, actionLabel: actionLabel, onAction: onAction), ...children],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BentoPod(
        style: PodTextureStyle.glass,
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: CardLabel(title, trailing: count?.toString())),
              if (actionLabel != null && onAction != null) CardLink(label: actionLabel!, onTap: onAction!),
            ]),
            const SizedBox(height: 6),
            ...children,
          ],
          ),
        ),
      ),
    );
  }
}

/// One line in a list: a mark, a title, a line underneath, and what it opens.
class DualEntry extends StatelessWidget {
  final String id;
  final String title;
  final String? meta;
  final String? leading;
  final Color? leadingColor;
  final String? trailing;
  final Widget? trailingWidget;
  final bool done;
  final VoidCallback? onTap;

  const DualEntry({
    super.key,
    required this.id,
    required this.title,
    this.meta,
    this.leading,
    this.leadingColor,
    this.trailing,
    this.trailingWidget,
    this.done = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (EditorialMode.active) {
      return EditorialEntry(
        id: id,
        title: title,
        meta: meta,
        leading: leading,
        leadingColor: leadingColor,
        trailing: trailing,
        trailingWidget: trailingWidget,
        done: done,
        onTap: onTap,
      );
    }
    final c = CardInk.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          if (leading != null)
            Container(
              width: 38,
              height: 38,
              margin: const EdgeInsets.only(right: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.track.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(11)),
              child: Text(leading!, style: TextStyle(fontSize: 18, color: leadingColor ?? c.mark, fontWeight: FontWeight.w700)),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: c.body.copyWith(fontWeight: FontWeight.w600, color: done ? c.muted : c.ink)),
                if (meta != null && meta!.isNotEmpty) ...[const SizedBox(height: 2), Text(meta!, style: c.meta)],
              ],
            ),
          ),
          if (trailingWidget != null)
            trailingWidget!
          else if (onTap != null)
            Padding(padding: const EdgeInsets.only(left: 8), child: Icon(LucideIcons.chevronRight, size: 18, color: c.muted)),
        ],
      ),
    );
    if (onTap == null) return row;
    return Pressable(pressedScale: 0.98, hoverLift: 0, onTap: onTap, child: row);
  }
}

/// Something to tap: an underlined word, or a filled button ([primary]) or a link on a card.
class DualAction extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool muted;
  final bool primary;

  const DualAction({super.key, required this.label, this.onTap, this.muted = false, this.primary = false});

  @override
  Widget build(BuildContext context) {
    if (EditorialMode.active) return EditorialAction(label: label, onTap: onTap, muted: muted);
    final text = label.replaceAll('→', '').trim();
    final Widget button = primary ? CardAction(label: text, onTap: onTap ?? () {}) : CardLink(label: text, onTap: onTap ?? () {});
    if (onTap != null) return button;
    return IgnorePointer(child: Opacity(opacity: 0.4, child: button));
  }
}

/// What a list shows when it is empty.
class DualEmpty extends StatelessWidget {
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const DualEmpty({super.key, required this.title, required this.message, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    if (EditorialMode.active) return EditorialEmpty(title: title, message: message, actionLabel: actionLabel, onAction: onAction);
    final c = CardInk.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: c.title),
          const SizedBox(height: 4),
          Text(message, style: c.meta),
          if (actionLabel != null && onAction != null) ...[const SizedBox(height: 12), CardAction(label: actionLabel!, icon: LucideIcons.plus, onTap: onAction!)],
        ],
      ),
    );
  }
}
