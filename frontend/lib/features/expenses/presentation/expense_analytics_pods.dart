import 'dart:math' as math;
import '../../../core/editorial/editorial_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/bento_pod.dart';

class CategoryBreakdownPod extends StatelessWidget {
  final List<ExpenseItem> expenses;
  final String currencySymbol;
  final String selectedCategory;
  final ValueChanged<String> onSelectCategory;
  final Color Function(String category, bool isDark) colorForCategory;

  const CategoryBreakdownPod({
    super.key,
    required this.expenses,
    required this.currencySymbol,
    required this.selectedCategory,
    required this.onSelectCategory,
    required this.colorForCategory,
  });

  String _money(double v) =>
      formatMoney(v, currencySymbol, decimals: v == v.roundToDouble() ? 0 : 2);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141417);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

    final byCat = <String, double>{};
    final countByCat = <String, int>{};
    double total = 0;
    for (final e in expenses) {
      byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
      countByCat[e.category] = (countByCat[e.category] ?? 0) + 1;
      total += e.amount;
    }
    final ranked = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return BentoPod(
      style: PodTextureStyle.glass,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.pieChart, size: 16, color: terracotta),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'CATEGORY ALLOCATION',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: terracotta,
                  ),
                ),
              ),
              if (selectedCategory != 'All') ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => onSelectCategory('All'),
                  child: Text(
                    'Reset filter',
                    style: GoogleFonts.dmSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: terracotta,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          if (ranked.isEmpty || total <= 0)
            Text(
              'Record expenses or import a CSV to unlock interactive category rings.',
              style: GoogleFonts.dmSans(fontSize: 12.5, color: muted),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 108,
                  height: 108,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 680),
                    curve: Curves.easeOutCubic,
                    builder: (_, sweepProgress, child) => CustomPaint(
                      painter: _DonutChartPainter(
                        sweepFactor: sweepProgress,
                        slices: [
                          for (final entry in ranked)
                            _DonutSlice(
                              value: entry.value,
                              color: colorForCategory(entry.key, isDark),
                            ),
                        ],
                        trackColor: isDark ? const Color(0xFF222229) : const Color(0xFFE6E6EC),
                      ),
                      child: child,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${ranked.length}',
                            style: GoogleFonts.bodoniModa(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                          Text(
                            ranked.length == 1 ? 'group' : 'groups',
                            style: GoogleFonts.dmSans(fontSize: 10.5, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: ranked.take(5).map((entry) {
                      final pct = (entry.value / total * 100).clamp(0.0, 100.0);
                      final color = colorForCategory(entry.key, isDark);
                      final isSelected = selectedCategory.toLowerCase() == entry.key.toLowerCase();
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelectCategory(isSelected ? 'All' : entry.key),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${entry.key} (${countByCat[entry.key]})',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.dmSans(
                                        fontSize: 12,
                                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                        color: isSelected ? terracotta : ink,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${pct.toStringAsFixed(0)}% · ${_money(entry.value)}',
                                    style: GoogleFonts.dmSans(
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0.0, end: (pct / 100).clamp(0.0, 1.0)),
                                  duration: const Duration(milliseconds: 520),
                                  curve: Curves.easeOutCubic,
                                  builder: (_, val, __) => LinearProgressIndicator(
                                    value: val,
                                    minHeight: 4,
                                    backgroundColor: isDark
                                        ? const Color(0xFF23232A)
                                        : const Color(0xFFE6E6EC),
                                    valueColor: AlwaysStoppedAnimation<Color>(color),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DonutSlice {
  final double value;
  final Color color;
  const _DonutSlice({required this.value, required this.color});
}

class _DonutChartPainter extends CustomPainter {
  final List<_DonutSlice> slices;
  final Color trackColor;
  final double sweepFactor;
  const _DonutChartPainter({
    required this.slices,
    required this.trackColor,
    this.sweepFactor = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold<double>(0, (s, x) => s + x.value);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;
    const strokeWidth = 14.0;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    if (total <= 0) return;
    double start = -math.pi / 2;
    const gap = 0.04;
    for (final s in slices) {
      final sweep = (s.value / total) * (2 * math.pi) * sweepFactor;
      if (sweep <= 0) continue;
      final drawSweep = slices.length > 1 ? math.max(0.02, sweep - gap) : sweep;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..color = s.color;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        drawSweep,
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter old) =>
      old.slices != slices ||
      old.trackColor != trackColor ||
      old.sweepFactor != sweepFactor;
}

class PaymentAndPulsePod extends StatelessWidget {
  final List<ExpenseItem> expenses;
  final String currencySymbol;

  const PaymentAndPulsePod({
    super.key,
    required this.expenses,
    required this.currencySymbol,
  });

  String _money(double v) =>
      formatMoney(v, currencySymbol, decimals: v == v.roundToDouble() ? 0 : 2);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141417);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final chipBg = isDark ? const Color(0xFF131318) : const Color(0xFFF5F5F8);
    final border = isDark ? const Color(0xFF25252E) : const Color(0xFFE4E4EA);
    final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

    if (expenses.isEmpty) return const SizedBox.shrink();

    final byMethod = <String, double>{};
    final byDay = <String, double>{};
    double weekdayTotal = 0;
    double weekendTotal = 0;
    for (final e in expenses) {
      final m = e.paymentMethod.isEmpty ? 'Card' : e.paymentMethod;
      byMethod[m] = (byMethod[m] ?? 0) + e.amount;
      final dk = DateFormat('d MMM').format(e.spentAt);
      byDay[dk] = (byDay[dk] ?? 0) + e.amount;
      if (e.spentAt.weekday >= 6) {
        weekendTotal += e.amount;
      } else {
        weekdayTotal += e.amount;
      }
    }

    final avgTicket = expenses.fold<double>(0, (s, e) => s + e.amount) / expenses.length;
    final topDay = byDay.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final methodEntries = byMethod.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return BentoPod(
      style: PodTextureStyle.glass,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.activity, size: 16, color: terracotta),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'CASHFLOW INTELLIGENCE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: terracotta,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _PulseStatTile(
                  label: 'Avg Transaction',
                  value: _money(avgTicket),
                  ink: ink,
                  muted: muted,
                  bg: chipBg,
                  border: border,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PulseStatTile(
                  label: 'Peak Spend Day',
                  value: '${topDay.key} · ${_money(topDay.value)}',
                  ink: ink,
                  muted: muted,
                  bg: chipBg,
                  border: border,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _PulseStatTile(
                  label: 'Weekday Spend',
                  value: _money(weekdayTotal),
                  ink: ink,
                  muted: muted,
                  bg: chipBg,
                  border: border,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PulseStatTile(
                  label: 'Weekend Spend',
                  value: _money(weekendTotal),
                  ink: ink,
                  muted: muted,
                  bg: chipBg,
                  border: border,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'By Payment Method',
            style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: muted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: methodEntries.map((entry) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Text(
                  '${entry.key}: ${_money(entry.value)}',
                  style: GoogleFonts.dmSans(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _PulseStatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color ink;
  final Color muted;
  final Color bg;
  final Color border;

  const _PulseStatTile({
    required this.label,
    required this.value,
    required this.ink,
    required this.muted,
    required this.bg,
    required this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.dmSans(fontSize: 10.5, color: muted)),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(
              fontFeatures: const [FontFeature.tabularFigures()],
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}

class SavingsGoalsPod extends ConsumerWidget {
  final String currencySymbol;

  const SavingsGoalsPod({super.key, required this.currencySymbol});

  String _money(double v) =>
      formatMoney(v, currencySymbol, decimals: v == v.roundToDouble() ? 0 : 2);

  Future<void> _showAddGoalDialog(BuildContext context, WidgetRef ref) async {
    final titleCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    final initialCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('New Savings Goal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Goal name',
                hintText: 'e.g. Emergency Fund, Kyoto Trip',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: targetCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Target amount ($currencySymbol)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: initialCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Already saved (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final title = titleCtrl.text.trim();
              final target = double.tryParse(targetCtrl.text.trim().replaceAll(',', '')) ?? 0;
              final initial = double.tryParse(initialCtrl.text.trim().replaceAll(',', '')) ?? 0;
              if (title.isNotEmpty && target > 0) {
                ref.read(savingsGoalsProvider.notifier).addGoal(
                      title: title,
                      target: target,
                      initialSaved: initial,
                    );
                Navigator.pop(ctx);
              }
            },
            child: const Text('Create Goal'),
          ),
        ],
      ),
    );
    titleCtrl.dispose();
    targetCtrl.dispose();
    initialCtrl.dispose();
  }

  Future<void> _showContributeDialog(
      BuildContext context, WidgetRef ref, SavingsGoalItem goal) async {
    final amtCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add to ${goal.title}'),
        content: TextField(
          controller: amtCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            prefixText: '$currencySymbol ',
            labelText: 'Contribution amount',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final val = double.tryParse(amtCtrl.text.trim().replaceAll(',', '')) ?? 0;
              if (val > 0) {
                ref.read(savingsGoalsProvider.notifier).contribute(goal.id, val);
                final goalHit = (goal.saved + val) >= goal.target;
                Navigator.pop(ctx);
                // With craft animations on, a deposit fills the coin jar instead.
                if (goalHit || !EditorialMode.craftFlourishes) {
                  await showVaultCoinCeremony(
                    context,
                    title: goal.title,
                    amountText: '+${_money(val)}',
                    badge: goalHit ? 'GOAL COMPLETE' : 'SAVED',
                    subtitle: goalHit
                        ? 'Target reached! Full reserve funded.'
                        : 'Added ${_money(val)} toward ${_money(goal.target)}.',
                  );
                }
              }
            },
            child: const Text('Deposit'),
          ),
        ],
      ),
    );
    amtCtrl.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141417);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final cardBg = isDark ? const Color(0xFF121216) : const Color(0xFFF7F7FA);
    final border = isDark ? const Color(0xFF25252E) : const Color(0xFFE4E4EA);
    final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

    final goals = ref.watch(savingsGoalsProvider);

    return BentoPod(
      style: PodTextureStyle.glass,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.piggyBank, size: 16, color: terracotta),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'SAVINGS GOALS & RESERVES',
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: terracotta,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _showAddGoalDialog(context, ref),
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('New Goal'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (goals.isEmpty)
            Text(
              'Set sinking funds for travel, emergency reserves, or upgrades and track your progress.',
              style: GoogleFonts.dmSans(fontSize: 12.5, color: muted),
            )
          else
            Column(
              children: goals.map((g) {
                final done = g.saved >= g.target;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              g.title,
                              style: GoogleFonts.dmSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: ink,
                              ),
                            ),
                          ),
                          Text(
                            '${_money(g.saved)} / ${_money(g.target)}',
                            style: GoogleFonts.dmSans(
                              fontFeatures: const [FontFeature.tabularFigures()],
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: done ? ink : terracotta,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Contribute',
                            icon: Icon(LucideIcons.plusCircle, size: 17, color: terracotta),
                            onPressed: () => _showContributeDialog(context, ref, g),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Remove',
                            icon: Icon(LucideIcons.trash2, size: 15, color: muted),
                            onPressed: () => ref.read(savingsGoalsProvider.notifier).deleteGoal(g.id),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: g.progress),
                          duration: const Duration(milliseconds: 520),
                          curve: Curves.easeOutCubic,
                          builder: (_, val, __) => LinearProgressIndicator(
                            value: val,
                            minHeight: 5,
                            backgroundColor: muted.withValues(alpha: 0.16),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              done ? ink : terracotta,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}
