import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/expense_intelligence_service.dart';
import '../../../core/services/receipt_scanner_service.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/media_source_sheet.dart';
import '../../../core/widgets/sending_animation_overlay.dart';
import 'paper_receipt_sheet.dart';

/// Opens the upgraded interactive Bill Splitter & Scanner modal.
Future<void> showBillSplitterSheet(
  BuildContext context,
  WidgetRef ref, {
  SplitBillRecord? existingBill,
  ExpenseItem? fromExpense,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => BillSplitterSheet(
      existingBill: existingBill,
      fromExpense: fromExpense,
    ),
  );
}

/// Pure, testable share calculator for Equal, Itemized, and Custom bill splits.
class BillSplitCalculator {
  BillSplitCalculator._();

  static List<SplitParticipantShare> computeShares({
    required List<String> participants,
    required String splitMode,
    required List<BillLineItem> items,
    required double manualSubtotal,
    required double tax,
    required double tip,
    required double discount,
    required Map<String, double> customShares,
    Map<String, bool> settledMap = const {},
  }) {
    final cleanParticipants = <String>[
      for (final p in participants)
        if (p.trim().isNotEmpty) p.trim(),
    ];
    if (cleanParticipants.isEmpty) cleanParticipants.add('You');

    final effectiveSubtotal = items.isNotEmpty
        ? items.fold<double>(0, (s, item) => s + item.amount)
        : manualSubtotal;
    final grandTotal =
        (effectiveSubtotal + tax + tip - discount).clamp(0.0, double.infinity);

    final rawTotals = <String, double>{for (final p in cleanParticipants) p: 0.0};

    if (splitMode == 'custom') {
      for (final p in cleanParticipants) {
        rawTotals[p] = (customShares[p] ?? 0).clamp(0.0, double.infinity);
      }
    } else if (splitMode == 'items' && items.isNotEmpty) {
      final personSub = <String, double>{for (final p in cleanParticipants) p: 0.0};
      for (final item in items) {
        final assigned = item.assignedTo
            .where((a) => cleanParticipants.contains(a))
            .toList();
        final targets = assigned.isEmpty ? cleanParticipants : assigned;
        final each = item.amount / targets.length;
        for (final t in targets) {
          personSub[t] = (personSub[t] ?? 0) + each;
        }
      }
      final extras = tax + tip - discount;
      final subSum = personSub.values.fold<double>(0, (a, b) => a + b);
      for (final p in cleanParticipants) {
        final sub = personSub[p] ?? 0;
        final ratio = subSum > 0 ? (sub / subSum) : (1.0 / cleanParticipants.length);
        rawTotals[p] = (sub + extras * ratio).clamp(0.0, double.infinity);
      }
    } else {
      final even = grandTotal / cleanParticipants.length;
      for (final p in cleanParticipants) {
        rawTotals[p] = even;
      }
    }

    // Normalize shares to exact 2-decimal precision without losing a penny in Equal/Items mode.
    final rounded = <String, double>{
      for (final p in cleanParticipants)
        p: ((rawTotals[p] ?? 0) * 100).round() / 100.0,
    };
    if (splitMode != 'custom' && grandTotal > 0 && cleanParticipants.isNotEmpty) {
      final currentSum = rounded.values.fold<double>(0, (a, b) => a + b);
      final delta = ((grandTotal - currentSum) * 100).round() / 100.0;
      if (delta.abs() <= 0.25 && delta != 0) {
        final last = cleanParticipants.last;
        rounded[last] = ((rounded[last]! + delta).clamp(0.0, double.infinity) * 100).round() / 100.0;
      }
    }

    return [
      for (final p in cleanParticipants)
        SplitParticipantShare(
          name: p,
          amount: rounded[p] ?? 0,
          settled: settledMap[p] ?? false,
        ),
    ];
  }
}

class BillSplitterSheet extends ConsumerStatefulWidget {
  final SplitBillRecord? existingBill;
  final ExpenseItem? fromExpense;

  const BillSplitterSheet({
    super.key,
    this.existingBill,
    this.fromExpense,
  });

  @override
  ConsumerState<BillSplitterSheet> createState() => _BillSplitterSheetState();
}

class _BillSplitterSheetState extends ConsumerState<BillSplitterSheet> {
  late String _billId;
  late TextEditingController _titleCtrl;
  late TextEditingController _subtotalCtrl;
  late TextEditingController _taxCtrl;
  late TextEditingController _tipCtrl;
  late TextEditingController _discountCtrl;
  late TextEditingController _friendCtrl;
  final Map<String, TextEditingController> _customCtrls = {};

