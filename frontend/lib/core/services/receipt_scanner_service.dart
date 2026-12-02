import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../enterprise/sanctuary_logger.dart';
import '../state/sanctuary_state.dart';
import 'ai_financial_service.dart';
import 'groq_ai_service.dart';

class ScannedReceipt {
  final String merchant;
  final String category;
  final List<BillLineItem> items;
  final double subtotal;
  final double tax;
  final double tip;
  final double discount;
  final double total;
  final String rawText;
  final String imagePath;
  final DateTime? detectedDate;

  const ScannedReceipt({
    required this.merchant,
    required this.category,
    required this.items,
    required this.subtotal,
    required this.tax,
    required this.tip,
    required this.discount,
    required this.total,
    required this.rawText,
    this.imagePath = '',
    this.detectedDate,
  });

  bool get hasItems => items.isNotEmpty || total > 0;
}

/// On-device receipt OCR scanner (via Android ML Kit MethodChannel) + structured
/// line-item, tax, tip, discount, and merchant parser with optional cloud AI refinement.
class ReceiptScannerService {
  static final ReceiptScannerService _instance = ReceiptScannerService._internal();
  factory ReceiptScannerService() => _instance;
  ReceiptScannerService._internal();

  static const MethodChannel _scannerChannel = MethodChannel('notteodo/scanner');

