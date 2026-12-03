import 'dart:io';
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
import '../../../core/services/expense_intelligence_service.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/app_toast_engine.dart';

/// Opens a full physical thermal-paper receipt modal for any [SplitBillRecord]
/// with direct Print / Save-as-PDF (Android PrintHelper), Share PNG, and Copy Text.
Future<void> showPaperReceiptDialog(
  BuildContext context, {
  required SplitBillRecord bill,
  required String currencySymbol,
  String upiId = '',
  String payeeName = '',
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => PaperReceiptDialog(
      bill: bill,
      currencySymbol: currencySymbol,
      upiId: upiId,
      payeeName: payeeName,
    ),
  );
}

class PaperReceiptDialog extends StatefulWidget {
  final SplitBillRecord bill;
  final String currencySymbol;
  final String upiId;
  final String payeeName;

  const PaperReceiptDialog({
    super.key,
    required this.bill,
    required this.currencySymbol,
    this.upiId = '',
    this.payeeName = '',
  });

  @override
  State<PaperReceiptDialog> createState() => _PaperReceiptDialogState();
}

class _PaperReceiptDialogState extends State<PaperReceiptDialog> {
  static const MethodChannel _printerChannel = MethodChannel('notteodo/printer');
  final GlobalKey _receiptKey = GlobalKey();
  bool _busy = false;

  String _money(double v) =>
      formatMoney(v, widget.currencySymbol, decimals: v == v.roundToDouble() ? 0 : 2);

  Future<Uint8List?> _captureReceiptPng() async {
    try {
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

      // Fallback on desktop/web/non-Android: share PNG or copy receipt text.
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
    } finally {
      if (bytesOverride == null && mounted) setState(() => _busy = false);
    }
  }