  late DateTime _billDate;
  String _category = 'Food & Dining';
  String _paidBy = 'You';
  String _splitMode = 'equal'; // 'items' | 'equal' | 'custom'
  int _tipPreset = 0;
  List<String> _participants = ['You', 'Alex'];
  List<BillLineItem> _items = [];
  Map<String, double> _customShares = {};
  Map<String, bool> _settledMap = {};
  String _receiptPath = '';
  String _rawOcrText = '';
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    final b = widget.existingBill;
    final exp = widget.fromExpense;
    _billId = b?.id ?? newId();
    _billDate = b?.billDate ?? exp?.spentAt ?? DateTime.now();
    _titleCtrl = TextEditingController(text: b?.title ?? exp?.title ?? '');
    _category = exp?.category ?? 'Food & Dining';
    _paidBy = b?.paidBy ?? 'You';
    _items = List<BillLineItem>.from(b?.items ?? exp?.lineItems ?? const []);
    _splitMode = b?.splitMode ?? (_items.isNotEmpty ? 'items' : 'equal');
    _participants = List<String>.from(b?.participants ?? const ['You', 'Alex']);
    if (!_participants.contains('You')) _participants.insert(0, 'You');
    _customShares = Map<String, double>.from(b?.customShares ?? const {});
    _settledMap = {
      for (final s in b?.shares ?? const <SplitParticipantShare>[]) s.name: s.settled,
    };
    _receiptPath = b?.receiptPath ?? exp?.receiptPath ?? '';
    _rawOcrText = b?.rawOcrText ?? '';

