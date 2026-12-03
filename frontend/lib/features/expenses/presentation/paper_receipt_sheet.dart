import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/editorial/editorial_kit.dart';
import '../../../core/editorial/editorial_mode.dart';
import '../../../core/motion/motion.dart';
import '../../../core/services/expense_intelligence_service.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/sending_animation_overlay.dart';

/// Opens an interactive thermal-paper receipt or editorial press-slip modal with live
/// print extrusion animation, realistic POS thermal printer sound, Print / Save-as-PDF,
/// Share image dispatch animation, and Copy formatted text.
///
/// Adapts between sculpted obsidian POS housing (Cards mode) and borderless
/// broadsheet press-feed rules on paper (Editorial mode).
Future<void> showPaperReceiptDialog(
  BuildContext context, {
  required SplitBillRecord bill,
  required String currencySymbol,
  String upiId = '',
  String payeeName = '',
  String headerLabel = 'ITEMIZED PAPER BILL',
  String subjectLabel = 'MERCHANT',
  String ownerLabel = 'PAID BY',
  bool showTotals = true,
  bool showSplitSettlement = true,
  List<String>? slipNotes,
}) async {
  await showDialog<void>(
    context: context,
    barrierColor: EditorialMode.useEditorialCeremony
        ? overlayScrim(context).withValues(alpha: 0.96)
        : Colors.black54,
    builder: (_) => PaperReceiptDialog(
      bill: bill,
      currencySymbol: currencySymbol,
      upiId: upiId,
      payeeName: payeeName,
      headerLabel: headerLabel,
      subjectLabel: subjectLabel,
      ownerLabel: ownerLabel,
      showTotals: showTotals,
      showSplitSettlement: showSplitSettlement,
      slipNotes: slipNotes,
    ),
  );
}

class PaperReceiptDialog extends StatefulWidget {
  final SplitBillRecord bill;
  final String currencySymbol;
  final String upiId;
  final String payeeName;
  final String headerLabel;
  final String subjectLabel;
  final String ownerLabel;
  final bool showTotals;
  final bool showSplitSettlement;
  final List<String>? slipNotes;

  const PaperReceiptDialog({
    super.key,
    required this.bill,
    required this.currencySymbol,
    this.upiId = '',
    this.payeeName = '',
    this.headerLabel = 'ITEMIZED PAPER BILL',
    this.subjectLabel = 'MERCHANT',
    this.ownerLabel = 'PAID BY',
    this.showTotals = true,
    this.showSplitSettlement = true,
    this.slipNotes,
  });

  @override
  State<PaperReceiptDialog> createState() => _PaperReceiptDialogState();
}