  String _plainReceiptText() {
    final b = widget.bill;
    final buf = StringBuffer()
      ..writeln('================================')
      ..writeln('         NOTtEodo LEDGER        ')
      ..writeln('      ITEMIZED SPLIT RECEIPT    ')
      ..writeln('================================')
      ..writeln('MERCHANT : ${b.title}')
      ..writeln('DATE     : ${DateFormat('dd MMM yyyy  hh:mm a').format(b.billDate)}')
      ..writeln('PAID BY  : ${b.paidBy}')
      ..writeln('--------------------------------');
    if (b.items.isNotEmpty) {
      for (final item in b.items) {
        final qtyStr = '${item.quantity}x ';
        final who = item.assignedTo.isEmpty ? 'All' : item.assignedTo.join(', ');
        buf.writeln('$qtyStr${item.title}  ${_money(item.amount)}  [$who]');
      }
    } else {
      buf.writeln('Bill Total            ${_money(b.effectiveSubtotal)}');
    }
    buf.writeln('--------------------------------');
    buf.writeln('SUBTOTAL              ${_money(b.effectiveSubtotal)}');
    if (b.tax > 0) buf.writeln('TAX / GST             ${_money(b.tax)}');
    if (b.tip > 0) buf.writeln('TIP / SERVICE         ${_money(b.tip)}');
    if (b.discount > 0) buf.writeln('DISCOUNT             -${_money(b.discount)}');
    buf.writeln('================================');
    buf.writeln('GRAND TOTAL           ${_money(b.grandTotal)}');
    buf.writeln('================================');
    buf.writeln('SPLIT BREAKDOWN (${b.splitMode.toUpperCase()}):');
    for (final s in b.shares) {
      final status = s.name == b.paidBy
          ? 'PAID'
          : (s.settled ? 'SETTLED' : 'OWES ${b.paidBy}');
      buf.writeln(' - ${s.name}: ${_money(s.amount)}  ($status)');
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
    final mono = GoogleFonts.courierPrime(color: const Color(0xFF1F1B17));
    final receiptNo = b.id.hashCode.abs().toRadixString(16).padLeft(6, '0').toUpperCase();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: RepaintBoundary(
                  key: _receiptKey,
                  child: ClipPath(
                    clipper: const _ZigZagReceiptClipper(),
                    child: Container(
                      width: double.infinity,
                      color: const Color(0xFFFBF8F1),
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
                                color: const Color(0xFF1A1714),
                              ),
                            ),
                          ),
                          Center(
                            child: Text(
                              'ITEMIZED PAPER BILL · #$receiptNo',
                              style: mono.copyWith(
                                fontSize: 10,
                                letterSpacing: 1.2,
                                color: const Color(0xFF6B6258),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const _PerforatedLine(),
                          const SizedBox(height: 10),
                          _ReceiptMetaRow(label: 'MERCHANT', value: b.title.toUpperCase(), mono: mono),
                          _ReceiptMetaRow(
                            label: 'DATE',
                            value: DateFormat('dd MMM yyyy · HH:mm').format(b.billDate),
                            mono: mono,
                          ),
                          _ReceiptMetaRow(label: 'PAID BY', value: b.paidBy.toUpperCase(), mono: mono),
                          _ReceiptMetaRow(label: 'MODE', value: '${b.splitMode.toUpperCase()} SPLIT', mono: mono),
                          const SizedBox(height: 10),
                          const _PerforatedLine(),
                          const SizedBox(height: 10),

                          // Column Header
                          Row(
                            children: [
                              SizedBox(
                                width: 32,
                                child: Text('QTY', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              ),
                              Expanded(
                                child: Text('DESCRIPTION', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
                              ),
                              Text('AMT', style: mono.copyWith(fontSize: 10.5, fontWeight: FontWeight.bold)),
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
                                        const SizedBox(width: 8),
                                        Text(
                                          _money(item.amount),
                                          style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                    if (item.assignedTo.isNotEmpty && b.splitMode == 'items')
                                      Padding(
                                        padding: const EdgeInsets.only(left: 32, top: 1),
                                        child: Text(
                                          '↳ ${item.assignedTo.join(', ')}',
                                          style: mono.copyWith(fontSize: 10, color: const Color(0xFF7B7065)),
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
                                  Text(_money(b.effectiveSubtotal), style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),

                          const SizedBox(height: 6),
                          const _PerforatedLine(),
                          const SizedBox(height: 8),
                          _ReceiptSummaryRow(label: 'SUBTOTAL', value: _money(b.effectiveSubtotal), mono: mono),
                          if (b.tax > 0) _ReceiptSummaryRow(label: 'TAX / GST', value: _money(b.tax), mono: mono),
                          if (b.tip > 0) _ReceiptSummaryRow(label: 'TIP / SERVICE', value: _money(b.tip), mono: mono),
                          if (b.discount > 0)
                            _ReceiptSummaryRow(label: 'DISCOUNT', value: '-${_money(b.discount)}', mono: mono),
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
                                      border: Border.all(
                                        color: isPayer || s.settled
                                            ? const Color(0xFF2E6F40)
                                            : const Color(0xFF8E2433),
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: Text(
                                      badgeText,
                                      style: mono.copyWith(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                        color: isPayer || s.settled
                                            ? const Color(0xFF2E6F40)
                                            : const Color(0xFF8E2433),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(_money(s.amount), style: mono.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 14),
                          if (widget.upiId.trim().isNotEmpty && b.grandTotal > 0 && b.paidBy == 'You') ...[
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
                                          border: Border.all(color: const Color(0xFFDCD3C4)),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: QrImageView(
                                          data: upiUri,
                                          size: 98,
                                          backgroundColor: Colors.white,
                                          eyeStyle: const QrEyeStyle(
                                            eyeShape: QrEyeShape.square,
                                            color: Color(0xFF1A1714),
                                          ),
                                          dataModuleStyle: const QrDataModuleStyle(
                                            dataModuleShape: QrDataModuleShape.square,
                                            color: Color(0xFF1A1714),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Center(
                                      child: Text(
                                        'SCAN TO PAY · ${widget.upiId.trim()}',
                                        style: mono.copyWith(fontSize: 9.5, fontWeight: FontWeight.bold, color: const Color(0xFF1A1714)),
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
                              style: mono.copyWith(fontSize: 9.5, color: const Color(0xFF6B6258)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Floating action bar below the paper receipt
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF171412) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: isDark ? const Color(0xFF2B2521) : const Color(0xFFE6DFD4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.secondary,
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
                    tooltip: 'Share Paper Bill Image',
                    onPressed: _busy ? null : () => _shareReceiptImage(),
                    icon: const Icon(LucideIcons.share2, size: 16),
                  ),
                  const SizedBox(width: 4),
                  IconButton.outlined(
                    tooltip: 'Copy Receipt Text',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _plainReceiptText()));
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

  const _ReceiptMetaRow({required this.label, required this.value, required this.mono});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text('$label:', style: mono.copyWith(fontSize: 10.5, color: const Color(0xFF6B6258))),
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

  const _ReceiptSummaryRow({required this.label, required this.value, required this.mono});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: mono.copyWith(fontSize: 11.5, color: const Color(0xFF544D45))),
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
                (_) => Container(width: 4, height: 1, color: const Color(0xFFB5AA9B)),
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
    final paint = Paint()..color = const Color(0xFF2B2520);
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