    final initSub = b?.subtotal ?? (_items.isEmpty ? (exp?.amount ?? 0.0) : 0.0);
    _subtotalCtrl = TextEditingController(
      text: initSub > 0 ? _fmtInput(initSub) : '',
    );
    _taxCtrl = TextEditingController(
      text: (b?.tax ?? 0) > 0 ? _fmtInput(b!.tax) : '',
    );
    _tipCtrl = TextEditingController(
      text: (b?.tip ?? 0) > 0 ? _fmtInput(b!.tip) : '',
    );
    _discountCtrl = TextEditingController(
      text: (b?.discount ?? 0) > 0 ? _fmtInput(b!.discount) : '',
    );
    _friendCtrl = TextEditingController();
    _syncCustomControllers();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtotalCtrl.dispose();
    _taxCtrl.dispose();
    _tipCtrl.dispose();
    _discountCtrl.dispose();
    _friendCtrl.dispose();
    for (final c in _customCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmtInput(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0.0;

  double get _effectiveSubtotal => _items.isNotEmpty
      ? _items.fold<double>(0, (s, item) => s + item.amount)
      : _num(_subtotalCtrl);

  double get _tax => _num(_taxCtrl);
  double get _tip => _num(_tipCtrl);
  double get _discount => _num(_discountCtrl);
  double get _grandTotal => (_effectiveSubtotal + _tax + _tip - _discount).clamp(0.0, double.infinity);

  void _syncCustomControllers() {
    for (final p in _participants) {
      _customCtrls.putIfAbsent(
        p,
        () => TextEditingController(
          text: (_customShares[p] ?? 0) > 0 ? _fmtInput(_customShares[p]!) : '',
        ),
      );
    }
  }

  List<SplitParticipantShare> get _computedShares => BillSplitCalculator.computeShares(
        participants: _participants,
        splitMode: _splitMode,
        items: _items,
        manualSubtotal: _num(_subtotalCtrl),
        tax: _tax,
        tip: _tip,
        discount: _discount,
        customShares: _customShares,
        settledMap: _settledMap,
      );

  SplitBillRecord _buildRecord() {
    final title = _titleCtrl.text.trim().isEmpty ? 'Shared Bill' : _titleCtrl.text.trim();
    final shares = _computedShares;
    final allSettled = shares.isNotEmpty &&
        shares.every((s) => s.name == _paidBy || s.settled);
    return SplitBillRecord(
      id: _billId,
      title: title,
      billDate: _billDate,
      paidBy: _paidBy,
      participants: List<String>.from(_participants),
      splitMode: _splitMode,
      items: List<BillLineItem>.from(_items),
      subtotal: _effectiveSubtotal,
      tax: _tax,
      tip: _tip,
      discount: _discount,
      customShares: Map<String, double>.from(_customShares),
      shares: shares,
      receiptPath: _receiptPath,
      rawOcrText: _rawOcrText,
      settled: allSettled,
    );
  }

  Future<void> _scanReceiptFromPhoto() async {
    final media = await pickImageWithSourceChoice(
      context,
      title: 'Scan Receipt / Update Bill',
      subtitle: 'Take a photo with camera or upload a bill image from device.',
    );
    if (media == null || !mounted) return;

    setState(() => _scanning = true);
    try {
      final scanned = await showOpticalScanCeremony(
        context,
        title: 'Scanning Receipt',
        subtitle: 'Extracting items, taxes & merchant totals',
        imagePath: media.path,
        task: () => ReceiptScannerService().scanImage(
          imagePath: media.path,
          fileName: media.name,
        ),
      );
      if (!mounted) return;
      await _applyScannedReceipt(scanned, imagePath: media.path);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _pasteReceiptTextDialog() async {
    final ctrl = TextEditingController(text: _rawOcrText);
    final raw = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Scan / Paste Bill Text'),
        content: TextField(
          controller: ctrl,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Paste itemized receipt lines, e.g.\nTruffle Fries 420\n2x Latte 560\nTax 49\nTotal 1029',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Parse & Apply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty || !mounted) return;

    setState(() => _scanning = true);
    try {
      final scanned = await ReceiptScannerService().parseReceiptText(raw, imagePath: _receiptPath);
      if (!mounted) return;
      await _applyScannedReceipt(scanned, imagePath: _receiptPath);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _applyScannedReceipt(ScannedReceipt scanned, {String imagePath = ''}) async {
    bool merge = false;
    if (_items.isNotEmpty && scanned.items.isNotEmpty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: const Text('Update Existing Bill?'),
          content: Text(
            'Found ${scanned.items.length} line item(s) on "${scanned.merchant}". Replace the current items or add them to this bill?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dCtx, 'merge'), child: const Text('Append Items')),
            ElevatedButton(onPressed: () => Navigator.pop(dCtx, 'replace'), child: const Text('Replace Bill')),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      merge = choice == 'merge';
    }

    setState(() {
      if (imagePath.isNotEmpty) _receiptPath = imagePath;
      if (scanned.rawText.isNotEmpty) _rawOcrText = scanned.rawText;
      if (!merge && scanned.merchant.isNotEmpty && _titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text = scanned.merchant;
      } else if (!merge && scanned.merchant != 'Scanned Bill' && scanned.merchant.isNotEmpty) {
        _titleCtrl.text = scanned.merchant;
      }
      final rules = UiPrefs.of(ref.read(appSettingsProvider)).merchantRules;
      final merchantLower = scanned.merchant.toLowerCase();
      var resolvedCategory = scanned.category;
      for (final r in rules.entries) {
        if (merchantLower.contains(r.key)) {
          resolvedCategory = r.value;
          break;
        }
      }
      _category = resolvedCategory;
      if (scanned.detectedDate != null) _billDate = scanned.detectedDate!;

      if (scanned.items.isNotEmpty) {
        if (merge) {
          _items = [..._items, ...scanned.items];
        } else {
          _items = List<BillLineItem>.from(scanned.items);
        }
        _splitMode = 'items';
      } else if (scanned.total > 0) {
        _subtotalCtrl.text = _fmtInput(merge ? (_num(_subtotalCtrl) + scanned.total) : scanned.total);
      }

      if (merge) {
        _taxCtrl.text = (_tax + scanned.tax) > 0 ? _fmtInput(_tax + scanned.tax) : '';
        _tipCtrl.text = (_tip + scanned.tip) > 0 ? _fmtInput(_tip + scanned.tip) : '';
        _discountCtrl.text =
            (_discount + scanned.discount) > 0 ? _fmtInput(_discount + scanned.discount) : '';
      } else {
        _taxCtrl.text = scanned.tax > 0 ? _fmtInput(scanned.tax) : '';
        _tipCtrl.text = scanned.tip > 0 ? _fmtInput(scanned.tip) : '';
        _discountCtrl.text = scanned.discount > 0 ? _fmtInput(scanned.discount) : '';
      }
    });

    if (mounted) {
      AppToastEngine().showToast(
        context,
        title: scanned.items.isNotEmpty ? 'Bill Scanned' : 'Receipt Attached',
        message: scanned.items.isNotEmpty
            ? 'Loaded ${scanned.items.length} item(s) from ${scanned.merchant}.'
            : scanned.rawText.isEmpty
                ? 'Attached photo. Add items or enter total, or paste receipt text.'
                : 'Updated bill totals from receipt.',
      );
    }
  }

  Future<void> _showItemEditor({BillLineItem? editing, int? index}) async {
    final nameCtrl = TextEditingController(text: editing?.title ?? '');
    final qtyCtrl = TextEditingController(text: (editing?.quantity ?? 1).toString());
    final amtCtrl = TextEditingController(
      text: editing != null && editing.amount > 0 ? _fmtInput(editing.amount) : '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        scrollable: true,
        title: Text(editing == null ? 'Add Bill Item' : 'Update Item'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Item name',
                hintText: 'e.g. Truffle Pasta, Oat Latte',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 84,
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Qty',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: amtCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Line Price',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dCtx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && mounted) {
      final name = nameCtrl.text.trim();
      final qty = (int.tryParse(qtyCtrl.text.trim()) ?? 1).clamp(1, 99);
      final amt = double.tryParse(amtCtrl.text.trim().replaceAll(',', '')) ?? 0;
      if (name.isNotEmpty && amt > 0) {
        setState(() {
          if (editing != null && index != null) {
            _items[index] = editing.copyWith(title: name, quantity: qty, amount: amt);
          } else {
            _items.add(BillLineItem(
              id: newId(),
              title: name,
              quantity: qty,
              amount: amt,
              assignedTo: List<String>.from(_participants),
            ));
            if (_items.length == 1 && _splitMode == 'equal') {
              _splitMode = 'items';
            }
          }
        });
      }
    }
    nameCtrl.dispose();
    qtyCtrl.dispose();
    amtCtrl.dispose();
  }

  void _addParticipant(String rawName) {
    final parts = rawName
        .split(RegExp(r'[,;\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return;
    setState(() {
      for (final name in parts) {
        if (_participants.any((p) => p.toLowerCase() == name.toLowerCase())) continue;
        _participants.add(name);
      }
      _syncCustomControllers();
    });
    _friendCtrl.clear();
  }

  Future<void> _pickContactFromDevice() async {
    final allow = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Pick from Phone Contacts?'),
        content: const Text(
          'Select one person to add to this split bill. Your contact list is never read or stored in the background.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dCtx, true), child: const Text('Choose Contact')),
        ],
      ),
    );
    if (allow != true || !mounted) return;

    final picked = await DeviceContactsPicker.pickContact();
    if (!mounted) return;
    if (picked == null) {
      AppToastEngine().showToast(
        context,
        title: 'No Contact Selected',
        message: 'Tip: Pick a contact on Android or add names separated by commas (e.g. Sam, Alex).',
      );
      return;
    }
    _addParticipant(picked.name);
    if (picked.phone.isNotEmpty) {
      ref.read(appSettingsProvider.notifier).saveContactPhone(picked.name, picked.phone);
    }
    HapticFeedback.selectionClick();
  }

  void _applySquad(SplitSquad squad) {
    setState(() {
      for (final m in squad.members) {
        if (m.isEmpty || _participants.any((p) => p.toLowerCase() == m.toLowerCase())) continue;
        _participants.add(m);
      }
      _syncCustomControllers();
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _saveCurrentAsSquadDialog() async {
    final others = _participants.where((p) => p != 'You').toList();
    if (others.isEmpty) {
      AppToastEngine().showToast(
        context,
        title: 'Add Friends First',
        message: 'Add at least one friend to save a group preset.',
      );
      return;
    }
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        scrollable: true,
        title: const Text('Save People Group'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Members: ${_participants.join(', ')}', style: GoogleFonts.dmSans(fontSize: 12)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Group Name',
                hintText: 'e.g. Flatmates, Office Lunch, Goa Crew',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Save Group'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final squad = SplitSquad(id: newId(), name: name, members: List<String>.from(_participants));
    ref.read(appSettingsProvider.notifier).upsertSplitSquadData(squad.toJson());
    HapticFeedback.mediumImpact();
    AppToastEngine().showToast(
      context,
      title: 'Group Saved',
      message: '"${squad.name}" (${others.length} friend${others.length == 1 ? '' : 's'}) ready for 1-tap reuse.',
    );
  }

  Future<void> _editUpiHandleDialog() async {
    final prefs = UiPrefs.of(ref.read(appSettingsProvider));
    final upiCtrl = TextEditingController(text: prefs.upiId);
    final nameCtrl = TextEditingController(
      text: prefs.upiPayeeName.isNotEmpty ? prefs.upiPayeeName : ref.read(appSettingsProvider).displayName,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        scrollable: true,
        title: const Text('UPI Payment Handle'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Embeds a scannable UPI QR on Paper Bills and clickable payment links in split reminders.',
              style: GoogleFonts.dmSans(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: upiCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Your UPI ID',
                hintText: 'e.g. yourname@okicici',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Payee Display Name (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dCtx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(appSettingsProvider.notifier).setUpiProfile(
            upiId: upiCtrl.text,
            payeeName: nameCtrl.text,
          );
    }
    upiCtrl.dispose();
    nameCtrl.dispose();
  }

  Future<void> _shareSplitMessage(String symbol, {String? forPerson}) async {
    final bill = _buildRecord();
    final settings = ref.read(appSettingsProvider);
    final prefs = UiPrefs.of(settings);
    final msg = SplitShareFormatter.buildShareMessage(
      bill,
      symbol,
      upiId: prefs.upiId,
      payeeName: prefs.upiPayeeName.isNotEmpty ? prefs.upiPayeeName : settings.displayName,
      forPerson: forPerson,
    );
    await runWithSendingAnimation(
      context,
      title: forPerson != null ? 'Dispatched to $forPerson' : 'Split Dispatched',
      subtitle: 'Preparing ${bill.title} share breakdown',
      action: () async {
        try {
          await SharePlus.instance.share(
            ShareParams(
              text: msg,
              subject: forPerson != null ? 'Your share · ${bill.title}' : 'Split Bill · ${bill.title}',
            ),
          );
        } catch (_) {
          await Clipboard.setData(ClipboardData(text: msg));
          if (mounted) {
            AppToastEngine().showToast(
              context,
              title: 'Split Copied',
              message: forPerson != null
                  ? 'Copied $forPerson\'s share & payment note to clipboard.'
                  : 'Copied split bill breakdown to clipboard.',
            );
          }
        }
      },
    );
  }

  void _toggleItemAssignee(int itemIndex, String person) {
    final item = _items[itemIndex];
    final next = List<String>.from(item.assignedTo);
    if (next.contains(person)) {
      next.remove(person);
    } else {
      next.add(person);
    }
    setState(() {
      _items[itemIndex] = item.copyWith(assignedTo: next);
    });
  }

  void _saveBillRecord({bool toast = true}) {
    final bill = _buildRecord();
    ref.read(splitBillsProvider.notifier).upsertBill(bill);
    if (toast && mounted) {
      HapticFeedback.mediumImpact();
      AppToastEngine().showToast(
        context,
        title: widget.existingBill != null ? 'Bill Updated' : 'Bill Saved',
        message: '"${bill.title}" saved with ${bill.shares.length} participant shares.',
      );
    }
  }

  void _recordMyShare(String symbol) {
    final bill = _buildRecord();
    ref.read(splitBillsProvider.notifier).upsertBill(bill);
    final myShare = bill.shares
        .where((s) => s.name == 'You')
        .fold<double>(0, (sum, s) => sum + s.amount);
    if (myShare <= 0) return;
    HapticFeedback.mediumImpact();
    ref.read(expensesProvider.notifier).addExpense(
          title: '${bill.title} (My Share)',
          amount: myShare,
          category: _category,
          spentAt: bill.billDate,
          note: 'Split ${bill.participants.length} ways (${bill.splitMode})',
          receiptPath: bill.receiptPath.isNotEmpty ? bill.receiptPath : null,
          lineItems: bill.items,
          splitBillId: bill.id,
        );
    if (mounted) {
      Navigator.pop(context);
      AppToastEngine().showToast(
        context,
        title: 'Share Recorded',
        message: '${formatMoney(myShare, symbol, decimals: 2)} added to $_category.',
      );
    }
  }

  void _recordSettlements(String symbol) {
    final bill = _buildRecord();
    ref.read(splitBillsProvider.notifier).upsertBill(bill);
    final notifier = ref.read(expensesProvider.notifier);
    var count = 0;
    for (final s in bill.shares) {
      if (s.name != bill.paidBy && s.amount > 0 && !s.settled) {
        notifier.addSettlement(
          from: s.name,
          to: bill.paidBy,
          amount: s.amount.toStringAsFixed(2),
          splitBillId: bill.id,
        );
        count++;
      }
    }
    if (mounted) {
      Navigator.pop(context);
      AppToastEngine().showToast(
        context,
        title: count > 0 ? 'IOUs Recorded' : 'Nothing to Record',
        message: count > 0
            ? 'Logged $count split balance(s) for "${bill.title}".'
            : 'All participants have a zero balance.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final settings = ref.watch(appSettingsProvider);
    final symbol = settings.currencySymbol;
    final uiPrefs = UiPrefs.of(settings);
    final squads = [for (final m in uiPrefs.rawSplitSquads) SplitSquad.fromJson(m)];
    final splitBills = ref.watch(splitBillsProvider);
    final knownFriends = {
      for (final s in ref.watch(expensesProvider).settlements) ...[s.from, s.to],
      for (final b in splitBills) ...[b.paidBy, ...b.participants],
    }.where((n) => n.isNotEmpty && n != 'You' && !n.startsWith('Friends (')).toList();

    final sheetBg = isDark ? const Color(0xFF09090C) : const Color(0xFFF7F7FA);
    final cardBg = isDark ? const Color(0xFF121216) : Colors.white;
    final border = isDark ? const Color(0xFF25252E) : const Color(0xFFE4E4EA);
    final ink = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141417);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    String money(double v) => formatMoney(v, symbol, decimals: v == v.roundToDouble() ? 0 : 2);
    final shares = _computedShares;
    final customAllocated = shares.fold<double>(0, (s, x) => s + x.amount);
    final customDelta = _grandTotal - customAllocated;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: border),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: Column(
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: border, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 12),

          // Top Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.existingBill != null ? 'EDIT & UPDATE BILL' : 'BILL SPLITTER & SCANNER',
                      style: GoogleFonts.dmSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: terracotta,
                      ),
                    ),
                    Text(
                      widget.existingBill != null ? 'Update Split Bill' : 'Split, Scan & Print Bill',
                      style: GoogleFonts.bodoniModa(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Paper Printable Bill',
                onPressed: _grandTotal > 0
                    ? () {
                        final bill = _buildRecord();
                        showPaperReceiptDialog(
                          context,
                          bill: bill,
                          currencySymbol: symbol,
                          upiId: uiPrefs.upiId,
                          payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : settings.displayName,
                        );
                      }
                    : null,
                icon: Icon(LucideIcons.printer, size: 19, color: terracotta),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(LucideIcons.x, size: 19, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Quick Scanner & Text Bar
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: terracotta,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _scanning ? null : _scanReceiptFromPhoto,
                  icon: Icon(_scanning ? LucideIcons.loader : LucideIcons.scanLine, size: 16),
                  label: Text(
                    _scanning
                        ? 'Scanning Receipt…'
                        : (_items.isNotEmpty || _receiptPath.isNotEmpty ? 'Scan / Update' : 'Scan Bill (Cam/File)'),
                    style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ink,
                  side: BorderSide(color: border),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _scanning ? null : _pasteReceiptTextDialog,
                icon: const Icon(LucideIcons.fileText, size: 15),
                label: Text('Paste Text', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Bill Title & Receipt Thumbnail
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _titleCtrl,
                                onChanged: (_) => setState(() {}),
                                style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.bold, color: ink),
                                decoration: InputDecoration(
                                  labelText: 'Merchant / Bill Name',
                                  hintText: 'e.g. Dinner at Toscano',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            if (_receiptPath.isNotEmpty && !kIsWeb && File(_receiptPath).existsSync()) ...[
                              const SizedBox(width: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  File(_receiptPath),
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              avatar: Icon(LucideIcons.calendar, size: 14, color: terracotta),
                              label: Text(DateFormat('dd MMM yyyy').format(_billDate), style: GoogleFonts.dmSans(fontSize: 12)),
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _billDate,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime.now().add(const Duration(days: 30)),
                                );
                                if (picked != null && mounted) setState(() => _billDate = picked);
                              },
                            ),
                            ...['Food & Dining', 'Travel & Stay', 'Bills', 'Shopping', 'General'].map(
                              (c) => ChoiceChip(
                                label: Text(c, style: GoogleFonts.dmSans(fontSize: 11)),
                                selected: _category == c,
                                onSelected: (_) => setState(() => _category = c),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. Line Items OR Quick Bill Total
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                _items.isEmpty ? 'BILL AMOUNT & CHARGES' : 'ITEMIZED ITEMS (${_items.length})',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                  color: terracotta,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton.icon(
                              onPressed: () => _showItemEditor(),
                              icon: const Icon(LucideIcons.plus, size: 14),
                              label: const Text('Add Item'),
                            ),
                          ],
                        ),
                        if (_items.isEmpty) ...[
                          TextField(
                            controller: _subtotalCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            style: GoogleFonts.dmSans(
                              fontFeatures: const [FontFeature.tabularFigures()],
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                            decoration: InputDecoration(
                              prefixText: '$symbol ',
                              labelText: 'Bill Subtotal',
                              hintText: '0.00',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tip: Tap "Scan Bill" or "Add Item" for itemized per-person splitting & printable breakdown.',
                            style: GoogleFonts.dmSans(fontSize: 11.5, color: muted),
                          ),
                        ] else ...[
                          ...List.generate(_items.length, (i) {
                            final item = _items[i];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1A1A20) : const Color(0xFFF3F3F7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: () => _showItemEditor(editing: item, index: i),
                                          child: Text(
                                            '${item.quantity > 1 ? '${item.quantity}× ' : ''}${item.title}',
                                            style: GoogleFonts.dmSans(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Text(
                                        money(item.amount),
                                        style: GoogleFonts.dmSans(
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                          color: terracotta,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(LucideIcons.trash2, size: 15, color: muted),
                                        onPressed: () => setState(() => _items.removeAt(i)),
                                      ),
                                    ],
                                  ),
                                  if (_splitMode == 'items') ...[
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: _participants.map((p) {
                                        final active = item.assignedTo.isEmpty || item.assignedTo.contains(p);
                                        return FilterChip(
                                          label: Text(p, style: GoogleFonts.dmSans(fontSize: 11)),
                                          selected: active,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (_) => _toggleItemAssignee(i, p),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }),
                        ],
                        const SizedBox(height: 10),
                        // Tax, Tip, Discount
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _taxCtrl,
                                onChanged: (_) => setState(() {}),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  prefixText: '$symbol ',
                                  labelText: 'Tax / GST',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _tipCtrl,
                                onChanged: (_) => setState(() => _tipPreset = -1),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  prefixText: '$symbol ',
                                  labelText: 'Tip / Svc',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _discountCtrl,
                                onChanged: (_) => setState(() {}),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                  prefixText: '-$symbol ',
                                  labelText: 'Discount',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [0, 5, 10, 15, 18].map((pct) {
                            return ChoiceChip(
                              label: Text('Tip $pct%', style: GoogleFonts.dmSans(fontSize: 11)),
                              selected: _tipPreset == pct,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                setState(() {
                                  _tipPreset = pct;
                                  final t = _effectiveSubtotal * (pct / 100.0);
                                  _tipCtrl.text = t > 0 ? _fmtInput(t) : '';
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const Divider(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Grand Total (Sub ${money(_effectiveSubtotal)})',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(fontSize: 12.5, color: muted),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              money(_grandTotal),
                              style: GoogleFonts.dmSans(
                                fontFeatures: const [FontFeature.tabularFigures()],
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: terracotta,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3. People, Payer, and Split Mode
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PEOPLE & SPLIT MODE',
                          style: GoogleFonts.dmSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: terracotta,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _friendCtrl,
                                textCapitalization: TextCapitalization.words,
                                onSubmitted: _addParticipant,
                                decoration: InputDecoration(
                                  hintText: 'Add names (e.g. Sam, Alex)',
                                  isDense: true,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.outlined(
                              tooltip: 'Pick from Phone Contacts',
                              onPressed: _pickContactFromDevice,
                              style: IconButton.styleFrom(
                                side: BorderSide(color: border),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: Icon(LucideIcons.contact, size: 17, color: terracotta),
                            ),
                            const SizedBox(width: 6),
                            ElevatedButton(
                              onPressed: () => _addParticipant(_friendCtrl.text),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: terracotta,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Add'),
                            ),
                          ],
                        ),
                        if (squads.isNotEmpty || _participants.length >= 2) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ...squads.map(
                                (sq) => InputChip(
                                  avatar: Icon(LucideIcons.users, size: 13, color: terracotta),
                                  label: Text('${sq.name} (${sq.members.length})', style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w600)),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _applySquad(sq),
                                  onDeleted: () => ref.read(appSettingsProvider.notifier).deleteSplitSquad(sq.id),
                                ),
                              ),
                              if (_participants.length >= 2)
                                ActionChip(
                                  avatar: Icon(LucideIcons.bookmarkPlus, size: 13, color: terracotta),
                                  label: Text('Save Group', style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.w600, color: terracotta)),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _saveCurrentAsSquadDialog,
                                ),
                            ],
                          ),
                        ],
                        if (knownFriends.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: knownFriends
                                .where((f) => !_participants.contains(f))
                                .take(6)
                                .map((f) => ActionChip(
                                      label: Text('+ $f', style: GoogleFonts.dmSans(fontSize: 11)),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _addParticipant(f),
                                    ))
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: _participants.map((p) {
                            return InputChip(
                              label: Text(p, style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w600)),
                              onDeleted: p == 'You' || _participants.length <= 1
                                  ? null
                                  : () {
                                      setState(() {
                                        _participants.remove(p);
                                        if (_paidBy == p) _paidBy = 'You';
                                      });
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text('Paid by:', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold, color: muted)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: _participants.map((p) {
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ChoiceChip(
                                        label: Text(p, style: GoogleFonts.dmSans(fontSize: 11.5)),
                                        selected: _paidBy == p,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) => setState(() => _paidBy = p),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'equal', label: Text('Equal'), icon: Icon(LucideIcons.equal, size: 14)),
                            ButtonSegment(value: 'items', label: Text('By Items'), icon: Icon(LucideIcons.listChecks, size: 14)),
                            ButtonSegment(value: 'custom', label: Text('Custom'), icon: Icon(LucideIcons.slidersHorizontal, size: 14)),
                          ],
                          selected: {_splitMode},
                          onSelectionChanged: (sel) {
                            setState(() {
                              _splitMode = sel.first;
                              if (_splitMode == 'custom' && _customShares.isEmpty && _grandTotal > 0) {
                                final even = _grandTotal / _participants.length;
                                for (final p in _participants) {
                                  _customShares[p] = even;
                                  _customCtrls[p]?.text = _fmtInput(even);
                                }
                              }
                            });
                          },
                        ),
                        if (_splitMode == 'custom') ...[
                          const SizedBox(height: 10),
                          ..._participants.map((p) {
                            _syncCustomControllers();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 90,
                                    child: Text(p, style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w600, color: ink)),
                                  ),
                                  Expanded(
                                    child: TextField(
                                      controller: _customCtrls[p],
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (v) {
                                        setState(() {
                                          _customShares[p] = double.tryParse(v.replaceAll(',', '')) ?? 0;
                                        });
                                      },
                                      decoration: InputDecoration(
                                        prefixText: '$symbol ',
                                        isDense: true,
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          Text(
                            customDelta.abs() < 0.05
                                ? 'All ${money(_grandTotal)} allocated cleanly'
                                : customDelta > 0
                                    ? '${money(customDelta)} remaining to allocate'
                                    : '${money(-customDelta)} overallocated vs grand total',
                            style: GoogleFonts.dmSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: customDelta.abs() < 0.05 ? ink : terracotta,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 4. Plain-English Who Owes Whom Breakdown + Quick Pay Links
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: terracotta.withValues(alpha: isDark ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: terracotta.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'LIVE SETTLEMENT SUMMARY',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                  color: terracotta,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _editUpiHandleDialog,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                child: Text(
                                  uiPrefs.upiId.isNotEmpty ? 'UPI: ${uiPrefs.upiId}' : '+ Set UPI ID',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: terracotta,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...shares.map((s) {
                          final isPayer = s.name == _paidBy;
                          final subtitle = isPayer
                              ? 'Paid full bill (${money(_grandTotal)})'
                              : 'Owes $_paidBy';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${s.name} · $subtitle',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 13,
                                      fontWeight: isPayer ? FontWeight.bold : FontWeight.w600,
                                      color: ink,
                                    ),
                                  ),
                                ),
                                Text(
                                  money(s.amount),
                                  style: GoogleFonts.dmSans(
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: isPayer ? ink : terracotta,
                                  ),
                                ),
                                if (!isPayer && s.amount > 0) ...[
                                  const SizedBox(width: 4),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Share ${s.name}\'s share',
                                    onPressed: () => _shareSplitMessage(symbol, forPerson: s.name),
                                    icon: Icon(LucideIcons.send, size: 14, color: terracotta),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Footer Actions
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _grandTotal > 0
                    ? () {
                        _saveBillRecord(toast: false);
                        showPaperReceiptDialog(
                          context,
                          bill: _buildRecord(),
                          currencySymbol: symbol,
                          upiId: uiPrefs.upiId,
                          payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : settings.displayName,
                        );
                      }
                    : null,
                icon: const Icon(LucideIcons.printer, size: 15),
                label: const Text('Paper Bill & Print'),
              ),
              OutlinedButton.icon(
                onPressed: _grandTotal > 0 ? () => _shareSplitMessage(symbol) : null,
                icon: const Icon(LucideIcons.share2, size: 15),
                label: const Text('Share Split'),
              ),
              OutlinedButton.icon(
                onPressed: _grandTotal > 0 ? () => _saveBillRecord() : null,
                icon: const Icon(LucideIcons.bookmarkCheck, size: 15),
                label: Text(widget.existingBill != null ? 'Update Bill' : 'Save Bill'),
              ),
              OutlinedButton(
                onPressed: _grandTotal > 0 ? () => _recordMyShare(symbol) : null,
                child: const Text('Log My Share'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: terracotta,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                onPressed: _grandTotal > 0 && _participants.length > 1
                    ? () => _recordSettlements(symbol)
                    : null,
                child: const Text('Log IOUs'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