class _PaperReceiptDialogState extends State<PaperReceiptDialog>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _printerChannel = MethodChannel('notteodo/printer');
  final GlobalKey _receiptKey = GlobalKey();
  late final AnimationController _printCtrl;
  bool _busy = false;
  bool _soundEnabled = true;
  int _lastHapticStep = -1;

  @override
  void initState() {
    super.initState();
    _printCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1850),
    );
    _printCtrl.addListener(_onPrintTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Motion.reduced(context) || !EditorialMode.ceremoniesEnabled) {
        _printCtrl.value = 1.0;
      } else {
        _startPrintFeed();
      }
    });
  }

  void _onPrintTick() {
    if (!mounted) return;
    final p = _printCtrl.value;
    // Sync subtle tactile stepper detents along print feed (~10 steps before cut)
    final step = (p * 10).floor();
    if (step > _lastHapticStep && p > 0.05 && p < 0.88) {
      _lastHapticStep = step;
      HapticFeedback.selectionClick();
    } else if (_lastHapticStep < 99 && p >= 0.96) {
      _lastHapticStep = 99;
      HapticFeedback.mediumImpact();
    }
  }

  void _startPrintFeed() {
    _lastHapticStep = -1;
    if (_soundEnabled) {
      AppSoundFx.playPrintSound(durationMs: 1850);
    }
    _printCtrl.forward(from: 0.0);
  }

  void _skipOrReplayPrint() {
    if (_printCtrl.isAnimating) {
      AppSoundFx.stopPrintSound();
      _printCtrl.value = 1.0;
    } else {
      _startPrintFeed();
    }
  }

  @override
  void dispose() {
    AppSoundFx.stopPrintSound();
    _printCtrl.removeListener(_onPrintTick);
    _printCtrl.dispose();
    super.dispose();
  }

  String _money(double v) =>
      formatMoney(v, widget.currencySymbol, decimals: v == v.roundToDouble() ? 0 : 2);

  Future<Uint8List?> _captureReceiptPng() async {
    try {
      if (_printCtrl.value < 1.0) {
        _printCtrl.value = 1.0;
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      final boundary = _receiptKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _printBill() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_soundEnabled) {
        AppSoundFx.playPrintSound(durationMs: 950);
      }
      final bytes = await _captureReceiptPng();
      if (bytes == null) {
        if (mounted) {
          AppToastEngine().showToast(
            context,
            title: 'Receipt Not Ready',
            message: 'Try again once the paper preview finishes rendering.',
          );
        }
        return;
      }

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final ok = await _printerChannel.invokeMethod<bool>('printImage', {
          'bytes': bytes,
          'jobName': 'NOTtEodo_${widget.bill.title.replaceAll(RegExp(r'[^\w]+'), '_')}',
        });
        if (ok == true) {
          if (mounted) {
            AppToastEngine().showToast(
              context,
              title: 'Print / PDF Ready',
              message: 'Select a printer or "Save as PDF" in Android Print.',
            );
          }
          return;
        }
      }

      await _shareReceiptImage(bytesOverride: bytes);
    } catch (_) {
      await _shareReceiptImage();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareReceiptImage({Uint8List? bytesOverride}) async {
    if (!bytesOverride.isNotEmptySafe && _busy) return;
    if (bytesOverride == null) setState(() => _busy = true);
    try {
      final bytes = bytesOverride ?? await _captureReceiptPng();
      if (!mounted) return;
      await runWithSendingAnimation(
        context,
        title: 'Paper Bill Sent',
        subtitle: 'Exporting crisp receipt for ${widget.bill.title}',
        action: () async {
          try {
            if (bytes != null && !kIsWeb) {
              final dir = await Directory.systemTemp.createTemp('notteodo_bill_');
              final file = File('${dir.path}/paper_bill_${widget.bill.id}.png');
              await file.writeAsBytes(bytes, flush: true);
              await SharePlus.instance.share(
                ShareParams(
                  files: [XFile(file.path, mimeType: 'image/png')],
                  text: _plainReceiptText(),
                  subject: 'Bill Split · ${widget.bill.title}',
                ),
              );
            } else {
              await SharePlus.instance.share(ShareParams(text: _plainReceiptText()));
            }
          } catch (_) {
            await Clipboard.setData(ClipboardData(text: _plainReceiptText()));
            if (mounted) {
              AppToastEngine().showToast(
                context,
                title: 'Copied Receipt',
                message: 'Paper bill summary copied to clipboard.',
              );
            }
          }
        },
      );
    } finally {
      if (bytesOverride == null && mounted) setState(() => _busy = false);
    }
  }

  String _plainReceiptText() {
    final b = widget.bill;
    final buf = StringBuffer()
      ..writeln('================================')
      ..writeln('         NOTtEodo LEDGER        ')
      ..writeln('  ${widget.headerLabel}')
      ..writeln('================================')
      ..writeln('${widget.subjectLabel} : ${b.title}')
      ..writeln('DATE     : ${DateFormat('dd MMM yyyy  hh:mm a').format(b.billDate)}')
      ..writeln('${widget.ownerLabel} : ${b.paidBy}')
      ..writeln('--------------------------------');
    if (widget.slipNotes != null && widget.slipNotes!.isNotEmpty) {
      for (final line in widget.slipNotes!) {
        buf.writeln(line);
      }
    } else if (b.items.isNotEmpty) {
      for (final item in b.items) {
        final qtyStr = '${item.quantity}x ';
        final who = item.assignedTo.isEmpty ? 'All' : item.assignedTo.join(', ');
        buf.writeln('$qtyStr${item.title}  ${widget.showTotals ? _money(item.amount) : ''}  ${widget.showSplitSettlement ? '[$who]' : ''}');
      }
    } else if (widget.showTotals) {
      buf.writeln('Bill Total            ${_money(b.effectiveSubtotal)}');
    }
    if (widget.showTotals) {
      buf.writeln('--------------------------------');
      buf.writeln('SUBTOTAL              ${_money(b.effectiveSubtotal)}');
      if (b.tax > 0) buf.writeln('TAX / GST             ${_money(b.tax)}');
      if (b.tip > 0) buf.writeln('TIP / SERVICE         ${_money(b.tip)}');
      if (b.discount > 0) buf.writeln('DISCOUNT             -${_money(b.discount)}');
      buf.writeln('================================');
      buf.writeln('GRAND TOTAL           ${_money(b.grandTotal)}');
    }
    if (widget.showSplitSettlement) {
      buf.writeln('================================');
      buf.writeln('SPLIT BREAKDOWN (${b.splitMode.toUpperCase()}):');
      for (final s in b.shares) {
        final status = s.name == b.paidBy
            ? 'PAID'
            : (s.settled ? 'SETTLED' : 'OWES ${b.paidBy}');
        buf.writeln(' - ${s.name}: ${_money(s.amount)}  ($status)');
      }
    }
    if (widget.upiId.trim().isNotEmpty && b.paidBy == 'You') {
      buf.writeln('--------------------------------');
      buf.writeln('UPI ID   : ${widget.upiId.trim()}');
      final link = SplitShareFormatter.buildUpiUri(
        upiId: widget.upiId.trim(),
        payeeName: widget.payeeName.isNotEmpty ? widget.payeeName : 'NOTtEodo',
        amount: b.grandTotal,
        note: b.title,
      );
      if (link.isNotEmpty) buf.writeln('PAY LINK : $link');
    }
    buf.writeln('================================');
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final b = widget.bill;
    const monoInk = Color(0xFF141418);
    const monoMuted = Color(0xFF52525B);
    final mono = GoogleFonts.courierPrime(color: monoInk);
    final receiptNo = b.id.hashCode.abs().toRadixString(16).padLeft(6, '0').toUpperCase();
    const crimson = AppColors.secondary;

    final paperReceipt = RepaintBoundary(
      key: _receiptKey,
      child: ClipPath(
        clipper: const _ZigZagReceiptClipper(),
        child: Container(
          width: double.infinity,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Text(
                  'NOTtEodo',
                  style: GoogleFonts.bodoniModa(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: monoInk,
                  ),
                ),
              ),
              Center(
                child: Text(
                  '${widget.headerLabel} · #$receiptNo',
                  style: mono.copyWith(
                    fontSize: 10,
                    letterSpacing: 1.2,
                    color: monoMuted,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _PerforatedLine(),
              const SizedBox(height: 10),
              _ReceiptMetaRow(label: widget.subjectLabel, value: b.title.toUpperCase(), mono: mono, mutedColor: monoMuted),
              _ReceiptMetaRow(
                label: 'DATE',
                value: DateFormat('dd MMM yyyy · HH:mm').format(b.billDate),
                mono: mono,
                mutedColor: monoMuted,
              ),
              _ReceiptMetaRow(label: widget.ownerLabel, value: b.paidBy.toUpperCase(), mono: mono, mutedColor: monoMuted),
              if (widget.showSplitSettlement)
                _ReceiptMetaRow(label: 'MODE', value: '${b.splitMode.toUpperCase()} SPLIT', mono: mono, mutedColor: monoMuted),
              const SizedBox(height: 10),
              const _PerforatedLine(),
              const SizedBox(height: 10),

              if (widget.slipNotes != null && widget.slipNotes!.isNotEmpty) ...[
                for (final noteLine in widget.slipNotes!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      noteLine,
                      style: mono.copyWith(fontSize: 11.5, height: 1.45, color: monoInk),
                    ),
                  ),
              ] else ...[
                Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text('QTY', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
                    ),
                    Expanded(
                      child: Text('DESCRIPTION', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
                    ),
                    if (widget.showTotals) Text('AMT', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 6),

                if (b.items.isNotEmpty)
                  ...b.items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 32,
                                child: Text('${item.quantity}x', style: mono.copyWith(fontSize: 12)),
                              ),
                              Expanded(
                                child: Text(
                                  item.title,
                                  style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (widget.showTotals) ...[
                                const SizedBox(width: 8),
                                Text(
                                  _money(item.amount),
                                  style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ],
                          ),
                          if (item.assignedTo.isNotEmpty && b.splitMode == 'items')
                            Padding(
                              padding: const EdgeInsets.only(left: 32, top: 1),
                              child: Text(
                                '↳ ${item.assignedTo.join(', ')}',
                                style: mono.copyWith(fontSize: 10, color: monoMuted),
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        SizedBox(width: 32, child: Text('1x', style: mono.copyWith(fontSize: 12))),
                        Expanded(child: Text(b.title, style: mono.copyWith(fontSize: 12))),
                        if (widget.showTotals)
                          Text(_money(b.effectiveSubtotal), style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],

              if (widget.showTotals) ...[
                const SizedBox(height: 6),
                const _PerforatedLine(),
                const SizedBox(height: 8),
                _ReceiptSummaryRow(label: 'SUBTOTAL', value: _money(b.effectiveSubtotal), mono: mono, mutedColor: monoMuted),
                if (b.tax > 0) _ReceiptSummaryRow(label: 'TAX / GST', value: _money(b.tax), mono: mono, mutedColor: monoMuted),
                if (b.tip > 0) _ReceiptSummaryRow(label: 'TIP / SERVICE', value: _money(b.tip), mono: mono, mutedColor: monoMuted),
                if (b.discount > 0)
                  _ReceiptSummaryRow(label: 'DISCOUNT', value: '-${_money(b.discount)}', mono: mono, mutedColor: monoMuted),
                const SizedBox(height: 6),
                const _PerforatedLine(doubleRule: true),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('TOTAL', style: mono.copyWith(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(
                      _money(b.grandTotal),
                      style: mono.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF8E2433),
                      ),
                    ),
                  ],
                ),
              ],
              if (widget.showSplitSettlement) ...[
                const SizedBox(height: 12),
                const _PerforatedLine(),
                const SizedBox(height: 10),
                Text(
                  'SPLIT SETTLEMENT',
                  style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 1.0),
                ),
                const SizedBox(height: 6),
                ...b.shares.map((s) {
                  final isPayer = s.name == b.paidBy;
                  final cleared = isPayer || s.settled;
                  final badgeText = isPayer
                      ? 'PAID'
                      : (s.settled ? 'SETTLED' : 'OWES ${b.paidBy.toUpperCase()}');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: cleared ? const Color(0xFFF4F4F6) : const Color(0xFFFDF2F4),
                            border: Border.all(
                              color: cleared ? const Color(0xFF27272A) : const Color(0xFF8E2433),
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            badgeText,
                            style: mono.copyWith(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: cleared ? const Color(0xFF27272A) : const Color(0xFF8E2433),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(_money(s.amount), style: mono.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 14),
              if (widget.showSplitSettlement && widget.upiId.trim().isNotEmpty && b.grandTotal > 0 && b.paidBy == 'You') ...[
                Builder(
                  builder: (context) {
                    final openDue = b.shares
                        .where((s) => s.name != b.paidBy && !s.settled)
                        .fold<double>(0, (sum, s) => sum + s.amount);
                    final qrAmount = openDue > 0 ? openDue : b.grandTotal;
                    final upiUri = SplitShareFormatter.buildUpiUri(
                      upiId: widget.upiId.trim(),
                      payeeName: widget.payeeName.isNotEmpty ? widget.payeeName : 'NOTtEodo',
                      amount: qrAmount,
                      note: b.title,
                    );
                    if (upiUri.isEmpty) return const SizedBox.shrink();
                    return Column(
                      children: [
                        const _PerforatedLine(),
                        const SizedBox(height: 10),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(color: const Color(0xFFD4D4DC)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: QrImageView(
                              data: upiUri,
                              size: 98,
                              backgroundColor: Colors.white,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: QrEyeShape.square,
                                color: Color(0xFF141418),
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: QrDataModuleShape.square,
                                color: Color(0xFF141418),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Center(
                          child: Text(
                            'SCAN TO PAY · ${widget.upiId.trim()}',
                            style: mono.copyWith(fontSize: 9.5, fontWeight: FontWeight.bold, color: monoInk),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    );
                  },
                ),
              ],
              SizedBox(
                height: 36,
                child: CustomPaint(
                  painter: _ThermalBarcodePainter(seed: b.id.hashCode),
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  'THANK YOU · PRIVATE VERIFIED RECEIPT',
                  style: mono.copyWith(fontSize: 9.5, color: monoMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final isEditorial = EditorialMode.useEditorialCeremony;
    final ed = Ed.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AnimatedBuilder(
          animation: _printCtrl,
          builder: (_, __) {
            final t = _printCtrl.value;
            final isPrinting = t < 0.999;
            // Realistic discrete stepper-motor micro-pauses (~12 steps during paper feed)
            final feedRaw = (t / 0.86).clamp(0.0, 1.0);
            final stepped = feedRaw < 1.0
                ? (feedRaw + math.sin(feedRaw * 12 * math.pi * 2) * 0.006).clamp(0.03, 1.0)
                : 1.0;
            // Final guillotine cutter bounce at tear time (0.86..1.0)
            final tearProgress = ((t - 0.86) / 0.14).clamp(0.0, 1.0);
            final tearBounceY = tearProgress > 0 && tearProgress < 1.0
                ? math.sin(tearProgress * math.pi) * 6.0
                : 0.0;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isEditorial) ...[
                  // Editorial broadsheet press feed header: borderless ink rule & minimal controls
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isPrinting
                                    ? 'PRESS FEED · ${(stepped * 100).round()}%'
                                    : '${widget.headerLabel} READY',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ed.label.copyWith(color: isPrinting ? ed.accent : ed.muted),
                              ),
                            ),
                            EditorialAction(
                              label: _soundEnabled ? 'Sound on' : 'Muted',
                              muted: !_soundEnabled,
                              onTap: () => setState(() => _soundEnabled = !_soundEnabled),
                            ),
                            const SizedBox(width: 14),
                            EditorialAction(
                              label: isPrinting ? 'Skip' : 'Reprint',
                              muted: true,
                              onTap: _skipOrReplayPrint,
                            ),
                          ],
                        ),
                        Container(
                          height: 1.5,
                          color: ed.ink.withValues(alpha: 0.8),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Cards Mode: Matte Obsidian Thermal Printer Head Slot Housing
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF18181D), Color(0xFF0B0B0F)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                      border: Border.all(color: const Color(0xFF2B2B34)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isPrinting ? const Color(0xFFD0485A) : const Color(0xFFF4F4F5),
                                boxShadow: isPrinting
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFFD0485A).withValues(alpha: 0.75),
                                          blurRadius: 8,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isPrinting
                                    ? 'THERMAL PRINT · ${(stepped * 100).round()}%'
                                    : '80MM THERMAL RECEIPT READY',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: mono.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.0,
                                  color: const Color(0xFFE4E4E9),
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => setState(() => _soundEnabled = !_soundEnabled),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  _soundEnabled ? LucideIcons.volume2 : LucideIcons.volumeX,
                                  size: 15,
                                  color: _soundEnabled ? const Color(0xFFD0485A) : const Color(0xFF71717A),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: _skipOrReplayPrint,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  isPrinting ? LucideIcons.fastForward : LucideIcons.rotateCcw,
                                  size: 15,
                                  color: const Color(0xFFE4E4E9),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Dark paper feed slit with metallic lip highlight
                        Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: const Color(0xFF030305),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: const Color(0xFF32323D), width: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Paper Extrusion Aperture
                Flexible(
                  child: SingleChildScrollView(
                    child: Transform.translate(
                      offset: Offset(0, tearBounceY),
                      child: Stack(
                        children: [
                          ClipRect(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              heightFactor: stepped,
                              child: paperReceipt,
                            ),
                          ),
                          // Top printer-lip cast shadow onto freshly extruded paper (Cards mode)
                          if (!isEditorial)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 16,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(alpha: 0.34),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          // Thermal print-head crimson laser edge while feeding
                          if (isPrinting && feedRaw < 1.0)
                            Positioned(
                              bottom: 0,
                              left: 4,
                              right: 4,
                              child: IgnorePointer(
                                child: Container(
                                  height: isEditorial ? 1.5 : 3,
                                  decoration: BoxDecoration(
                                    color: isEditorial ? ed.accent : const Color(0xFFD0485A),
                                    boxShadow: isEditorial
                                        ? null
                                        : [
                                            BoxShadow(
                                              color: const Color(0xFFD0485A).withValues(alpha: 0.75),
                                              blurRadius: 10,
                                              spreadRadius: 1,
                                            ),
                                          ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                if (isEditorial) ...[
                  // Editorial borderless action strip on paper
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: ed.ink.withValues(alpha: 0.14))),
                    ),
                    child: Row(
                      children: [
                        EditorialAction(
                          label: _busy ? 'Preparing…' : 'Print / PDF',
                          onTap: _busy ? null : _printBill,
                        ),
                        const SizedBox(width: 20),
                        EditorialAction(
                          label: 'Send',
                          muted: true,
                          onTap: _busy ? null : () => _shareReceiptImage(),
                        ),
                        const SizedBox(width: 20),
                        EditorialAction(
                          label: 'Copy',
                          muted: true,
                          onTap: () async {
                            await runWithSendingAnimation(
                              context,
                              title: 'Slip Copied',
                              subtitle: 'Formatted summary ready to paste',
                              action: () async {
                                await Clipboard.setData(ClipboardData(text: _plainReceiptText()));
                              },
                            );
                            if (context.mounted) {
                              AppToastEngine().showToast(
                                context,
                                title: 'Copied',
                                message: 'Formatted slip copied to clipboard.',
                              );
                            }
                          },
                        ),
                        const Spacer(),
                        EditorialAction(
                          label: 'Close',
                          muted: true,
                          onTap: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Cards Mode: Floating sculpted action bar below the paper receipt
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF101014) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: isDark ? const Color(0xFF25252E) : const Color(0xFFE4E4EA)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: crimson,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 0,
                            ),
                            onPressed: _busy ? null : _printBill,
                            icon: const Icon(LucideIcons.printer, size: 15),
                            label: Text(
                              _busy ? 'Preparing…' : 'Print / PDF',
                              style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Send Paper Bill Image',
                          onPressed: _busy ? null : () => _shareReceiptImage(),
                          icon: const Icon(LucideIcons.send, size: 16),
                        ),
                        const SizedBox(width: 4),
                        IconButton.outlined(
                          tooltip: 'Copy Receipt Text',
                          onPressed: () async {
                            await runWithSendingAnimation(
                              context,
                              title: 'Receipt Copied',
                              subtitle: 'Plain text bill ready to paste',
                              action: () async {
                                await Clipboard.setData(ClipboardData(text: _plainReceiptText()));
                              },
                            );
                            if (context.mounted) {
                              AppToastEngine().showToast(
                                context,
                                title: 'Copied',
                                message: 'Formatted bill copied to clipboard.',
                              );
                            }
                          },
                          icon: const Icon(LucideIcons.copy, size: 16),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(LucideIcons.x, size: 18),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

extension on Uint8List? {
  bool get isNotEmptySafe => this != null && this!.isNotEmpty;
}

class _ReceiptMetaRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle mono;
  final Color mutedColor;

  const _ReceiptMetaRow({
    required this.label,
    required this.value,
    required this.mono,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text('$label:', style: mono.copyWith(fontSize: 10.5, color: mutedColor)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: mono.copyWith(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptSummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle mono;
  final Color mutedColor;

  const _ReceiptSummaryRow({
    required this.label,
    required this.value,
    required this.mono,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: mono.copyWith(fontSize: 11.5, color: mutedColor)),
          Text(value, style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _PerforatedLine extends StatelessWidget {
  final bool doubleRule;
  const _PerforatedLine({this.doubleRule = false});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final count = (constraints.maxWidth / 7).floor().clamp(10, 80);
        Widget line() => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                count,
                (_) => Container(width: 4, height: 1, color: const Color(0xFFD4D4DC)),
              ),
            );
        if (!doubleRule) return line();
        return Column(children: [line(), const SizedBox(height: 2), line()]);
      },
    );
  }
}

class _ZigZagReceiptClipper extends CustomClipper<Path> {
  const _ZigZagReceiptClipper();

  @override
  Path getClip(Size size) {
    const toothWidth = 10.0;
    const toothHeight = 6.0;
    final path = Path()..moveTo(0, toothHeight);
    for (double x = 0; x < size.width; x += toothWidth) {
      path.lineTo(x + toothWidth / 2, 0);
      path.lineTo((x + toothWidth).clamp(0.0, size.width), toothHeight);
    }
    path.lineTo(size.width, size.height - toothHeight);
    for (double x = size.width; x > 0; x -= toothWidth) {
      path.lineTo((x - toothWidth / 2).clamp(0.0, size.width), size.height);
      path.lineTo((x - toothWidth).clamp(0.0, size.width), size.height - toothHeight);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _ThermalBarcodePainter extends CustomPainter {
  final int seed;
  const _ThermalBarcodePainter({required this.seed});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF18181D);
    var v = seed == 0 ? 1337 : seed.abs();
    double x = 16;
    while (x < size.width - 16) {
      v = (v * 1103515245 + 12345) & 0x7fffffff;
      final w = (v % 3 + 1).toDouble();
      final gap = ((v >> 3) % 3 + 1).toDouble();
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _ThermalBarcodePainter old) => old.seed != seed;
}
