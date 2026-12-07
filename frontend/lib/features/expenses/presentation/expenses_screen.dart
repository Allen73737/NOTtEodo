import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/services/ai_financial_service.dart';
import '../../../core/services/data_portability_service.dart';
import '../../../core/services/expense_intelligence_service.dart';
import '../../../core/services/receipt_scanner_service.dart';
import '../../../core/widgets/media_source_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/performance/sanctuary_motion_engine.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/atelier_ceremony_animations.dart';
import '../../../core/widgets/bento_pod.dart';
import '../../../core/widgets/card_kit.dart';
import '../../../core/motion/motion.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entry_editor.dart';
import '../../../core/widgets/sending_animation_overlay.dart';
import '../../../core/ai/ai_widgets.dart';
import '../../../core/ai/spending_insights.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/widgets/expense_pacing_graph_widget.dart';
import 'bill_splitter_sheet.dart';
import 'budget_envelopes_widget.dart';
import 'expense_analytics_pods.dart';
import 'paper_receipt_sheet.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';
import '../../../core/tour/spotlight_tour.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> with SingleTickerProviderStateMixin {
  String _selectedCategory = 'All';
  String _searchQuery = '';
  Timer? _searchDebounceTimer;
  int _selectedSort = 0; // 0: Most Recent, 1: Highest Amount, 2: Lowest Amount
  DateTime _activeMonth = DateTime(DateTime.now().year, DateTime.now().month);
  int _monthSlideDir = 1;
  bool _allTimeMode = false;
  String _paymentFilter = 'All';
  bool _receiptsOnlyFilter = false;
  String? _aiSpendingInsight;
  bool _isLoadingAiInsight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshAiSpendingInsight();
    });
  }

  Future<void> _refreshAiSpendingInsight() async {
    if (_isLoadingAiInsight || !mounted) return;
    setState(() => _isLoadingAiInsight = true);
    final expenses = ref.read(expensesProvider).items;
    final insight = await AiFinancialService().generateSpendingInsights(
      expenses: expenses,
      monthlyBudget: _monthlyBudget ?? 0,
      currencySymbol: _symbol,
    );
    if (mounted) {
      setState(() {
        _aiSpendingInsight = insight;
        _isLoadingAiInsight = false;
      });
    }
  }

  /// The currency the person chose in Settings; every amount is stored in it.
  String get _symbol => ref.read(appSettingsProvider).currencySymbol;
  String _money(double v, {int decimals = 0}) => formatMoney(v, _symbol, decimals: decimals);

  /// The budget set in Settings, or null when none is set.
  double? get _monthlyBudget {
    final b = ref.read(appSettingsProvider).monthlyBudget;
    return b == null || b <= 0 ? null : b;
  }

  static const List<String> _categories = [
    'All',
    'Clothing',
    'Food & Dining',
    'Travel & Stay',
    'Study & Books',
    'General',
  ];

  static const List<String> _sortLabels = [
    'Most Recent',
    'Highest Amount',
    'Lowest Amount',
  ];

  IconData _getCategoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'clothing':
      case 'wardrobe':
        return LucideIcons.shirt;
      case 'food & dining':
      case 'food':
      case 'dining':
        return LucideIcons.utensils;
      case 'travel & stay':
      case 'travel':
        return LucideIcons.plane;
      case 'study & books':
      case 'study':
      case 'books':
        return LucideIcons.bookOpen;
      default:
        return LucideIcons.creditCard;
    }
  }

  Color _getCategoryColor(String category, bool isDark) {
    switch (category.toLowerCase()) {
      case 'clothing':
        return isDark ? const Color(0xFFD0485A) : const Color(0xFF9E3442);
      case 'food & dining':
      case 'food':
        return isDark ? const Color(0xFFB5505E) : const Color(0xFF8E2433);
      case 'travel & stay':
      case 'travel':
        return isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
      case 'study & books':
      case 'study':
        return isDark ? const Color(0xFF7A1F2B) : const Color(0xFF6B1D28);
      default:
        return isDark ? const Color(0xFF9B3B47) : const Color(0xFF71717A);
    }
  }

  void _cycleSort() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedSort = (_selectedSort + 1) % _sortLabels.length;
    });
    AppToastEngine().showToast(
      context,
      title: 'Ledger Sorted',
      message: 'Active sorting: ${_sortLabels[_selectedSort]}',
    );
  }

  void _inspectTransaction(BuildContext context, ExpenseItem item, bool isDark) {
    HapticFeedback.selectionClick();
    final accent = _getCategoryColor(item.category, isDark);
    final titaniumPrimary = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF141417);
    final titaniumSecondary = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: overlayScrim(context),
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF000000) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.7 : 0.15),
                blurRadius: 36,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: edBox(
                    color: borderColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: edBox(
                            color: accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: accent.withValues(alpha: 0.4), width: 1.0),
                          ),
                          child: Icon(_getCategoryIcon(item.category), color: accent, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Transaction record',
                                style: GoogleFonts.dmSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.1,
                                  color: titaniumSecondary,
                                ),
                              ),
                              Text(
                                'Expense Details',
                                style: GoogleFonts.dmSans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: titaniumPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(LucideIcons.x, size: 20, color: titaniumSecondary),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Digital Receipt Card (double-tap to edit directly)
              GestureDetector(
                onDoubleTap: () {
                  Navigator.pop(ctx);
                  openEntryEditor(context, EntryKind.expense, editing: item, startEditing: true);
                },
                child: Container(
                  width: double.infinity,
                  decoration: edBox(
                    color: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor, width: 1.0),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.06),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 7),

                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    item.title,
                                    style: GoogleFonts.dmSans(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      color: titaniumPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  _money(item.amount),
                                  style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], 
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'TX: 0x${item.id.hashCode.toRadixString(16).padLeft(8, '0').toUpperCase()} · DATE: ${item.dateLong}',
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], 
                                fontSize: 11,
                                letterSpacing: 0.8,
                                color: titaniumSecondary,
                              ),
                            ),
                            const Divider(height: 22, thickness: 0.8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                    child: _buildCertField(
                                        'CATEGORY', item.category, isDark, titaniumSecondary, titaniumPrimary)),
                                Expanded(
                                    child: _buildCertField('METHOD', item.paymentMethod, isDark,
                                        titaniumSecondary, titaniumPrimary)),
                                Expanded(
                                    child: _buildCertField(
                                        'STATUS', item.recurring ? 'RECURRING' : 'CLEARED', isDark, titaniumSecondary, const Color(0xFF8E2433),
                                        isAccent: true)),
                              ],
                            ),
                            if (item.lineItems.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                'ITEMIZED LINES (${item.lineItems.length})',
                                style: GoogleFonts.dmSans(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.9,
                                  color: titaniumSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...item.lineItems.take(6).map((li) => Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            li.quantity > 1 ? '${li.quantity}× ${li.title}' : li.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.dmSans(fontSize: 11.5, color: titaniumPrimary),
                                          ),
                                        ),
                                        Text(
                                          _money(li.amount, decimals: 2),
                                          style: GoogleFonts.dmSans(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                            color: titaniumPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                            if (item.originalCurrency != null && item.originalAmount != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Foreign Spend: ${CurrencyFxHelper.byCode(item.originalCurrency!).symbol}${item.originalAmount!.toStringAsFixed(2)} (${item.originalCurrency}) → ${_money(item.amount, decimals: 2)}',
                                style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent),
                              ),
                            ],
                            if (item.tripId != null && item.tripId!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Builder(
                                builder: (_) {
                                  final trip = ref.read(travelProvider).where((t) => t.id == item.tripId).firstOrNull;
                                  if (trip == null) return const SizedBox.shrink();
                                  return Text(
                                    'Trip: ${trip.destination}',
                                    style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.w600, color: titaniumSecondary),
                                  );
                                },
                              ),
                            ],
                            if (item.receiptPath != null && File(item.receiptPath!).existsSync()) ...[
                              const SizedBox(height: 12),
                              GestureDetector(
                                onTap: () => _showReceiptPhotoViewer(context, item.receiptPath!, item.title),
                                child: Stack(
                                  alignment: Alignment.bottomRight,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.file(
                                        File(item.receiptPath!),
                                        height: 110,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.all(6),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.65),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Tap to zoom',
                                        style: GoogleFonts.dmSans(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),

                            // Authenticity Security Stamp & Barcode
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: edBox(
                                color: isDark ? const Color(0xFF000000) : const Color(0xFFEDF2F7),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: borderColor.withValues(alpha: 0.6)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                    children: [
                                      const Icon(LucideIcons.shieldCheck, size: 14, color: Color(0xFF8E2433)),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                        'NOTtEodo verified expense',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.dmSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.1,
                                          color: isDark ? const Color(0xFFD4D4DC) : const Color(0xFF64646E),
                                        ),
                                      ),
                                      ),
                                    ],
                                    ),
                                  ),
                                  const SizedBox(width: 16, height: 16),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 7),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Actions Wrap (Responsive on 360px phones)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Pressable(
                    pressedScale: 0.95,
                    hoverLift: 0,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF9E3442),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        final existing = item.splitBillId == null
                            ? null
                            : ref.read(splitBillsProvider).where((b) => b.id == item.splitBillId).firstOrNull;
                        showBillSplitterSheet(context, ref, existingBill: existing, fromExpense: existing == null ? item : null);
                      },
                      icon: const Icon(LucideIcons.users, size: 15),
                      label: Text(
                        item.splitBillId != null ? 'Update Split' : 'Split Bill',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  Pressable(
                    pressedScale: 0.95,
                    hoverLift: 0,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: titaniumPrimary,
                        side: BorderSide(color: borderColor),
                        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        final existing = item.splitBillId == null
                            ? null
                            : ref.read(splitBillsProvider).where((b) => b.id == item.splitBillId).firstOrNull;
                        final bill = existing ??
                            SplitBillRecord(
                              id: 'exp_${item.id}',
                              title: item.title,
                              paidBy: 'You',
                              splitMode: 'equal',
                              billDate: item.spentAt,
                              subtotal: item.lineItems.isNotEmpty
                                  ? item.lineItems.fold<double>(0, (s, e) => s + e.amount)
                                  : item.amount,
                              tax: item.lineItems.isNotEmpty
                                  ? (item.amount - item.lineItems.fold<double>(0, (s, e) => s + e.amount)).clamp(0.0, double.infinity)
                                  : 0,
                              items: item.lineItems.isNotEmpty
                                  ? item.lineItems
                                  : [BillLineItem(id: '1', title: item.title, amount: item.amount)],
                              shares: [SplitParticipantShare(name: 'You', amount: item.amount, settled: true)],
                              receiptPath: item.receiptPath ?? '',
                              note: item.note,
                            );
                        final uiPrefs = UiPrefs.of(ref.read(appSettingsProvider));
                        final appName = ref.read(appSettingsProvider).displayName;
                        showPaperReceiptDialog(
                          context,
                          bill: bill,
                          currencySymbol: _symbol,
                          upiId: uiPrefs.upiId,
                          payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : appName,
                        );
                      },
                      icon: Icon(LucideIcons.receipt, size: 15, color: accent),
                      label: Text(
                        'Paper Bill',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit expense',
                    style: IconButton.styleFrom(
                      padding: const EdgeInsets.all(12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: borderColor),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      openEntryEditor(context, EntryKind.expense, editing: item, startEditing: true);
                    },
                    icon: Icon(LucideIcons.pencil, size: 16, color: titaniumSecondary),
                  ),
                  IconButton(
                    tooltip: 'Copy Receipt',
                    style: IconButton.styleFrom(
                      padding: const EdgeInsets.all(12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: borderColor),
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(
                        text: 'NOTTEODO EXPENSE RECEIPT\n'
                            'Title: ${item.title}\n'
                            'Category: ${item.category}\n'
                            'Payment: ${item.paymentMethod}\n'
                            'Amount: ${_money(item.amount, decimals: 2)}\n'
                            'Transaction ID: 0x${item.id.hashCode.toRadixString(16).padLeft(8, '0').toUpperCase()}\n'
                            'Date: ${item.dateLong}\n'
                            'Status: Cleared',
                      ));
                      AppToastEngine().showToast(
                        context,
                        title: 'Receipt Copied',
                        message: 'Expense receipt copied to clipboard.',
                      );
                    },
                    icon: Icon(LucideIcons.copy, size: 16, color: titaniumSecondary),
                  ),
                  Pressable(pressedScale: 0.95, hoverLift: 0, child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB5505E),
                      side: const BorderSide(color: Color(0xFFB5505E), width: 1.0),
                      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      ref.read(expensesProvider.notifier).deleteExpense(item.id);
                      Navigator.pop(ctx);
                    },
                    icon: const Icon(LucideIcons.trash2, size: 16),
                    label: Text(
                      'Delete',
                      style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  )),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCertField(String label, String value, bool isDark, Color subColor, Color mainColor,
      {bool isAccent = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.dmSans(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
            color: subColor,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], 
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: mainColor,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _showReceiptPhotoViewer(BuildContext context, String path, String title) {
    showDialog<void>(
      context: context,
      builder: (dCtx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(dCtx),
                  icon: const Icon(LucideIcons.x, color: Colors.white),
                ),
              ],
            ),
            Flexible(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Image.file(
                  File(path),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Image could not be loaded', style: TextStyle(color: Colors.white70)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showNewDisbursementModal(BuildContext context, bool isDark) {
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final homePreset = CurrencyFxHelper.bySymbol(_symbol);
    String entryCurrencyCode = homePreset.code;
    String category = 'Food';
    String paymentMethod = 'UPI';
    bool isRecurring = false;
    bool isScanning = false;
    String? receiptPath;
    String? selectedTripId;
    List<BillLineItem> scannedItems = [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: overlayScrim(context),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final bottomInset = MediaQuery.of(modalContext).viewInsets.bottom;
            final sheetBg = isDark ? const Color(0xFF000000) : Colors.white;
            final textColor = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF141417);
            final subColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
            final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);
            final primaryActionColor = isDark ? const Color(0xFFD0485A) : const Color(0xFF9E3442);

            void executeDisbursement() {
              final rawAmt = double.tryParse(amtCtrl.text.trim().replaceAll(',', '')) ?? 0;
              final title = titleCtrl.text.trim();
              if (title.isNotEmpty && rawAmt > 0) {
                final isFx = entryCurrencyCode != homePreset.code;
                final homeAmt = isFx
                    ? CurrencyFxHelper.convert(
                        amount: rawAmt,
                        fromCode: entryCurrencyCode,
                        toSymbol: _symbol,
                      )
                    : rawAmt;
                ref.read(expensesProvider.notifier).addExpense(
                      title: title,
                      amount: homeAmt,
                      category: category,
                      note: notesCtrl.text.trim(),
                      recurring: isRecurring,
                      paymentMethod: paymentMethod,
                      receiptPath: receiptPath,
                      lineItems: scannedItems,
                      tripId: selectedTripId,
                      originalCurrency: isFx ? entryCurrencyCode : null,
                      originalAmount: isFx ? rawAmt : null,
                    );
                ref.read(appSettingsProvider.notifier).learnMerchantCategory(title, category);

                Navigator.pop(ctx);
                showVaultCoinCeremony(
                  context,
                  title: title,
                  amountText: _money(homeAmt, decimals: homeAmt == homeAmt.roundToDouble() ? 0 : 2),
                  badge: 'VERIFIED · LOGGED',
                  subtitle: '$category · $paymentMethod',
                );
              } else {
                AppToastEngine().showToast(
                  context,
                  title: 'Incomplete Entry',
                  message: 'Please provide both an amount and merchant title.',
                );
              }
            }

            return Container(
                decoration: BoxDecoration(
                  color: sheetBg.withValues(alpha: isDark ? 0.95 : 0.98),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                  border: Border.all(color: borderColor, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.75 : 0.15),
                      blurRadius: 36,
                      offset: const Offset(0, -8),
                    ),
                  ],
                ),
                padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: edBox(
                            color: borderColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Add expense',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.1,
                                    color: primaryActionColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'New Expense Entry',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: textColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(LucideIcons.x, color: subColor, size: 20),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // AI Natural Language Quick Parsing Capsule
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: edBox(
                          color: primaryActionColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: primaryActionColor.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.sparkles, size: 16, color: primaryActionColor),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                style: GoogleFonts.dmSans(fontSize: 12.5, color: textColor),
                                decoration: InputDecoration(
                                  hintText: 'AI Quick Entry: "Dinner 1200" or paste receipt',
                                  hintStyle: GoogleFonts.dmSans(fontSize: 12, color: subColor.withValues(alpha: 0.5)),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                                onSubmitted: (val) async {
                                  if (val.trim().isEmpty) return;
                                  final rules = UiPrefs.of(ref.read(appSettingsProvider)).merchantRules;
                                  final sms = SmsTransactionParser.parse(
                                    val,
                                    fallbackCurrencyCode: homePreset.code,
                                    learnedRules: rules,
                                  );
                                  if (sms.isValid && RegExp(r'debited|upi|vpa|a/c|spent|paid|rs\.?|inr', caseSensitive: false).hasMatch(val)) {
                                    setModalState(() {
                                      amtCtrl.text = sms.amount == sms.amount.roundToDouble()
                                          ? sms.amount.toStringAsFixed(0)
                                          : sms.amount.toStringAsFixed(2);
                                      titleCtrl.text = sms.merchant;
                                      category = sms.category;
                                      paymentMethod = sms.paymentMethod;
                                      entryCurrencyCode = sms.currencyCode;
                                    });
                                    HapticFeedback.mediumImpact();
                                    return;
                                  }
                                  final parsed = await AiFinancialService().parseNaturalLanguageExpense(val);
                                  setModalState(() {
                                    amtCtrl.text = parsed.amount > 0 ? parsed.amount.toStringAsFixed(0) : amtCtrl.text;
                                    titleCtrl.text = parsed.title;
                                    var resolvedCat = parsed.category;
                                    final mLow = parsed.title.toLowerCase();
                                    for (final r in rules.entries) {
                                      if (mLow.contains(r.key)) {
                                        resolvedCat = r.value;
                                        break;
                                      }
                                    }
                                    category = resolvedCat;
                                  });
                                  HapticFeedback.mediumImpact();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Camera / Device Receipt OCR Scanner Button
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: receiptPath != null ? primaryActionColor : borderColor),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                              onPressed: isScanning
                                  ? null
                                  : () async {
                                      final media = await pickImageWithSourceChoice(
                                        modalContext,
                                        title: 'Scan Receipt',
                                        subtitle: 'Take a photo right now or pick a receipt image to auto-fill details',
                                      );
                                      if (media == null || !modalContext.mounted) return;
                                      setModalState(() {
                                        isScanning = true;
                                        receiptPath = media.path;
                                      });
                                      try {
                                        final scanned = await showOpticalScanCeremony(
                                          modalContext,
                                          title: 'Scanning Receipt',
                                          subtitle: 'Reading line items, merchant & totals',
                                          imagePath: media.path,
                                          task: () => ReceiptScannerService().scanImage(
                                            imagePath: media.path,
                                            fileName: media.name,
                                          ),
                                        );
                                        if (!modalContext.mounted) return;
                                        setModalState(() {
                                          isScanning = false;
                                          if (titleCtrl.text.trim().isEmpty || titleCtrl.text == 'Expense') {
                                            titleCtrl.text = scanned.merchant;
                                          }
                                          final bestTotal = scanned.total > 0 ? scanned.total : scanned.subtotal;
                                          if (bestTotal > 0 && (double.tryParse(amtCtrl.text.trim()) ?? 0) == 0) {
                                            amtCtrl.text = bestTotal == bestTotal.roundToDouble()
                                                ? bestTotal.toStringAsFixed(0)
                                                : bestTotal.toStringAsFixed(2);
                                          }
                                          category = scanned.category;
                                          if (scanned.items.isNotEmpty) {
                                            scannedItems = scanned.items;
                                          }
                                        });
                                        if (context.mounted) {
                                          AppToastEngine().showToast(
                                            context,
                                            title: scanned.items.isNotEmpty ? 'Receipt Scanned' : 'Receipt Attached',
                                            message: scanned.items.isNotEmpty
                                                ? '${scanned.items.length} line item(s) read from ${scanned.merchant}.'
                                                : 'Attached "${media.name}".',
                                          );
                                        }
                                      } catch (_) {
                                        if (modalContext.mounted) setModalState(() => isScanning = false);
                                      }
                                    },
                              icon: isScanning
                                  ? SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: primaryActionColor),
                                    )
                                  : Icon(LucideIcons.scanLine, size: 15, color: primaryActionColor),
                              label: Text(
                                isScanning
                                    ? 'Reading receipt…'
                                    : receiptPath != null
                                        ? 'Scanned (${scannedItems.length})'
                                        : 'Scan Receipt',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w600, color: textColor),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: borderColor),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            ),
                            onPressed: () async {
                              final clip = await Clipboard.getData('text/plain');
                              final rawClip = clip?.text?.trim() ?? '';
                              String? sourceText = rawClip;
                              if (sourceText.isEmpty && modalContext.mounted) {
                                final cCtrl = TextEditingController();
                                sourceText = await showDialog<String>(
                                  context: modalContext,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('Paste Bank / UPI SMS'),
                                    content: TextField(
                                      controller: cCtrl,
                                      maxLines: 4,
                                      decoration: const InputDecoration(
                                        hintText: 'e.g. Debited Rs. 450.00 via UPI to Starbucks',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                                      ElevatedButton(onPressed: () => Navigator.pop(dCtx, cCtrl.text.trim()), child: const Text('Parse')),
                                    ],
                                  ),
                                );
                                cCtrl.dispose();
                              }
                              if (sourceText == null || sourceText.isEmpty || !modalContext.mounted) return;
                              final rules = UiPrefs.of(ref.read(appSettingsProvider)).merchantRules;
                              final sms = SmsTransactionParser.parse(
                                sourceText,
                                fallbackCurrencyCode: homePreset.code,
                                learnedRules: rules,
                              );
                              setModalState(() {
                                if (sms.amount > 0) {
                                  amtCtrl.text = sms.amount == sms.amount.roundToDouble()
                                      ? sms.amount.toStringAsFixed(0)
                                      : sms.amount.toStringAsFixed(2);
                                }
                                if (sms.merchant.isNotEmpty) titleCtrl.text = sms.merchant;
                                category = sms.category;
                                paymentMethod = sms.paymentMethod;
                                entryCurrencyCode = sms.currencyCode;
                              });
                              HapticFeedback.mediumImpact();
                            },
                            icon: Icon(LucideIcons.clipboardPaste, size: 14, color: primaryActionColor),
                            label: Text('Paste SMS', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w600, color: textColor)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Amount Input Field + Multi-Currency Switcher
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'AMOUNT (${CurrencyFxHelper.byCode(entryCurrencyCode).symbol})',
                              style: GoogleFonts.dmSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                                color: subColor,
                              ),
                            ),
                          ),
                          DropdownButton<String>(
                            value: entryCurrencyCode,
                            isDense: true,
                            underline: const SizedBox.shrink(),
                            dropdownColor: sheetBg,
                            style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold, color: primaryActionColor),
                            items: CurrencyFxHelper.presets
                                .map((p) => DropdownMenuItem(value: p.code, child: Text('${p.code} ${p.symbol}')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => entryCurrencyCode = v);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: amtCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) {
                          if (entryCurrencyCode != homePreset.code) setModalState(() {});
                        },
                        style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()],
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                        decoration: InputDecoration(
                          prefixIcon: Padding(
                            padding: const EdgeInsets.only(left: 14, right: 8),
                            child: Text(
                              CurrencyFxHelper.byCode(entryCurrencyCode).symbol,
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()],
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: primaryActionColor,
                              ),
                            ),
                          ),
                          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                          hintText: '0.00',
                          hintStyle: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], color: subColor.withValues(alpha: 0.3)),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: primaryActionColor, width: 1.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Quick Preset Chips
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [100, 250, 500, 1000, 2500, 5000].map((preset) {
                          return ActionChip(
                            label: Text(
                              '+$_symbol$preset',
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], 
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            backgroundColor: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF1F5F9),
                            side: BorderSide(color: borderColor),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              final cur = double.tryParse(amtCtrl.text.trim()) ?? 0;
                              amtCtrl.text = (cur + preset).toInt().toString();
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),

                      // Description / Merchant
                      Text(
                        'Description / merchant',
                        style: GoogleFonts.dmSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.1,
                          color: subColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: titleCtrl,
                        style: GoogleFonts.dmSans(fontSize: 14.5, color: textColor),
                        decoration: InputDecoration(
                          hintText: 'e.g. Groceries, Team Lunch, Books...',
                          hintStyle: GoogleFonts.dmSans(color: subColor.withValues(alpha: 0.4)),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: primaryActionColor, width: 1.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Category Selector Pills
                      Text(
                        'Category',
                        style: GoogleFonts.dmSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.1,
                          color: subColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _categories.where((c) => c != 'All').map((c) {
                          final isSelected = category == c;
                          final catColor = _getCategoryColor(c, isDark);

                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setModalState(() {
                                category = c;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: edBox(
                                color: isSelected
                                    ? catColor.withValues(alpha: isDark ? 0.25 : 0.15)
                                    : (isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected ? catColor : borderColor,
                                  width: isSelected ? 1.5 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _getCategoryIcon(c),
                                    size: 14,
                                    color: isSelected ? catColor : subColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    c,
                                    style: GoogleFonts.dmSans(
                                      fontSize: 12,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                      color: isSelected ? (isDark ? Colors.white : AppColors.primary) : subColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),

                      // Payment Method Selector
                      Text(
                        'Payment method',
                        style: GoogleFonts.dmSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.1,
                          color: subColor,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['UPI', 'Card', 'Cash', 'Bank', 'Wallet'].map((m) {
                          final selected = paymentMethod == m;
                          return ChoiceChip(
                            label: Text(
                              m,
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                                color: selected ? primaryActionColor : textColor,
                              ),
                            ),
                            selected: selected,
                            selectedColor: primaryActionColor.withValues(alpha: 0.14),
                            backgroundColor: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                            side: BorderSide(color: selected ? primaryActionColor : borderColor),
                            onSelected: (_) => setModalState(() => paymentMethod = m),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),

                      // Optional Note
                      TextField(
                        controller: notesCtrl,
                        style: GoogleFonts.dmSans(fontSize: 13.5, color: textColor),
                        decoration: InputDecoration(
                          hintText: 'Optional note or reference',
                          hintStyle: GoogleFonts.dmSans(fontSize: 12.5, color: subColor.withValues(alpha: 0.45)),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (ref.read(travelProvider).isNotEmpty) ...[
                        Text(
                          'Link to Trip (optional)',
                          style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.bold, color: subColor),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tr in ref.read(travelProvider))
                              ChoiceChip(
                                label: Text(tr.destination, style: GoogleFonts.dmSans(fontSize: 11.5)),
                                selected: selectedTripId == tr.id,
                                onSelected: (_) => setModalState(() {
                                  selectedTripId = selectedTripId == tr.id ? null : tr.id;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Monthly Recurring Toggle
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: edBox(
                          color: primaryActionColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: primaryActionColor.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.repeat, color: primaryActionColor, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Monthly Recurring Expense',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: textColor,
                                    ),
                                  ),
                                  Text(
                                    'Subscription, gym, utilities, or rent',
                                    style: GoogleFonts.dmSans(fontSize: 11, color: subColor),
                                  ),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              value: isRecurring,
                              activeColor: primaryActionColor,
                              onChanged: (val) {
                                HapticFeedback.selectionClick();
                                setModalState(() => isRecurring = val);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Executive Record Button
                      SizedBox(
                        width: double.infinity,
                        child: Pressable(pressedScale: 0.95, hoverLift: 0, child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryActionColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: executeDisbursement,
                          child: Text(
                            'Save Expense',
                            style: GoogleFonts.dmSans(fontWeight: FontWeight.bold, fontSize: 14.5),
                          ),
                        )),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
  }

  /// Financial Audit Report Export & CSV Import Modal
  void _showExportReportModal(BuildContext context, bool isDark) {
    HapticFeedback.selectionClick();
    final expensesState = ref.read(expensesProvider);
    final items = expensesState.items;
    final totalSpent = items.fold<double>(0, (sum, e) => sum + e.amount);

    final csvBuffer = StringBuffer();
    csvBuffer.writeln('Date,Title,Category,Amount,Currency,Recurring,Note');
    for (final e in items) {
      final safeTitle = e.title.replaceAll('"', '""');
      final safeNote = e.note.replaceAll('"', '""');
      csvBuffer.writeln('"${e.dateLong}","$safeTitle","${e.category}",${e.amount.toStringAsFixed(2)},"$_symbol",${e.recurring},"$safeNote"');
    }

    final mdBuffer = StringBuffer();
    mdBuffer.writeln('# NOTtEodo Financial Audit Statement');
    mdBuffer.writeln('Generated: ${DateTime.now().toLocal().toString().split('.').first}');
    mdBuffer.writeln('Total Transactions: ${items.length}');
    mdBuffer.writeln('Total Spend: ${_money(totalSpent)}\n');
    mdBuffer.writeln('## Itemized Ledger');
    for (final e in items) {
      final recMarker = e.recurring ? ' [Monthly Recurring]' : '';
      mdBuffer.writeln('- **${e.date}** · ${e.title}: ${_money(e.amount)} (${e.category})$recMarker');
    }

    showDialog(
      context: context,
      builder: (dialogCtx) {
        final dialogBg = isDark ? const Color(0xFF101014) : Colors.white;
        final textColor = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF141417);
        final subColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
        final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);
        final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

        return AlertDialog(
          scrollable: true,
          backgroundColor: dialogBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: borderColor, width: 1.2),
          ),
          title: Row(
            children: [
              Icon(LucideIcons.fileSpreadsheet, size: 20, color: terracotta),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Financial Audit Export',
                  style: GoogleFonts.bodoniModa(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Export your entire financial ledger of ${items.length} transactions (${_money(totalSpent)}) in standard portable formats.',
                style: GoogleFonts.dmSans(fontSize: 12.5, color: subColor, height: 1.4),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: edBox(
                  color: terracotta.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: terracotta.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.shieldCheck, size: 16, color: terracotta),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '100% Local Export • No telemetry or tracking.',
                        style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.bold, color: terracotta),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text('Close', style: GoogleFonts.dmSans(color: subColor)),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt']);
                      if (files.isEmpty) return;
                      final raw = utf8.decode(await files.first.xFile.readAsBytes(), allowMalformed: true);
                      final rows = DataPortabilityService.expensesFromCsv(raw);
                      if (rows.isEmpty) {
                        if (context.mounted) {
                          AppToastEngine().showToast(
                            context,
                            title: 'Nothing Imported',
                            message: 'Needs a header row with description and amount/debit columns.',
                          );
                        }
                        return;
                      }
                      final added = ref.read(expensesProvider.notifier).importExpenses(rows);
                      if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                      if (context.mounted) {
                        AppToastEngine().showToast(
                          context,
                          title: 'Imported $added Expense(s)',
                          message: 'Merged from ${files.first.name}.',
                        );
                      }
                    } catch (_) {
                      if (context.mounted) {
                        AppToastEngine().showToast(context, title: 'Import Failed', message: 'Could not read CSV file.');
                      }
                    }
                  },
                  icon: const Icon(LucideIcons.upload, size: 14),
                  label: Text('Import CSV', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textColor,
                    side: BorderSide(color: borderColor),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(dialogCtx);
                    await runWithSendingAnimation(
                      context,
                      title: 'Ledger Shared',
                      subtitle: 'Dispatching financial summary',
                      action: () async {
                        try {
                          await SharePlus.instance.share(
                            ShareParams(
                              text: mdBuffer.toString(),
                              subject: 'NOTtEodo Financial Ledger',
                            ),
                          );
                        } catch (_) {
                          await Clipboard.setData(ClipboardData(text: mdBuffer.toString()));
                        }
                      },
                    );
                  },
                  icon: const Icon(LucideIcons.send, size: 14),
                  label: Text('Send', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: terracotta,
                    side: BorderSide(color: terracotta),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(dialogCtx);
                    await runWithSendingAnimation(
                      context,
                      title: 'Markdown Ready',
                      subtitle: 'Formatted audit summary copied',
                      action: () async {
                        await Clipboard.setData(ClipboardData(text: mdBuffer.toString()));
                      },
                    );
                    if (context.mounted) {
                      AppToastEngine().showToast(
                        context,
                        title: 'Markdown Statement Copied',
                        message: 'Formatted summary copied to clipboard.',
                      );
                    }
                  },
                  icon: const Icon(LucideIcons.copy, size: 14),
                  label: Text('Copy Markdown', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: terracotta,
                    side: BorderSide(color: terracotta),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(dialogCtx);
                    await runWithSendingAnimation(
                      context,
                      title: 'CSV Dispatched',
                      subtitle: 'Bank-compatible ledger copied',
                      action: () async {
                        await Clipboard.setData(ClipboardData(text: csvBuffer.toString()));
                      },
                    );
                    if (context.mounted) {
                      AppToastEngine().showToast(
                        context,
                        title: 'CSV Export Copied',
                        message: 'Bank-compatible CSV copied to clipboard.',
                      );
                    }
                  },
                  icon: const Icon(LucideIcons.download, size: 14),
                  label: Text('Copy CSV', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: terracotta,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Subscriptions & Monthly Commitments Inspector Modal
  void _showSubscriptionsModal(BuildContext context, bool isDark) {
    HapticFeedback.selectionClick();
    final expensesState = ref.read(expensesProvider);
    final recurring = expensesState.items.where((e) => e.recurring).toList();
    final monthlyTotal = recurring.fold<double>(0, (sum, e) => sum + e.amount);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: overlayScrim(context),
      builder: (ctx) {
        final sheetBg = isDark ? const Color(0xFF000000) : Colors.white;
        final textColor = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF141417);
        final subColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
        final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);
        final terracotta = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.75 : 0.15),
                blurRadius: 36,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: edBox(color: borderColor, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: edBox(
                          color: terracotta.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: terracotta.withValues(alpha: 0.3)),
                        ),
                        child: Icon(LucideIcons.repeat, color: terracotta, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Monthly obligations',
                            style: GoogleFonts.dmSans(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.1,
                              color: terracotta,
                            ),
                          ),
                          Text(
                            'Recurring Subscriptions',
                            style: GoogleFonts.bodoniModa(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
                          ),
                        ],
                        ),
                      ),
                    ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(LucideIcons.x, size: 18, color: subColor),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Total Commitment Banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: edBox(
                  color: terracotta.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: terracotta.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text('Committed Monthly Overhead', style: GoogleFonts.dmSans(fontSize: 12.5, color: subColor))),
                    const SizedBox(width: 8),
                    Text(
                      _money(monthlyTotal),
                      style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 17, fontWeight: FontWeight.bold, color: textColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (recurring.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No recurring subscriptions yet.\nToggle "Monthly Recurring" when adding rent or bills.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.dmSans(fontSize: 12.5, color: subColor, height: 1.4),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: recurring.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final item = recurring[i];
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: edBox(
                          color: isDark ? const Color(0xFF131318) : const Color(0xFFF6F6F9),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.bold, color: textColor),
                                  ),
                                  Text(
                                    '${item.category} • Renews Monthly',
                                    style: GoogleFonts.dmSans(fontSize: 11.5, color: subColor),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _money(item.amount),
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 14.5, fontWeight: FontWeight.bold, color: terracotta),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _showAddSettlementDialog(BuildContext context, bool isDark) {
    final fromCtrl = TextEditingController();
    final toCtrl = TextEditingController(text: 'You');
    final amtCtrl = TextEditingController();

    showSanctuaryDialog(
      context: context,
      builder: (dialogCtx) {
        final dialogBg = isDark ? const Color(0xFF000000) : Colors.white;
        final textColor = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF141417);
        final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);
        final accent = isDark ? const Color(0xFFD0485A) : const Color(0xFF9E3442);

        return Dialog(
          backgroundColor: dialogBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: borderColor, width: 1.2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add bill split',
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.1,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Record Split Balance',
                  style: GoogleFonts.dmSans(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: fromCtrl,
                  style: GoogleFonts.dmSans(color: textColor),
                  decoration: InputDecoration(
                    labelText: 'Who owes (Name)',
                    labelStyle: GoogleFonts.dmSans(color: accent),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: toCtrl,
                  style: GoogleFonts.dmSans(color: textColor),
                  decoration: InputDecoration(
                    labelText: 'Owed to (Name)',
                    labelStyle: GoogleFonts.dmSans(color: accent),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], color: textColor, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    labelText: 'Amount ($_symbol)',
                    labelStyle: GoogleFonts.dmSans(color: accent),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Pressable(pressedScale: 0.95, hoverLift: 0, child: TextButton(
                      onPressed: () => Navigator.pop(dialogCtx),
                      child: Text('Cancel', style: GoogleFonts.dmSans(color: Colors.white54)),
                    )),
                    const SizedBox(width: 8),
                    Pressable(pressedScale: 0.95, hoverLift: 0, child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        final from = fromCtrl.text.trim();
                        final to = toCtrl.text.trim();
                        final amt = amtCtrl.text.trim().replaceAll(',', '');
                        if (from.isNotEmpty && to.isNotEmpty && (double.tryParse(amt) ?? 0) > 0) {
                          ref.read(expensesProvider.notifier).addSettlement(
                                from: from,
                                to: to,
                                amount: amt,
                              );
                          Navigator.pop(dialogCtx);
                          AppToastEngine().showToast(
                            context,
                            title: 'Split Added',
                            message: '$from owes $to ${_money(double.parse(amt), decimals: 2)}.',
                          );
                        }
                      },
                      child: Text(
                        'Save Split',
                        style: GoogleFonts.dmSans(fontWeight: FontWeight.bold),
                      ),
                    )),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? const Color(0xFFF4F4F5) : const Color(0xFF141417);
    final subtextColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF64646E);
    final primaryActionColor = isDark ? const Color(0xFFD0485A) : AppColors.secondary;
    final surfaceColor = isDark ? const Color(0xFF0B0B0E) : Colors.white;
    final borderColor = isDark ? const Color(0xFF23232A) : const Color(0xFFE4E4EA);
    final settledInk = isDark ? const Color(0xFFE4E4EC) : const Color(0xFF18181D);

    final expensesState = ref.watch(expensesProvider);
    final splitBills = ref.watch(splitBillsProvider);
    ref.watch(appSettingsProvider.select((s) => (s.currencySymbol, s.monthlyBudget)));
    final budget = _monthlyBudget;
    final today = DateTime.now();
    final isCurrentMonth = _activeMonth.year == today.year && _activeMonth.month == today.month;

    final monthExpenses = expensesState.items
        .where((e) => e.spentAt.year == _activeMonth.year && e.spentAt.month == _activeMonth.month)
        .toList();
    final prevMonth = DateTime(_activeMonth.year, _activeMonth.month - 1);
    final prevMonthTotal = expensesState.items
        .where((e) => e.spentAt.year == prevMonth.year && e.spentAt.month == prevMonth.month)
        .fold<double>(0, (sum, e) => sum + e.amount);

    final activeExpenses = _allTimeMode ? expensesState.items : monthExpenses;
    final totalAmount = activeExpenses.fold<double>(0, (sum, e) => sum + e.amount);
    final momDeltaPct = (!_allTimeMode && prevMonthTotal > 0)
        ? ((totalAmount - prevMonthTotal) / prevMonthTotal) * 100
        : null;

    final insights = !ref.watch(appSettingsProvider.select((s) => s.smartSuggestions))
        ? const <Insight>[]
        : SpendingInsights.analyze(
            expensesState.items,
            now: today,
            monthlyBudget: budget,
            currency: _symbol,
          );
    final remainingBudget = budget == null ? 0.0 : (budget - totalAmount).clamp(0.0, budget);
    final recurringTotal = expensesState.items.where((e) => e.recurring).fold<double>(0, (sum, e) => sum + e.amount);
    final daysInMonth = DateTime(_activeMonth.year, _activeMonth.month + 1, 0).day;
    final daysLeft = isCurrentMonth ? ((daysInMonth - today.day) + 1) : 1;
    final dailyAllowance = isCurrentMonth
        ? remainingBudget / (daysLeft > 0 ? daysLeft : 1)
        : (daysInMonth > 0 ? totalAmount / daysInMonth : 0.0);

    // The usual categories, plus any the person has used (e.g. "Shared", or imported ones).
    final categories = [
      ..._categories,
      for (final c in {for (final e in activeExpenses) e.category})
        if (!_categories.any((k) => k.toLowerCase() == c.toLowerCase())) c,
    ];
    final selectedCategory = categories.contains(_selectedCategory) ? _selectedCategory : 'All';

    // Filter items
    var filteredExpenses = activeExpenses.where((e) {
      final matchesCat = selectedCategory == 'All' || e.category.toLowerCase() == selectedCategory.toLowerCase();
      final matchesPayment = _paymentFilter == 'All' || e.paymentMethod.toLowerCase() == _paymentFilter.toLowerCase();
      final matchesReceipts = !_receiptsOnlyFilter ||
          (e.receiptPath != null && e.receiptPath!.isNotEmpty) ||
          e.lineItems.isNotEmpty;
      final q = _searchQuery.toLowerCase();
      final matchesSearch = q.isEmpty ||
          e.title.toLowerCase().contains(q) ||
          e.note.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          e.paymentMethod.toLowerCase().contains(q) ||
          e.lineItems.any((li) => li.title.toLowerCase().contains(q));
      return matchesCat && matchesPayment && matchesReceipts && matchesSearch;
    }).toList();

    // Sort items
    if (_selectedSort == 1) {
      filteredExpenses.sort((a, b) => b.amount.compareTo(a.amount));
    } else if (_selectedSort == 2) {
      filteredExpenses.sort((a, b) => a.amount.compareTo(b.amount));
    }

    final filteredTotal = filteredExpenses.fold<double>(0, (sum, e) => sum + e.amount);

    double parseSettlementAmount(String raw) => double.tryParse(raw.replaceAll(',', '').trim()) ?? 0.0;
    final openOwedToYou = expensesState.settlements
        .where((s) => !s.isSettled && s.to.toLowerCase() == 'you')
        .fold<double>(0, (sum, s) => sum + parseSettlementAmount(s.amount));
    final openYouOwe = expensesState.settlements
        .where((s) => !s.isSettled && s.from.toLowerCase() == 'you')
        .fold<double>(0, (sum, s) => sum + parseSettlementAmount(s.amount));
    final netBalances = NetPersonLedgerCalculator.compute(
      settlements: expensesState.settlements,
      splitBills: splitBills,
    );
    final currentSettings = ref.watch(appSettingsProvider);
    final uiPrefs = UiPrefs.of(currentSettings);

    return SingleChildScrollView(
      physics: SanctuaryMotionEngine.fluidPhysics,
      padding: EdgeInsets.fromLTRB(20, 16, 20, cardDockClearance(context) + 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title and actions.
          Builder(builder: (context) {
            final c = CardInk.of(context);
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              runSpacing: 12,
              spacing: 12,
              children: [
                Text('Expenses', style: GoogleFonts.bodoniModa(fontSize: 36, fontWeight: FontWeight.bold, color: c.ink, height: 1.05)),
                // Wraps on a narrow phone with large text instead of overflowing.
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TourTarget(id: 'expenses.split', child: CardLink(label: 'Split & Scan', onTap: () => showBillSplitterSheet(context, ref))),
                    TourTarget(id: 'expenses.export', child: CardLink(label: 'Import / Export', onTap: () => _showExportReportModal(context, isDark))),
                    TourTarget(id: 'page.primary', child: CardAction(label: 'Add expense', icon: LucideIcons.plus, onTap: () => _showNewDisbursementModal(context, isDark))),
                  ],
                ),
              ],
            );
          }),
          const SizedBox(height: 14),

          // Month Switcher & Scope Toggle Strip
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: edBox(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _monthSlideDir = -1;
                          _allTimeMode = false;
                          _activeMonth = DateTime(_activeMonth.year, _activeMonth.month - 1);
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(LucideIcons.chevronLeft, size: 15, color: primaryTextColor),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: AnimatedSwitcher(
                        duration: Motion.standard,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: Offset(_monthSlideDir * 0.25, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(
                          _allTimeMode ? 'All Months' : DateFormat('MMM yyyy').format(_activeMonth),
                          key: ValueKey(_allTimeMode ? 'all' : '${_activeMonth.year}-${_activeMonth.month}'),
                          style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryTextColor),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: isCurrentMonth && !_allTimeMode
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _monthSlideDir = 1;
                                _allTimeMode = false;
                                final next = DateTime(_activeMonth.year, _activeMonth.month + 1);
                                if (!next.isAfter(DateTime(today.year, today.month))) {
                                  _activeMonth = next;
                                }
                              });
                            },
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          LucideIcons.chevronRight,
                          size: 15,
                          color: (isCurrentMonth && !_allTimeMode) ? subtextColor.withValues(alpha: 0.35) : primaryTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _allTimeMode = !_allTimeMode);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: edBox(
                    color: _allTimeMode ? primaryActionColor.withValues(alpha: 0.14) : surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _allTimeMode ? primaryActionColor : borderColor),
                  ),
                  child: Text(
                    'All Time',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _allTimeMode ? primaryActionColor : subtextColor,
                    ),
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => showBillSplitterSheet(context, ref),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: edBox(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.scanLine, size: 13, color: primaryActionColor),
                      const SizedBox(width: 5),
                      Text(
                        'Scan Bill',
                        style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.bold, color: primaryTextColor),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // This month: Hero Summary + MoM Comparison + Runway + Nodo Note
          Builder(builder: (context) {
            final c = CardInk.of(context);
            final over = !_allTimeMode && budget != null && totalAmount > budget;
            Widget fact(String label, String value, {VoidCallback? onTap}) {
              final body = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: c.meta, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 3),
                  RollingText(value, style: c.body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700)),
                ],
              );
              return onTap == null ? body : Pressable(onTap: onTap, pressedScale: 0.97, hoverLift: 0, child: body);
            }

            return TourTarget(
              id: 'expenses.month',
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(_monthSlideDir * 0.06, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: BentoPod(
                  key: ValueKey('hero_${_allTimeMode ? 'all' : '${_activeMonth.year}-${_activeMonth.month}'}'),
                  style: PodTextureStyle.glass,
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: CardLabel(
                              _allTimeMode ? 'All-time spending' : 'Spending in ${DateFormat('MMMM yyyy').format(_activeMonth)}',
                            ),
                          ),
                          if (momDeltaPct != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: edBox(
                                color: momDeltaPct > 0
                                    ? const Color(0xFFD0485A).withValues(alpha: 0.14)
                                    : (isDark ? const Color(0xFF1F1F26) : const Color(0xFFF1F1F5)),
                                borderRadius: BorderRadius.circular(8),
                                border: momDeltaPct <= 0 ? Border.all(color: borderColor) : null,
                              ),
                              child: Text(
                                '${momDeltaPct > 0 ? '▲' : '▼'} ${momDeltaPct.abs().toStringAsFixed(0)}% vs ${DateFormat('MMM').format(prevMonth)}',
                                style: GoogleFonts.dmSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: momDeltaPct > 0 ? const Color(0xFFD0485A) : settledInk,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                  CardFigure(_money(totalAmount)),
                  const SizedBox(height: 4),
                  if (!_allTimeMode)
                    GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () => _showEditBudgetDialog(context, isDark),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              budget == null
                                  ? 'No monthly budget yet'
                                  : over
                                      ? '${_money(totalAmount - budget)} over your ${_money(budget)} budget'
                                      : '${_money(remainingBudget)} left of ${_money(budget)}',
                              style: c.meta.copyWith(fontSize: 13.5, color: over ? c.mark : c.muted),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CardLink(label: budget == null ? 'Set a budget' : 'Edit', onTap: () => _showEditBudgetDialog(context, isDark)),
                        ],
                      ),
                    ),
                  if (!_allTimeMode && budget != null) CardMeter(fraction: totalAmount / budget, over: over),
                  const CardRule(),
                  Row(
                    children: [
                      Expanded(
                        child: fact(
                          isCurrentMonth && !_allTimeMode ? 'Per day until month end' : 'Daily average',
                          !_allTimeMode && isCurrentMonth && budget == null ? '—' : _money(dailyAllowance),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: fact('Subscriptions', _money(recurringTotal), onTap: () => _showSubscriptionsModal(context, isDark))),
                    ],
                  ),
                  const CardRule(),
                  Row(
                    children: [
                      const Expanded(child: CardLabel('A note from Nodo')),
                      Tooltip(
                        message: 'Refresh',
                        child: Pressable(
                          onTap: _refreshAiSpendingInsight,
                          pressedScale: 0.86,
                          hoverLift: 0,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(LucideIcons.refreshCw, size: 14, color: c.muted),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: Motion.standard,
                    child: Text(
                      _aiSpendingInsight ?? 'Looking at your spending so far this month…',
                      key: ValueKey(_aiSpendingInsight),
                      style: c.body.copyWith(fontSize: 14, fontWeight: FontWeight.w400, height: 1.5),
                    ),
                  ),
                ],
              ),
                ),
              ),
            );
          }),
          const SizedBox(height: 18),
          TourTarget(
            id: 'expenses.envelopes',
            child: BudgetEnvelopesWidget(
              currencySymbol: _symbol,
              activeMonth: _allTimeMode ? null : _activeMonth,
              onTapEnvelope: (cat) => setState(() => _selectedCategory = _selectedCategory == cat ? 'All' : cat),
            ),
          ),
          const SizedBox(height: 18),
          CategoryBreakdownPod(
            expenses: activeExpenses,
            currencySymbol: _symbol,
            selectedCategory: selectedCategory,
            onSelectCategory: (cat) => setState(() => _selectedCategory = cat),
            colorForCategory: (cat, dark) => _getCategoryColor(cat, dark),
          ),
          const SizedBox(height: 18),
          PaymentAndPulsePod(
            expenses: activeExpenses,
            currencySymbol: _symbol,
          ),
          const SizedBox(height: 18),
          SavingsGoalsPod(currencySymbol: _symbol),
          const SizedBox(height: 18),
          ExpensePacingGraphWidget(
            onAddExpense: () => _showNewDisbursementModal(context, isDark),
          ),
          if (insights.isNotEmpty) ...[
            const SizedBox(height: 18),
            InsightsPanel(insights: insights, title: 'Insights'),
          ],
          const SizedBox(height: 22),

          // Search, payment filter & category words.
          Builder(builder: (context) {
            final c = CardInk.of(context);
            return Container(
              height: 46,
              decoration: BoxDecoration(
                color: c.dark ? const Color(0xFF0F0D0D) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: c.dark ? null : [BoxShadow(color: const Color(0xFF2A201C).withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 6))],
              ),
              child: TextField(
                onChanged: (val) {
                  _searchDebounceTimer?.cancel();
                  _searchDebounceTimer = Timer(const Duration(milliseconds: 200), () {
                    if (mounted) {
                      setState(() => _searchQuery = val);
                    }
                  });
                },
                style: c.body.copyWith(fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search merchant, category, or method',
                  hintStyle: c.meta.copyWith(fontSize: 14),
                  prefixIcon: Icon(LucideIcons.search, size: 16, color: c.muted),
                  border: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          CardTabs(
            options: categories,
            selected: selectedCategory,
            onSelected: (c) => setState(() => _selectedCategory = c),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ...['All', 'UPI', 'Card', 'Cash', 'Bank', 'Wallet'].map((pm) {
                final active = _paymentFilter == pm;
                return ChoiceChip(
                  label: Text(
                    pm == 'All' ? 'All Payments' : pm,
                    style: GoogleFonts.dmSans(
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.bold : FontWeight.w500,
                      color: active ? primaryActionColor : subtextColor,
                    ),
                  ),
                  selected: active,
                  selectedColor: primaryActionColor.withValues(alpha: 0.14),
                  backgroundColor: surfaceColor,
                  side: BorderSide(color: active ? primaryActionColor : borderColor),
                  onSelected: (_) => setState(() => _paymentFilter = pm),
                );
              }),
              FilterChip(
                avatar: Icon(
                  LucideIcons.receipt,
                  size: 13,
                  color: _receiptsOnlyFilter ? primaryActionColor : subtextColor,
                ),
                label: Text(
                  'Receipts',
                  style: GoogleFonts.dmSans(
                    fontSize: 11.5,
                    fontWeight: _receiptsOnlyFilter ? FontWeight.bold : FontWeight.w500,
                    color: _receiptsOnlyFilter ? primaryActionColor : subtextColor,
                  ),
                ),
                selected: _receiptsOnlyFilter,
                selectedColor: primaryActionColor.withValues(alpha: 0.14),
                backgroundColor: surfaceColor,
                side: BorderSide(color: _receiptsOnlyFilter ? primaryActionColor : borderColor),
                onSelected: (v) => setState(() => _receiptsOnlyFilter = v),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // 7. Bill Splits, Printable Bills & Shared Balances
          BentoPod(
            style: PodTextureStyle.glass,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: edBox(
                            color: primaryActionColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: primaryActionColor.withValues(alpha: 0.4)),
                          ),
                          child: Icon(LucideIcons.users, color: primaryActionColor, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Bill splits & printable receipts',
                                style: GoogleFonts.dmSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.1,
                                  color: primaryActionColor,
                                ),
                              ),
                              Text(
                                'Shared Bills & Settlements',
                                style: GoogleFonts.dmSans(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                  color: primaryTextColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => showBillSplitterSheet(context, ref),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryActionColor,
                            side: BorderSide(color: primaryActionColor.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(LucideIcons.scanLine, size: 14),
                          label: Text('Split / Scan', style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.userPlus, size: 18, color: primaryActionColor),
                          tooltip: 'Add IOU Balance',
                          onPressed: () => _showAddSettlementDialog(context, isDark),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Net settlement strip
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: edBox(
                          color: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Owed to you', style: GoogleFonts.dmSans(fontSize: 10.5, color: subtextColor)),
                            const SizedBox(height: 2),
                            RollingText(
                              _money(openOwedToYou, decimals: 2),
                              style: GoogleFonts.dmSans(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: settledInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: edBox(
                          color: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('You owe', style: GoogleFonts.dmSans(fontSize: 10.5, color: subtextColor)),
                            const SizedBox(height: 2),
                            Text(
                              _money(openYouOwe, decimals: 2),
                              style: GoogleFonts.dmSans(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: const Color(0xFFB5505E),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                if (netBalances.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'NET BALANCES BY PERSON (${netBalances.length})',
                    style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: subtextColor),
                  ),
                  const SizedBox(height: 8),
                  ...netBalances.map((nb) {
                    final owesYou = nb.netAmount >= 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: edBox(
                        color: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  owesYou ? '${nb.name} owes you' : 'You owe ${nb.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold, color: primaryTextColor),
                                ),
                                Text(
                                  '${nb.totalOpenItems} open · ${_money(nb.netAmount.abs(), decimals: 2)}',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: owesYou ? settledInk : const Color(0xFFD0485A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (owesYou && nb.netAmount > 0)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Remind ${nb.name}',
                              onPressed: () async {
                                final msg = SplitShareFormatter.buildNetReminderMessage(
                                  personName: nb.name,
                                  netOwedToYou: nb.netAmount,
                                  symbol: _symbol,
                                  upiId: uiPrefs.upiId,
                                  payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : currentSettings.displayName,
                                  references: nb.billTitles,
                                );
                                await runWithSendingAnimation(
                                  context,
                                  title: 'Reminder Sent',
                                  subtitle: 'Sending balance note to ${nb.name}',
                                  action: () async {
                                    try {
                                      await SharePlus.instance.share(ShareParams(text: msg));
                                    } catch (_) {
                                      await Clipboard.setData(ClipboardData(text: msg));
                                      if (context.mounted) {
                                        AppToastEngine().showToast(context, title: 'Copied', message: 'Reminder copied for ${nb.name}.');
                                      }
                                    }
                                  },
                                );
                              },
                              icon: Icon(LucideIcons.send, size: 15, color: primaryActionColor),
                            ),
                          const SizedBox(width: 4),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              ref.read(expensesProvider.notifier).settlePersonSettlements(nb.name);
                              ref.read(splitBillsProvider.notifier).settlePersonAcrossBills(nb.name);
                              showVaultCoinCeremony(
                                context,
                                title: '${nb.name} Settled',
                                amountText: _money(nb.netAmount.abs(), decimals: 2),
                                badge: 'SETTLED · CLEARED',
                                subtitle: 'All open balances marked settled',
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              decoration: edBox(
                                color: primaryActionColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Settle All',
                                style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],

                if (splitBills.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'SAVED SPLIT BILLS (${splitBills.length})',
                    style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: subtextColor),
                  ),
                  const SizedBox(height: 8),
                  ...splitBills.map((bill) {
                    final settledCount = bill.shares.where((s) => s.settled).length;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: edBox(
                        color: isDark ? const Color(0xFF0A0A0A) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  bill.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.bold, color: primaryTextColor),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _money(bill.grandTotal, decimals: 2),
                                style: GoogleFonts.dmSans(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  color: primaryActionColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${DateFormat('MMM d').format(bill.billDate)} · ${bill.items.length} item(s) · Paid by ${bill.paidBy} · $settledCount/${bill.shares.length} settled',
                            style: GoogleFonts.dmSans(fontSize: 11, color: subtextColor),
                          ),
                          if (bill.shares.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: bill.shares.map((s) {
                                return ActionChip(
                                  label: Text(
                                    '${s.name}: ${_money(s.amount, decimals: 2)}${s.settled ? ' ✓' : ''}',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: s.settled ? settledInk : primaryTextColor,
                                      decoration: s.settled ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                  backgroundColor: isDark ? const Color(0xFF141418) : Colors.white,
                                  side: BorderSide(color: s.settled ? settledInk.withValues(alpha: 0.45) : borderColor),
                                  onPressed: () => ref.read(splitBillsProvider.notifier).toggleParticipantSettled(bill.id, s.name),
                                );
                              }).toList(),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => showPaperReceiptDialog(
                                  context,
                                  bill: bill,
                                  currencySymbol: _symbol,
                                  upiId: uiPrefs.upiId,
                                  payeeName: uiPrefs.upiPayeeName.isNotEmpty ? uiPrefs.upiPayeeName : currentSettings.displayName,
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryTextColor,
                                  side: BorderSide(color: borderColor),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: Icon(LucideIcons.printer, size: 13, color: primaryActionColor),
                                label: Text('Paper Bill', style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => showBillSplitterSheet(context, ref, existingBill: bill),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryActionColor,
                                  side: BorderSide(color: primaryActionColor.withValues(alpha: 0.4)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(LucideIcons.scanLine, size: 13),
                                label: Text('Scan / Update', style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              ),
                              IconButton(
                                tooltip: 'Delete bill',
                                icon: Icon(LucideIcons.trash2, size: 15, color: subtextColor),
                                onPressed: () => ref.read(splitBillsProvider.notifier).deleteBill(bill.id),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                ],

                if (expensesState.settlements.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'IOUs & BALANCES',
                    style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: subtextColor),
                  ),
                  const SizedBox(height: 8),
                  Column(
                    children: expensesState.settlements.map((s) {
                      final bool isSettled = s.isSettled;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: edBox(
                          color: isSettled
                              ? (isDark ? const Color(0xFF141418) : const Color(0xFFF5F5F8))
                              : (isDark ? const Color(0xFF0B0B0E) : const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSettled ? primaryActionColor.withValues(alpha: 0.4) : borderColor,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: edBox(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSettled ? primaryActionColor : borderColor,
                                  width: 1.2,
                                ),
                                color: isDark ? const Color(0xFF1B1B22) : const Color(0xFFECECF2),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                s.from.isEmpty ? '?' : s.from.substring(0, 1).toUpperCase(),
                                style: GoogleFonts.dmSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: primaryTextColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${s.from} owes ${s.to}',
                                style: GoogleFonts.dmSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: primaryTextColor,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              s.display(_symbol),
                              style: GoogleFonts.dmSans(
                                fontFeatures: const [FontFeature.tabularFigures()],
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: isSettled ? primaryActionColor : const Color(0xFFB5505E),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                HapticFeedback.lightImpact();
                                ref.read(expensesProvider.notifier).toggleSettlement(s.id);
                                AppToastEngine().showToast(
                                  context,
                                  title: isSettled ? 'Settlement Reopened' : 'Marked Settled',
                                  message: 'Payment status for ${s.from} updated.',
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: edBox(
                                  color: isSettled ? primaryActionColor.withValues(alpha: 0.25) : primaryActionColor,
                                  borderRadius: BorderRadius.circular(8),
                                  border: isSettled ? Border.all(color: primaryActionColor) : null,
                                ),
                                child: Text(
                                  isSettled ? '✓ Settled' : 'Settle Up',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isSettled ? primaryActionColor : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => ref.read(expensesProvider.notifier).deleteSettlement(s.id),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(LucideIcons.x, size: 14, color: subtextColor),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),

          // 8. Transaction List Header & Sort Controller
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Transactions',
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.1,
                    color: primaryActionColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: _cycleSort,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: edBox(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.arrowUpDown, size: 12, color: subtextColor),
                      const SizedBox(width: 4),
                      Text(
                        _sortLabels[_selectedSort],
                        style: GoogleFonts.dmSans(fontSize: 11, color: subtextColor, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AnimatedSwitcher(
              duration: Motion.standard,
              child: Align(
                alignment: Alignment.centerLeft,
                key: ValueKey('${filteredExpenses.length}-${filteredTotal.toStringAsFixed(0)}-$_selectedSort'),
                child: Text(
                  '${filteredExpenses.length} transactions · Total: ${_money(filteredTotal)}',
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: subtextColor,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 9. Animated Transaction List
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: filteredExpenses.isEmpty
                ? const EmptyState(
                    icon: LucideIcons.inbox,
                    title: 'No expenses here',
                    message: 'Nothing matches this filter yet. Log a spend with the + button.',
                  )
                : Column(
                    children: [
                      for (int idx = 0; idx < filteredExpenses.length; idx++)
                        Builder(
                          builder: (context) {
                            final item = filteredExpenses[idx];
                            final catColor = _getCategoryColor(item.category, isDark);
                            final delayMs = (idx.clamp(0, 8)) * 35;

                            return TweenAnimationBuilder<double>(
                              key: ValueKey('tx_${item.id}'),
                              tween: Tween(begin: 0.0, end: 1.0),
                              duration: Duration(milliseconds: 260 + delayMs),
                              curve: Curves.easeOutCubic,
                              builder: (_, t, child) => Opacity(
                                opacity: t,
                                child: Transform.translate(
                                  offset: Offset(0, (1.0 - t) * 14),
                                  child: child,
                                ),
                              ),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Pressable(
                                  pressedScale: 0.98,
                                  hoverLift: 1.5,
                                  onTap: () => _inspectTransaction(context, item, isDark),
                                  onDoubleTap: () => openEntryEditor(context, EntryKind.expense, editing: item, startEditing: true),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                                    decoration: edBox(
                                      color: surfaceColor,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: borderColor),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      children: [
                                        // Category Icon Box
                                        Container(
                                          width: 38,
                                          height: 38,
                                          decoration: edBox(
                                            color: catColor.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Icon(_getCategoryIcon(item.category), color: catColor, size: 18),
                                        ),
                                        const SizedBox(width: 12),

                                        // Title & Details
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.title,
                                                style: GoogleFonts.dmSans(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: primaryTextColor,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 2,
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    item.category,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: GoogleFonts.dmSans(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: catColor,
                                                    ),
                                                  ),
                                                  Text(
                                                    '· ${item.date}',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: GoogleFonts.dmSans(fontSize: 11, color: subtextColor),
                                                  ),
                                                  if (item.paymentMethod.isNotEmpty)
                                                    Text(
                                                      '· ${item.paymentMethod}',
                                                      style: GoogleFonts.dmSans(fontSize: 10.5, color: subtextColor),
                                                    ),
                                                  if (item.originalCurrency != null && item.originalAmount != null)
                                                    Text(
                                                      '· ${CurrencyFxHelper.byCode(item.originalCurrency!).symbol}${item.originalAmount!.toStringAsFixed(item.originalAmount! == item.originalAmount!.roundToDouble() ? 0 : 2)}',
                                                      style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.w600, color: subtextColor),
                                                    ),
                                                  if (item.receiptPath != null)
                                                    Icon(LucideIcons.receipt, size: 11, color: primaryActionColor),
                                                  if (item.lineItems.isNotEmpty)
                                                    Text(
                                                      '${item.lineItems.length} items',
                                                      style: GoogleFonts.dmSans(fontSize: 10.5, fontWeight: FontWeight.w600, color: primaryActionColor),
                                                    ),
                                                  if (item.recurring)
                                                    Icon(LucideIcons.repeat, size: 11, color: subtextColor),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Amount & Currency Conversion
                                        const SizedBox(width: 8),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              _money(item.amount),
                                              style: GoogleFonts.dmSans(
                                                fontFeatures: const [FontFeature.tabularFigures()],
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.bold,
                                                color: primaryTextColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(LucideIcons.chevronRight, size: 15, color: subtextColor.withValues(alpha: 0.4)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
          ),
        ].revealed(),
      ),
    );
  }

  void _showEditBudgetDialog(BuildContext context, bool isDark) {
    final controller = TextEditingController(text: _monthlyBudget?.toStringAsFixed(0) ?? '');
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        scrollable: true,
        backgroundColor: isDark ? const Color(0xFF141416) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Set Monthly Budget',
          style: GoogleFonts.dmSans(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter your target monthly budget for runway and spending tracking.',
              style: GoogleFonts.dmSans(fontSize: 12.5, color: isDark ? Colors.white60 : Colors.black54),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '$_symbol ',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final raw = controller.text.trim().replaceAll(',', '');
              final parsed = double.tryParse(raw);
              if (raw.isEmpty || parsed != null) {
                // Empty or 0 clears the budget.
                ref.read(appSettingsProvider.notifier).setMonthlyBudget(parsed);
                _refreshAiSpendingInsight();
              }
              Navigator.pop(dialogCtx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
