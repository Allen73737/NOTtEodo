import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/editorial/editorial_kit.dart';
import '../../../core/services/data_portability_service.dart';
import '../../../core/services/expense_intelligence_service.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/utils/date_labels.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/entry_editor.dart';
import '../../../core/widgets/sending_animation_overlay.dart';
import 'bill_splitter_sheet.dart';
import 'budget_envelopes_widget.dart';
import 'expense_analytics_pods.dart';
import 'paper_receipt_sheet.dart';

/// Spending as a monthly statement: the month's total against the budget, where it
/// went by category, then every expense by day. Step between months, import a bank
/// CSV, mark rent and subscriptions as monthly.
class ExpensesEditorialView extends ConsumerStatefulWidget {
  const ExpensesEditorialView({super.key});

  @override
  ConsumerState<ExpensesEditorialView> createState() => _ExpensesEditorialViewState();
}

class _ExpensesEditorialViewState extends ConsumerState<ExpensesEditorialView> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String _query = '';
  String? _category;
  bool _receiptsOnly = false;

  ExpensesNotifier get _expenses => ref.read(expensesProvider.notifier);

  Future<void> _importCsv() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt']);
      if (!mounted || files.isEmpty) return;
      final text = utf8.decode(await files.first.xFile.readAsBytes(), allowMalformed: true);
      final rows = DataPortabilityService.expensesFromCsv(text);
      if (rows.isEmpty) {
        AppToastEngine().notify(
          title: 'Nothing imported',
          message: 'The file needs a header row with a description and an amount (or debit) column.',
          type: ToastType.alert,
        );
        return;
      }
      if (!mounted) return;
      final added = await showOpticalScanCeremony<int>(
        context,
        title: 'Reading Statement',
        subtitle: 'Importing rows from ${files.first.name}',
        task: () async => _expenses.importExpenses(rows),
      );
      AppToastEngine().notify(
        title: 'Imported $added ${added == 1 ? 'expense' : 'expenses'}',
        message: added < rows.length ? '${rows.length - added} were already here.' : 'From ${files.first.name}.',
        type: ToastType.success,
      );
    } catch (_) {
      AppToastEngine().notify(title: 'Could not read that file', message: 'Try exporting it again as CSV.', type: ToastType.alert);
    }
  }

  Future<void> _exportCsv() async {
    final all = ref.read(expensesProvider).expenses;
    final csv = StringBuffer()..writeln('Date,Title,Category,Amount,Recurring,Note');
    for (final e in all) {
      csv.writeln('"${DateLabels.long(e.spentAt)}","${e.title.replaceAll('"', '""')}","${e.category}",${e.amount.toStringAsFixed(2)},${e.recurring},"${e.note.replaceAll('"', '""')}"');
    }
    await runWithSendingAnimation(
      context,
      title: 'CSV Ready',
      subtitle: 'Exported bank-compatible ledger',
      action: () async {
        await Clipboard.setData(ClipboardData(text: csv.toString()));
      },
    );
    AppToastEngine().notify(
      title: 'CSV Copied',
      message: 'Bank-compatible ledger copied to clipboard.',
      type: ToastType.success,
    );
  }

  Future<void> _setBudget(String symbol) async {
    final current = ref.read(appSettingsProvider).monthlyBudget;
    final raw = await showEditorialPrompt(
      context,
      title: 'Monthly budget',
      hint: '${symbol}0 to remove',
      initial: current == null ? '' : current.toStringAsFixed(0),
      keyboard: const TextInputType.numberWithOptions(decimal: true),
    );
    if (raw == null) return;
    ref.read(appSettingsProvider.notifier).setMonthlyBudget(double.tryParse(raw.replaceAll(',', '')));
  }

  Future<void> _addSettlement() async {
    final who = await showEditorialPrompt(context, title: 'Who owes?', hint: 'e.g. Alex');
    if (who == null || who.isEmpty || !mounted) return;
    final to = await showEditorialPrompt(context, title: 'Owes whom?', initial: 'You');
    if (to == null || to.isEmpty || !mounted) return;
    final amount = await showEditorialPrompt(context, title: 'How much?', keyboard: const TextInputType.numberWithOptions(decimal: true));
    if (amount == null || (double.tryParse(amount.replaceAll(',', '')) ?? 0) <= 0) return;
    _expenses.addSettlement(from: who, to: to, amount: amount.replaceAll(',', ''));
  }

  void _menu(ExpenseItem e, String Function(double) money) {
    final existingBill = e.splitBillId == null
        ? null
        : ref.read(splitBillsProvider).where((b) => b.id == e.splitBillId).firstOrNull;
    showEditorialMenu(context, title: e.title, subtitle: '${money(e.amount)}  ·  ${e.category}  ·  ${DateLabels.long(e.spentAt)}', items: [
      EditorialMenuItem('Edit', () => openEntryEditor(context, EntryKind.expense, editing: e, startEditing: true)),
      EditorialMenuItem('Split / Scan this bill', () => showBillSplitterSheet(context, ref, existingBill: existingBill, fromExpense: existingBill == null ? e : null)),
      EditorialMenuItem('Paper receipt', () {
        final bill = existingBill ??
            SplitBillRecord(
              id: 'ed_${e.id}',
              title: e.title,
              paidBy: 'You',
              splitMode: 'equal',
              billDate: e.spentAt,
              subtotal: e.amount,
              items: e.lineItems.isNotEmpty ? e.lineItems : [BillLineItem(id: '1', title: e.title, amount: e.amount)],
              shares: [SplitParticipantShare(name: 'You', amount: e.amount, settled: true)],
              receiptPath: e.receiptPath ?? '',
              note: e.note,
            );
        final uiPrefs = UiPrefs.of(ref.read(appSettingsProvider));
        showPaperReceiptDialog(
          context,
          bill: bill,
          currencySymbol: ref.read(appSettingsProvider).currencySymbol,
          upiId: uiPrefs.upiId,
          payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : ref.read(appSettingsProvider).displayName,
        );
      }),
      EditorialMenuItem(e.recurring ? 'Stop repeating monthly' : 'Repeat every month', () {
        _expenses.setRecurring(e.id, !e.recurring);
        if (!e.recurring) _expenses.rollRecurring();
      }),
      EditorialMenuItem('Show only ${e.category}', () => setState(() => _category = e.category)),
      EditorialMenuItem('Delete', () => _expenses.deleteExpense(e.id), destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ed = Ed.of(context);
    final settings = ref.watch(appSettingsProvider);
    final all = ref.watch(expensesProvider).expenses;
    final settlements = ref.watch(expensesProvider).settlements;
    final symbol = settings.currencySymbol;
    final fmt = NumberFormat.decimalPatternDigits(decimalDigits: 0);
    // Whole amounts stay short; a split share like 33.33 keeps its cents.
    String money(double v) => v == v.roundToDouble() ? '$symbol${fmt.format(v)}' : formatMoney(v, symbol, decimals: 2);

    final inMonth = all.where((e) => e.spentAt.year == _month.year && e.spentAt.month == _month.month).toList();
    final total = inMonth.fold(0.0, (s, e) => s + e.amount);
    final byCategory = <String, double>{};
    for (final e in inMonth) {
      byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
    }
    final categories = byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final now = DateTime.now();
    final isCurrent = _month.year == now.year && _month.month == now.month;
    final budget = settings.monthlyBudget;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final pace = isCurrent && now.day > 0 ? total / now.day * daysInMonth : total;

    final q = _query.toLowerCase();
    final splitBills = ref.watch(splitBillsProvider);
    final uiPrefs = UiPrefs.of(settings);
    final netBalances = NetPersonLedgerCalculator.compute(
      settlements: settlements,
      splitBills: splitBills,
    );
    final shown = inMonth
        .where((e) =>
            (_category == null || e.category == _category) &&
            (!_receiptsOnly || (e.receiptPath != null && e.receiptPath!.isNotEmpty) || e.lineItems.isNotEmpty) &&
            (q.isEmpty ||
                e.title.toLowerCase().contains(q) ||
                e.note.toLowerCase().contains(q) ||
                e.category.toLowerCase().contains(q) ||
                e.lineItems.any((li) => li.title.toLowerCase().contains(q))))
        .toList();
    final byDay = <String, List<ExpenseItem>>{};
    for (final e in shown) {
      byDay.putIfAbsent(DateLabels.relative(e.spentAt, now: now), () => []).add(e);
    }

    String standfirst() {
      if (inMonth.isEmpty) return 'Nothing spent in ${DateFormat('MMMM').format(_month)}.';
      if (budget == null) return '${inMonth.length} expenses. Set a budget to see your pace.';
      final left = budget - total;
      if (left < 0) return '${money(-left)} over the ${money(budget)} budget.';
      if (isCurrent && pace > budget) return '${money(left)} left. At this pace you will spend ${money(pace)}.';
      return '${money(left)} left of ${money(budget)}.';
    }

    return EditorialPage(
      kicker: 'Money',
      title: DateFormat(_month.year == now.year ? 'MMMM' : 'MMMM y').format(_month),
      standfirst: standfirst(),
      actionLabel: 'Add',
      onAction: () => openEntryEditor(context, EntryKind.expense),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  EditorialAction(label: '←  ${DateFormat('MMM').format(DateTime(_month.year, _month.month - 1))}', muted: true, onTap: () {
                    setState(() => _month = DateTime(_month.year, _month.month - 1));
                  }),
                  const Spacer(),
                  if (!isCurrent)
                    EditorialAction(label: '${DateFormat('MMM').format(DateTime(_month.year, _month.month + 1))}  →', muted: true, onTap: () {
                      setState(() => _month = DateTime(_month.year, _month.month + 1));
                    }),
                ],
              ),
              const SizedBox(height: 8),
              EditorialFigure(value: money(total), caption: isCurrent ? 'spent so far this month' : 'spent'),
              if (budget != null && budget > 0) EditorialMeter(fraction: total / budget, over: total > budget),
              const SizedBox(height: 8),
              Wrap(
                spacing: 20,
                children: [
                  EditorialAction(label: budget == null ? 'Set a budget' : 'Budget ${money(budget)}', muted: true, onTap: () => _setBudget(symbol)),
                  EditorialAction(label: 'Import CSV', muted: true, onTap: _importCsv),
                  EditorialAction(label: 'Export CSV', muted: true, onTap: _exportCsv),
                  EditorialAction(label: 'Split & scan bill', muted: true, onTap: () => showBillSplitterSheet(context, ref)),
                  if (inMonth.isNotEmpty)
                    EditorialAction(
                      label: 'Paper statement',
                      muted: true,
                      onTap: () {
                        final monthBill = SplitBillRecord(
                          id: 'stmt_${_month.year}_${_month.month}',
                          title: '${DateFormat('MMMM yyyy').format(_month)} Statement',
                          paidBy: settings.displayName.isNotEmpty ? settings.displayName : 'You',
                          splitMode: 'statement',
                          billDate: DateTime.now(),
                          subtotal: total,
                          items: [
                            for (final e in inMonth)
                              BillLineItem(id: e.id, title: '${e.title} (${e.category})', amount: e.amount),
                          ],
                          shares: [
                            SplitParticipantShare(
                              name: settings.displayName.isNotEmpty ? settings.displayName : 'You',
                              amount: total,
                              settled: true,
                            ),
                          ],
                        );
                        showPaperReceiptDialog(
                          context,
                          bill: monthBill,
                          currencySymbol: symbol,
                          headerLabel: 'MONTHLY EXPENSE STATEMENT',
                          subjectLabel: 'LEDGER',
                          ownerLabel: 'ACCOUNT',
                          showSplitSettlement: false,
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        if (netBalances.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: EditorialSectionLabel('Net by person', count: netBalances.length),
          ),
          SliverList.builder(
            itemCount: netBalances.length,
            itemBuilder: (context, i) {
              final nb = netBalances[i];
              final owesYou = nb.netAmount >= 0;
              return EditorialEntry(
                key: ValueKey('net-${nb.name}'),
                id: 'net-${nb.name}',
                title: owesYou ? '${nb.name} owes you' : 'You owe ${nb.name}',
                meta: '${nb.totalOpenItems} open · tap to remind, swipe to settle all',
                trailing: money(nb.netAmount.abs()),
                leading: owesYou ? '+' : '−',
                leadingColor: owesYou ? ed.accent : ed.faint,
                onTap: () async {
                  final msg = SplitShareFormatter.buildNetReminderMessage(
                    personName: nb.name,
                    netOwedToYou: owesYou ? nb.netAmount : -nb.netAmount,
                    symbol: symbol,
                    upiId: uiPrefs.upiId,
                    payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : settings.displayName,
                    references: nb.billTitles,
                  );
                  await runWithSendingAnimation(
                    context,
                    title: 'Reminder Sent',
                    subtitle: 'Dispatching split reminder to ${nb.name}',
                    action: () async {
                      try {
                        await SharePlus.instance.share(ShareParams(text: msg));
                      } catch (_) {
                        await Clipboard.setData(ClipboardData(text: msg));
                        AppToastEngine().notify(title: 'Copied', message: 'Balance reminder copied.');
                      }
                    },
                  );
                },
                onSwipeRight: EditorialSwipe(
                  label: 'Settle all',
                  onSwipe: () {
                    _expenses.settlePersonSettlements(nb.name);
                    ref.read(splitBillsProvider.notifier).settlePersonAcrossBills(nb.name);
                    showVaultCoinCeremony(
                      context,
                      title: 'Settled with ${nb.name}',
                      amountText: money(nb.netAmount.abs()),
                      badge: 'SETTLED · CLEARED',
                      subtitle: 'All open balances reconciled',
                    );
                  },
                ),
              );
            },
          ),
        ],
        if (settlements.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: EditorialSectionLabel('Owed and owing', count: settlements.where((s) => !s.settled).length, actionLabel: 'Add', onAction: _addSettlement),
          ),
          SliverList.builder(
            itemCount: settlements.length,
            itemBuilder: (context, i) {
              final st = settlements[i];
              void toggleSt() {
                final settlingNow = !st.settled;
                _expenses.toggleSettlement(st.id);
                if (settlingNow) {
                  showVaultCoinCeremony(
                    context,
                    title: '${st.from} → ${st.to}',
                    amountText: st.display(symbol),
                    badge: 'SETTLED',
                    subtitle: 'Debt marked cleared',
                  );
                }
              }

              return EditorialEntry(
                key: ValueKey(st.id),
                id: st.id,
                title: '${st.from} owes ${st.to == 'You' ? 'you' : st.to}',
                trailing: st.display(symbol),
                leading: st.settled ? '●' : '○',
                leadingColor: st.settled ? ed.faint : ed.accent,
                done: st.settled,
                meta: st.settled ? 'Settled' : null,
                onLeadingTap: toggleSt,
                onTap: toggleSt,
                onSwipeRight: EditorialSwipe(label: st.settled ? 'Reopen' : 'Settled', onSwipe: toggleSt),
                onSwipeLeft: EditorialSwipe(label: 'Delete', removes: true, onSwipe: () => _expenses.deleteSettlement(st.id)),
              );
            },
          ),
        ] else
          SliverToBoxAdapter(child: EditorialAction(label: 'Track who owes whom', muted: true, onTap: _addSettlement)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: BudgetEnvelopesWidget(
              currencySymbol: symbol,
              activeMonth: _month,
              onTapEnvelope: (cat) => setState(() => _category = _category == cat ? null : cat),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SavingsGoalsPod(currencySymbol: symbol),
          ),
        ),
        if (ref.watch(splitBillsProvider).isNotEmpty) ...[
          SliverToBoxAdapter(
            child: EditorialSectionLabel(
              'Split bills & paper receipts',
              count: ref.watch(splitBillsProvider).length,
              actionLabel: 'Scan / Split',
              onAction: () => showBillSplitterSheet(context, ref),
            ),
          ),
          SliverList.builder(
            itemCount: ref.watch(splitBillsProvider).length,
            itemBuilder: (context, i) {
              final b = ref.watch(splitBillsProvider)[i];
              return EditorialEntry(
                key: ValueKey('sb-${b.id}'),
                id: b.id,
                title: b.title,
                meta: '${DateLabels.long(b.billDate)} · ${b.items.length} items · tap for paper bill, double-tap to scan/update',
                trailing: money(b.grandTotal),
                onTap: () => showPaperReceiptDialog(
                  context,
                  bill: b,
                  currencySymbol: symbol,
                  upiId: uiPrefs.upiId,
                  payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : settings.displayName,
                ),
                onDoubleTap: () => showBillSplitterSheet(context, ref, existingBill: b),
                onSwipeLeft: EditorialSwipe(
                  label: 'Delete',
                  removes: true,
                  onSwipe: () => ref.read(splitBillsProvider.notifier).deleteBill(b.id),
                ),
              );
            },
          ),
        ],
        if (categories.isNotEmpty) ...[
          const SliverToBoxAdapter(child: EditorialSectionLabel('Where it went')),
          SliverList.builder(
            itemCount: categories.length,
            itemBuilder: (context, i) {
              final c = categories[i];
              final share = total == 0 ? 0.0 : c.value / total;
              final selected = _category == c.key;
              return EditorialEntry(
                key: ValueKey('cat-${c.key}'),
                id: 'cat-${c.key}',
                title: c.key,
                meta: '${(share * 100).round()}%',
                trailing: money(c.value),
                leading: selected ? '●' : null,
                leadingColor: ed.accent,
                onTap: () => setState(() => _category = selected ? null : c.key),
                below: EditorialMeter(fraction: share),
              );
            },
          ),
        ],
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EditorialSectionLabel(
                _category == null ? 'Every expense' : _category!,
                count: shown.length,
                actionLabel: _category != null
                    ? 'Show all'
                    : (_receiptsOnly ? 'All items' : 'Receipts only'),
                onAction: () => setState(() {
                  if (_category != null) {
                    _category = null;
                  } else {
                    _receiptsOnly = !_receiptsOnly;
                  }
                }),
              ),
              if (inMonth.isNotEmpty) EditorialSearch(hint: 'Search this month', onChanged: (v) => setState(() => _query = v)),
            ],
          ),
        ),
        if (all.isEmpty)
          SliverToBoxAdapter(
            child: EditorialEmpty(
              title: 'No spending yet.',
              message: 'Add an expense, or type "coffee 4 today" in quick capture. You can also import a CSV from your bank.',
              actionLabel: 'Add an expense  →',
              onAction: () => openEntryEditor(context, EntryKind.expense),
            ),
          ),
        if (all.isNotEmpty && shown.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                inMonth.isEmpty ? 'Nothing recorded in ${DateFormat('MMMM').format(_month)}.' : 'Nothing matches.',
                style: ed.meta,
              ),
            ),
          ),
        for (final day in byDay.entries) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(
                children: [
                  Expanded(child: Text(day.key, style: ed.meta.copyWith(fontWeight: FontWeight.w600))),
                  Text(money(day.value.fold(0.0, (s, e) => s + e.amount)), style: ed.meta),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: day.value.length,
            itemBuilder: (context, i) {
              final e = day.value[i];
              return EditorialEntry(
                key: ValueKey(e.id),
                id: e.id,
                title: e.title,
                meta: [
                  e.category,
                  if (e.recurring) 'monthly',
                  if (e.originalCurrency != null && e.originalAmount != null)
                    '${CurrencyFxHelper.byCode(e.originalCurrency!).symbol}${e.originalAmount!.toStringAsFixed(e.originalAmount! == e.originalAmount!.roundToDouble() ? 0 : 2)}',
                  if (e.tripId != null && e.tripId!.isNotEmpty)
                    ...ref.read(travelProvider).where((t) => t.id == e.tripId).map((t) => t.destination),
                  if (e.receiptPath != null) 'receipt',
                  if (e.note.isNotEmpty) e.note,
                ].join('  ·  '),
                trailing: money(e.amount),
                onTap: () => openEntryEditor(context, EntryKind.expense, editing: e),
                onDoubleTap: () => openEntryEditor(context, EntryKind.expense, editing: e, startEditing: true),
                onLongPress: () => _menu(e, money),
                onSwipeLeft: EditorialSwipe(label: 'Delete', removes: true, onSwipe: () => _expenses.deleteExpense(e.id)),
              );
            },
          ),
        ],
      ],
    );
  }
}