  /// Extracts text from an image at [imagePath] on Android. Returns empty string on
  /// unsupported platforms or if no text is detected.
  Future<String> extractTextFromImage(String imagePath) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return '';
    try {
      final text = await _scannerChannel.invokeMethod<String>('scanText', {'path': imagePath});
      return text?.trim() ?? '';
    } catch (e) {
      SanctuaryLogger().warn('ReceiptScanner', 'OCR channel unavailable: $e');
      return '';
    }
  }

  /// Scans [imagePath] with on-device OCR and parses itemized bill entries.
  Future<ScannedReceipt> scanImage({
    required String imagePath,
    String? fileName,
  }) async {
    final raw = await extractTextFromImage(imagePath);
    if (raw.isNotEmpty) {
      return parseReceiptText(raw, imagePath: imagePath);
    }
    // Fallback heuristic if OCR returned empty text (e.g. blurry photo or non-Android).
    final fallbackHint = (fileName ?? imagePath.split(RegExp(r'[/\\]')).last)
        .replaceAll(RegExp(r'\.[^.]+$'), '')
        .replaceAll(RegExp(r'[_-]+'), ' ');
    final parsed = await AiFinancialService().parseNaturalLanguageExpense(fallbackHint);
    return ScannedReceipt(
      merchant: parsed.title.isNotEmpty && parsed.title != 'Expense' ? parsed.title : 'Scanned Receipt',
      category: parsed.category,
      items: parsed.amount > 0
          ? [BillLineItem(id: newId(), title: parsed.title, amount: parsed.amount)]
          : const [],
      subtotal: parsed.amount,
      tax: 0,
      tip: 0,
      discount: 0,
      total: parsed.amount,
      rawText: '',
      imagePath: imagePath,
    );
  }

  /// Parses raw OCR text or pasted itemized receipt text into structured bill items.
  Future<ScannedReceipt> parseReceiptText(
    String rawText, {
    String imagePath = '',
  }) async {
    final heuristic = parseReceiptTextSync(rawText, imagePath: imagePath);

    // If cloud AI is enabled and signed in, ask Nodo to polish noisy OCR rows if needed.
    if (GroqAiService().isConfigured && rawText.trim().length >= 12) {
      try {
        final prompt = '''Parse this receipt OCR text into strict JSON. Preserve exact item prices and totals.
Available categories: ${AiFinancialService.standardCategories.join(', ')}.
Return ONLY JSON:
{
  "merchant": string,
  "category": string,
  "tax": number,
  "tip": number,
  "discount": number,
  "total": number,
  "items": [{"title": string, "quantity": integer, "amount": number}]
}

Receipt text:
$rawText''';
        final aiResult = await GroqAiService().ask(query: prompt, scope: 'Financial');
        String jsonStr = aiResult.answer.trim();
        final block = RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```').firstMatch(jsonStr);
        if (block != null) jsonStr = block.group(1) ?? jsonStr;
        final decoded = jsonDecode(jsonStr);
        if (decoded is Map<String, dynamic>) {
          final parsedItems = <BillLineItem>[];
          if (decoded['items'] is List) {
            for (final entry in decoded['items'] as List) {
              if (entry is! Map) continue;
              final name = entry['title']?.toString().trim() ?? '';
              final qty = (entry['quantity'] as num?)?.toInt() ?? 1;
              final amt = double.tryParse(entry['amount']?.toString() ?? '') ?? 0;
              if (name.isNotEmpty && amt > 0) {
                parsedItems.add(BillLineItem(
                  id: newId(),
                  title: name,
                  quantity: qty.clamp(1, 99),
                  amount: amt,
                ));
              }
            }
          }
          final tax = (decoded['tax'] as num?)?.toDouble() ?? heuristic.tax;
          final tip = (decoded['tip'] as num?)?.toDouble() ?? heuristic.tip;
          final discount = (decoded['discount'] as num?)?.toDouble() ?? heuristic.discount;
          final itemsSub = parsedItems.fold<double>(0, (s, e) => s + e.amount);
          final total = (decoded['total'] as num?)?.toDouble() ??
              (itemsSub > 0 ? itemsSub + tax + tip - discount : heuristic.total);
          final merchant = decoded['merchant']?.toString().trim() ?? '';
          final cat = decoded['category']?.toString() ?? heuristic.category;
          final matchedCat = AiFinancialService.standardCategories.firstWhere(
            (c) => c.toLowerCase() == cat.toLowerCase(),
            orElse: () => heuristic.category,
          );
          if (parsedItems.isNotEmpty || total > 0) {
            return ScannedReceipt(
              merchant: merchant.isNotEmpty ? merchant : heuristic.merchant,
              category: matchedCat,
              items: parsedItems.isNotEmpty ? parsedItems : heuristic.items,
              subtotal: itemsSub > 0 ? itemsSub : heuristic.subtotal,
              tax: tax,
              tip: tip,
              discount: discount,
              total: total > 0 ? total : heuristic.total,
              rawText: rawText,
              imagePath: imagePath,
              detectedDate: heuristic.detectedDate,
            );
          }
        }
      } catch (e) {
        SanctuaryLogger().warn('ReceiptScanner', 'AI receipt polish skipped: $e');
      }
    }

    return heuristic;
  }

  /// Deterministic offline line-by-line parser for receipts, invoices, and bills.
  static ScannedReceipt parseReceiptTextSync(
    String rawText, {
    String imagePath = '',
  }) {
    final lines = rawText
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.replaceAll(RegExp(r'\s{2,}'), '  ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      return ScannedReceipt(
        merchant: 'Scanned Bill',
        category: 'General',
        items: const [],
        subtotal: 0,
        tax: 0,
        tip: 0,
        discount: 0,
        total: 0,
        rawText: rawText,
        imagePath: imagePath,
      );
    }

    String merchant = '';
    for (final line in lines.take(5)) {
      final lower = line.toLowerCase();
      if (RegExp(r'^(tax invoice|receipt|bill|gstin|phone|tel|date|time|invoice|order|table|qty)').hasMatch(lower)) {
        continue;
      }
      if (RegExp(r'^\d[\d\s\-/:.+]+$').hasMatch(line)) continue;
      if (line.length >= 3 && RegExp(r'[A-Za-z]').hasMatch(line)) {
        merchant = line.replaceAll(RegExp(r'[^\w\s&.\x27-]'), '').trim();
        if (merchant.length >= 2) break;
      }
    }
    if (merchant.isEmpty) merchant = 'Scanned Bill';

    final amountAtEndRe = RegExp(
      r'^(.*?)\s*(?:₹|\$|€|£|Rs\.?|INR)?\s*(-?\d{1,3}(?:,\d{3})*(?:\.\d{1,2})|-?\d+(?:\.\d{1,2})?)\s*$',
      caseSensitive: false,
    );
    final qtyPrefixRe = RegExp(r'^(\d+)\s*[xX×]\s+(.+)$');
    final qtyMidRe = RegExp(r'^(.+?)\s+(?:x|qty:?)\s*(\d+)$', caseSensitive: false);

    double parsedSubtotal = 0;
    double tax = 0;
    double tip = 0;
    double discount = 0;
    double grandTotal = 0;
    final items = <BillLineItem>[];

    for (final line in lines) {
      final lower = line.toLowerCase();
      // Skip metadata numbers like GSTIN, invoice ID, phone numbers, dates without decimal prices.
      if (lower.contains('gstin') ||
          lower.contains('phone') ||
          lower.contains('tel:') ||
          lower.contains('mob:') ||
          lower.contains('bill no') ||
          lower.contains('invoice no') ||
          lower.contains('order #') ||
          lower.contains('pin:')) {
        continue;
      }

      final match = amountAtEndRe.firstMatch(line);
      if (match == null) continue;
      var label = (match.group(1) ?? '').trim();
      final numRaw = (match.group(2) ?? '').replaceAll(',', '');
      final value = double.tryParse(numRaw);
      if (value == null) continue;
      if (label.isEmpty && value <= 0) continue;

      // Ignore obvious trailing 4-digit years or long integer IDs when label lacks price cues.
      if (!numRaw.contains('.') && value > 100000) continue;

      final labelLower = label.toLowerCase();
      if (RegExp(r'\b(grand\s*total|net\s*amount|net\s*payable|amount\s*due|balance\s*due|total\s*payable|to\s*pay|^total$)\b')
          .hasMatch(labelLower)) {
        if (value > 0) grandTotal = value;
        continue;
      }
      if (RegExp(r'\b(sub\s*-?\s*total|item\s*total|taxable)\b').hasMatch(labelLower)) {
        if (value > 0) parsedSubtotal = value;
        continue;
      }
      if (RegExp(r'\b(cgst|sgst|igst|gst|vat|tax|cess)\b').hasMatch(labelLower)) {
        if (value > 0) tax += value;
        continue;
      }
      if (RegExp(r'\b(tip|gratuity|service\s*charge|svc\s*chg)\b').hasMatch(labelLower)) {
        if (value > 0) tip += value;
        continue;
      }
      if (RegExp(r'\b(discount|promo|coupon|savings|less)\b').hasMatch(labelLower)) {
        discount += value.abs();
        continue;
      }
      if (RegExp(r'\b(cash|card|upi|change|tendered|paid|round\s*off)\b').hasMatch(labelLower)) {
        continue;
      }

      if (value <= 0 || label.isEmpty) continue;
      if (RegExp(r'^\d{1,2}[:/\-]\d{1,2}').hasMatch(label)) continue;

      int qty = 1;
      final pfx = qtyPrefixRe.firstMatch(label);
      if (pfx != null) {
        qty = (int.tryParse(pfx.group(1)!) ?? 1).clamp(1, 99);
        label = pfx.group(2)!.trim();
      } else {
        final mid = qtyMidRe.firstMatch(label);
        if (mid != null) {
          label = mid.group(1)!.trim();
          qty = (int.tryParse(mid.group(2)!) ?? 1).clamp(1, 99);
        }
      }

      // Clean trailing currency markers / unit column remnants left inside label.
      label = label.replaceAll(RegExp(r'[\s\-:]+$'), '').trim();
      if (label.isEmpty || !RegExp(r'[A-Za-z]').hasMatch(label)) continue;

      items.add(BillLineItem(
        id: newId(),
        title: label,
        quantity: qty,
        amount: value,
      ));
    }

    final itemsSum = items.fold<double>(0, (s, item) => s + item.amount);
    final effectiveSub = itemsSum > 0 ? itemsSum : parsedSubtotal;
    final computedTotal = (effectiveSub + tax + tip - discount).clamp(0.0, double.infinity);
    final finalTotal = grandTotal > 0 ? grandTotal : computedTotal;

    // Infer category cleanly from full OCR text.
    final cat = _inferCategory('$merchant\n$rawText');

    return ScannedReceipt(
      merchant: merchant,
      category: cat,
      items: items,
      subtotal: effectiveSub,
      tax: tax,
      tip: tip,
      discount: discount,
      total: finalTotal,
      rawText: rawText,
      imagePath: imagePath,
      detectedDate: _extractDate(rawText),
    );
  }

  static String _inferCategory(String text) {
    final l = text.toLowerCase();
    if (l.contains('cafe') ||
        l.contains('coffee') ||
        l.contains('restaurant') ||
        l.contains('bistro') ||
        l.contains('kitchen') ||
        l.contains('bar') ||
        l.contains('pizza') ||
        l.contains('bakery') ||
        l.contains('zomato') ||
        l.contains('swiggy') ||
        l.contains('starbucks') ||
        l.contains('dining')) {
      return 'Food & Dining';
    }
    if (l.contains('hotel') ||
        l.contains('resort') ||
        l.contains('airlines') ||
        l.contains('flight') ||
        l.contains('airbnb')) {
      return 'Travel & Stay';
    }
    if (l.contains('uber') ||
        l.contains('ola') ||
        l.contains('fuel') ||
        l.contains('petrol') ||
        l.contains('metro')) {
      return 'Transport';
    }
    if (l.contains('pharmacy') || l.contains('clinic') || l.contains('hospital') || l.contains('med')) {
      return 'Health';
    }
    if (l.contains('book') || l.contains('stationery') || l.contains('academy')) {
      return 'Study & Books';
    }
    if (l.contains('electricity') || l.contains('water') || l.contains('broadband') || l.contains('internet')) {
      return 'Bills';
    }
    return 'General';
  }

  static DateTime? _extractDate(String raw) {
    final iso = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b').firstMatch(raw);
    if (iso != null) {
      return DateTime.tryParse('${iso.group(1)}-${iso.group(2)!.padLeft(2, '0')}-${iso.group(3)!.padLeft(2, '0')}');
    }
    final dmy = RegExp(r'\b(\d{1,2})[-/](\d{1,2})[-/](20\d{2})\b').firstMatch(raw);
    if (dmy != null) {
      final d = int.tryParse(dmy.group(1)!);
      final m = int.tryParse(dmy.group(2)!);
      final y = int.tryParse(dmy.group(3)!);
      if (d != null && m != null && y != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }
}
