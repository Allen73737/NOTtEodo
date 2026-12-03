import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../state/app_settings.dart';
import '../state/sanctuary_state.dart';

/// Selected device contact returned via Android ACTION_PICK (no READ_CONTACTS permission required).
class PickedContact {
  final String name;
  final String phone;

  const PickedContact({required this.name, this.phone = ''});
}

/// Privacy-preserving OS contact picker bridge.
class DeviceContactsPicker {
  DeviceContactsPicker._();

  static const MethodChannel _channel = MethodChannel('notteodo/contacts');

  /// Opens the native Android contact picker and returns the chosen contact's display name & phone,
  /// or null if cancelled or unsupported on the current platform.
  static Future<PickedContact?> pickContact() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('pickContact');
      if (raw is Map) {
        final name = (raw['name']?.toString() ?? '').trim();
        final phone = (raw['phone']?.toString() ?? '').trim();
        if (name.isNotEmpty) {
          return PickedContact(name: name, phone: phone);
        }
      }
    } catch (_) {}
    return null;
  }
}

/// Saved group of recurring bill-split participants (e.g. "Flatmates", "Office Lunch").
class SplitSquad {
  final String id;
  final String name;
  final List<String> members;

  const SplitSquad({
    required this.id,
    required this.name,
    required this.members,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'members': members,
      };

  factory SplitSquad.fromJson(Map<String, dynamic> json) => SplitSquad(
        id: json['id']?.toString() ?? newId(),
        name: (json['name']?.toString() ?? 'Group').trim(),
        members: (json['members'] as List?)
                ?.map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList() ??
            const [],
      );
}

/// UPI deep link & shareable split-bill message builder.
class SplitShareFormatter {
  SplitShareFormatter._();

  /// Builds a standard NPCI `upi://pay` URI for instant GPay / PhonePe / Paytm settlement.
  static String buildUpiUri({
    required String upiId,
    required String payeeName,
    required double amount,
    required String note,
    String currencyCode = 'INR',
  }) {
    final cleanUpi = upiId.trim();
    if (cleanUpi.isEmpty || amount <= 0) return '';
    final cleanName = payeeName.trim().isEmpty ? 'Friend' : payeeName.trim();
    final cleanNote = note.trim().isEmpty ? 'Split Bill' : note.trim();
    final query = Uri(queryParameters: {
      'pa': cleanUpi,
      'pn': cleanName,
      'am': amount.toStringAsFixed(2),
      'cu': currencyCode,
      'tn': cleanNote,
    }).query;
    return 'upi://pay?$query';
  }

  /// Generates a clean, WhatsApp/chat-ready breakdown for a full [SplitBillRecord]
  /// or for a single participant ([forPerson]).
  static String buildShareMessage(
    SplitBillRecord bill,
    String symbol, {
    String upiId = '',
    String payeeName = '',
    String? forPerson,
  }) {
    String money(double v) => formatMoney(v, symbol, decimals: v == v.roundToDouble() ? 0 : 2);
    final buf = StringBuffer();
    final cleanUpi = upiId.trim();

    if (forPerson != null && forPerson.trim().isNotEmpty) {
      final target = bill.shares.where((s) => s.name.toLowerCase() == forPerson.trim().toLowerCase()).firstOrNull;
      final amt = target?.amount ?? 0;
      buf.writeln('Hey ${target?.name ?? forPerson}, here is your share for *${bill.title}* (${DateFormat('dd MMM yyyy').format(bill.billDate)}):');
      buf.writeln('Amount due to ${bill.paidBy}: *${money(amt)}*');
      if (bill.splitMode == 'items' && bill.items.isNotEmpty) {
        final theirItems = bill.items.where(
          (i) => i.assignedTo.isEmpty || i.assignedTo.any((a) => a.toLowerCase() == forPerson.trim().toLowerCase()),
        );
        if (theirItems.isNotEmpty) {
          buf.writeln('Items:');
          for (final item in theirItems) {
            buf.writeln('• ${item.quantity}x ${item.title} (${money(item.amount)})');
          }
        }
      }
      if (cleanUpi.isNotEmpty && amt > 0 && bill.paidBy == 'You') {
        final upiUri = buildUpiUri(
          upiId: cleanUpi,
          payeeName: payeeName.isNotEmpty ? payeeName : 'NOTtEodo',
          amount: amt,
          note: bill.title,
        );
        buf.writeln('\nPay via UPI ID: $cleanUpi');
        if (upiUri.isNotEmpty) buf.writeln('Direct UPI Link: $upiUri');
      }
      return buf.toString().trim();
    }

    buf.writeln('*${bill.title}* · Split Bill (${DateFormat('dd MMM yyyy').format(bill.billDate)})');
    buf.writeln('Total: *${money(bill.grandTotal)}* · Paid by: ${bill.paidBy}');
    if (bill.items.isNotEmpty) {
      buf.writeln('');
      for (final item in bill.items) {
        final who = item.assignedTo.isEmpty ? 'All' : item.assignedTo.join(', ');
        buf.writeln('• ${item.quantity}x ${item.title} — ${money(item.amount)} ($who)');
      }
    }
    buf.writeln('');
    buf.writeln('Split Breakdown:');
    for (final s in bill.shares) {
      final status = s.name == bill.paidBy
          ? 'Paid'
          : (s.settled ? 'Settled ✓' : 'Owes ${bill.paidBy}');
      buf.writeln('- ${s.name}: ${money(s.amount)} ($status)');
    }
    if (cleanUpi.isNotEmpty && bill.paidBy == 'You') {
      buf.writeln('\nPay via UPI ID: $cleanUpi');
    }
    return buf.toString().trim();
  }

  /// Reminder text for an aggregated net balance with [personName].
  static String buildNetReminderMessage({
    required String personName,
    required double netOwedToYou,
    required String symbol,
    String upiId = '',
    String payeeName = '',
    List<String> references = const [],
  }) {
    String money(double v) => formatMoney(v, symbol, decimals: v == v.roundToDouble() ? 0 : 2);
    final buf = StringBuffer()
      ..writeln('Hey $personName, quick balance reminder: total open balance owed to me is *${money(netOwedToYou)}*.');
    if (references.isNotEmpty) {
      buf.writeln('Includes: ${references.take(4).join(', ')}');
    }
    final cleanUpi = upiId.trim();
    if (cleanUpi.isNotEmpty && netOwedToYou > 0) {
      final link = buildUpiUri(
        upiId: cleanUpi,
        payeeName: payeeName.isNotEmpty ? payeeName : 'NOTtEodo',
        amount: netOwedToYou,
        note: 'Settlement',
      );
      buf.writeln('UPI ID: $cleanUpi');
      if (link.isNotEmpty) buf.writeln('Pay link: $link');
    }
    return buf.toString().trim();
  }
}

/// Consolidated balance per person across open IOUs and unpaid split bills.
class PersonNetBalance {
  final String name;
  final double netAmount; // > 0 => person owes You; < 0 => You owe person
  final int openSettlementCount;
  final int openBillShareCount;
  final List<String> billTitles;

  const PersonNetBalance({
    required this.name,
    required this.netAmount,
    required this.openSettlementCount,
    required this.openBillShareCount,
    this.billTitles = const [],
  });

  int get totalOpenItems => openSettlementCount + openBillShareCount;
}

class NetPersonLedgerCalculator {
  NetPersonLedgerCalculator._();

  /// Computes per-person net balances without double-counting split bills that already logged IOUs.
  static List<PersonNetBalance> compute({
    required List<SettlementItem> settlements,
    required List<SplitBillRecord> splitBills,
  }) {
    final map = <String, _PersonAccumulator>{};
    final trackedBillIds = <String>{
      for (final s in settlements)
        if (s.splitBillId != null && s.splitBillId!.isNotEmpty) s.splitBillId!,
    };

    _PersonAccumulator accFor(String rawName) {
      final key = rawName.trim().toLowerCase();
      return map.putIfAbsent(key, () => _PersonAccumulator(rawName.trim()));
    }

    for (final s in settlements) {
      if (s.settled) continue;
      final amt = s.value;
      if (amt <= 0) continue;
      final fromMe = s.from.trim().toLowerCase() == 'you';
      final toMe = s.to.trim().toLowerCase() == 'you';
      if (toMe && !fromMe && s.from.trim().isNotEmpty) {
        final a = accFor(s.from);
        a.net += amt;
        a.iouCount++;
      } else if (fromMe && !toMe && s.to.trim().isNotEmpty) {
        final a = accFor(s.to);
        a.net -= amt;
        a.iouCount++;
      }
    }

    for (final bill in splitBills) {
      if (trackedBillIds.contains(bill.id)) continue;
      final payer = bill.paidBy.trim();
      final payerIsYou = payer.toLowerCase() == 'you';

      if (payerIsYou) {
        for (final share in bill.shares) {
          if (share.settled || share.name.trim().toLowerCase() == 'you' || share.amount <= 0) continue;
          final a = accFor(share.name);
          a.net += share.amount;
          a.billCount++;
          a.titles.add(bill.title);
        }
      } else if (payer.isNotEmpty) {
        final yourShare = bill.shares.where((s) => s.name.trim().toLowerCase() == 'you').firstOrNull;
        if (yourShare != null && !yourShare.settled && yourShare.amount > 0) {
          final a = accFor(payer);
          a.net -= yourShare.amount;
          a.billCount++;
          a.titles.add(bill.title);
        }
      }
    }

    final result = [
      for (final a in map.values)
        if (a.net.abs() >= 0.01 || a.iouCount > 0 || a.billCount > 0)
          PersonNetBalance(
            name: a.displayName,
            netAmount: a.net,
            openSettlementCount: a.iouCount,
            openBillShareCount: a.billCount,
            billTitles: a.titles.toList(),
          ),
    ]..sort((a, b) => b.netAmount.abs().compareTo(a.netAmount.abs()));

    return result;
  }
}

class _PersonAccumulator {
  final String displayName;
  double net = 0;
  int iouCount = 0;
  int billCount = 0;
  final Set<String> titles = {};
  _PersonAccumulator(this.displayName);
}

/// Supported foreign-exchange currency preset with approximate baseline rate to INR (1 unit in INR).
class CurrencyPreset {
  final String code;
  final String symbol;
  final double rateInInr;

  const CurrencyPreset(this.code, this.symbol, this.rateInInr);
}

class CurrencyFxHelper {
  CurrencyFxHelper._();

  static const List<CurrencyPreset> presets = [
    CurrencyPreset('INR', '₹', 1.0),
    CurrencyPreset('USD', r'$', 84.5),
    CurrencyPreset('EUR', '€', 91.2),
    CurrencyPreset('GBP', '£', 107.0),
    CurrencyPreset('AED', 'د.إ', 23.0),
    CurrencyPreset('SGD', 'S\$', 63.0),
    CurrencyPreset('JPY', '¥', 0.56),
  ];

  static CurrencyPreset byCode(String code) {
    final up = code.trim().toUpperCase();
    return presets.firstWhere((c) => c.code == up, orElse: () => presets.first);
  }

  static CurrencyPreset bySymbol(String symbol) {
    return presets.firstWhere((c) => c.symbol == symbol.trim(), orElse: () => presets.first);
  }

  /// Default conversion multiplier from [fromCode] to target currency with symbol [toSymbol].
  static double defaultRate({required String fromCode, required String toSymbol}) {
    final from = byCode(fromCode);
    final to = bySymbol(toSymbol);
    if (from.code == to.code) return 1.0;
    return double.parse((from.rateInInr / to.rateInInr).toStringAsFixed(4));
  }

  static double convert({
    required double amount,
    required String fromCode,
    required String toSymbol,
    double? customRate,
  }) {
    final rate = customRate != null && customRate > 0
        ? customRate
        : defaultRate(fromCode: fromCode, toSymbol: toSymbol);
    return double.parse((amount * rate).toStringAsFixed(2));
  }
}

/// Deterministic Bank / UPI SMS & Notification parser.
class ParsedSmsTransaction {
  final double amount;
  final String currencyCode;
  final String merchant;
  final String paymentMethod;
  final String category;
  final DateTime? spentAt;

  const ParsedSmsTransaction({
    required this.amount,
    required this.currencyCode,
    required this.merchant,
    required this.paymentMethod,
    required this.category,
    this.spentAt,
  });

  bool get isValid => amount > 0;
}

class SmsTransactionParser {
  SmsTransactionParser._();

  static ParsedSmsTransaction parse(
    String rawText, {
    String fallbackCurrencyCode = 'INR',
    Map<String, String> learnedRules = const {},
  }) {
    final text = rawText.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) {
      return ParsedSmsTransaction(
        amount: 0,
        currencyCode: fallbackCurrencyCode,
        merchant: '',
        paymentMethod: 'UPI',
        category: 'General',
      );
    }

    // 1. Detect currency + amount
    String currency = fallbackCurrencyCode;
    final lower = text.toLowerCase();
    if (RegExp(r'(?:rs\.?|inr|₹)').hasMatch(lower)) {
      currency = 'INR';
    } else if (RegExp(r'(?:\busd\b|\$)').hasMatch(lower)) {
      currency = 'USD';
    } else if (RegExp(r'(?:\beur\b|€)').hasMatch(lower)) {
      currency = 'EUR';
    } else if (RegExp(r'(?:\bgbp\b|£)').hasMatch(lower)) {
      currency = 'GBP';
    } else if (RegExp(r'(?:\baed\b)').hasMatch(lower)) {
      currency = 'AED';
    } else if (RegExp(r'(?:\bjpy\b|¥)').hasMatch(lower)) {
      currency = 'JPY';
    }

    double amount = 0;
    final debitAmtMatch = RegExp(
      r'(?:debited(?:\s+by|\s+for|\s+with)?|spent|paid|sent|charged|purchase\s+of|txn\s+of)\s*(?:rs\.?|inr|usd|eur|gbp|aed|jpy|₹|\$|€|£|¥)?\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    final symAmtMatch = RegExp(
      r'(?:rs\.?|inr|usd|eur|gbp|aed|₹|\$|€|£)\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    final genericAmtMatch = RegExp(r'\b([\d,]+\.\d{1,2})\b').firstMatch(text);

    final matchStr = (debitAmtMatch ?? symAmtMatch ?? genericAmtMatch)?.group(1);
    if (matchStr != null) {
      amount = double.tryParse(matchStr.replaceAll(',', '')) ?? 0;
    }

    // 2. Payment Method
    String paymentMethod = 'UPI';
    if (RegExp(r'\b(upi|vpa|gpay|google\s*pay|phonepe|paytm|bhim)\b', caseSensitive: false).hasMatch(text)) {
      paymentMethod = 'UPI';
    } else if (RegExp(r'\b(card|visa|mastercard|rupay|amex|debit\s*card|credit\s*card|pos)\b', caseSensitive: false).hasMatch(text)) {
      paymentMethod = 'Card';
    } else if (RegExp(r'\b(neft|imps|rtgs|netbanking|a/c|acct|bank)\b', caseSensitive: false).hasMatch(text)) {
      paymentMethod = 'Bank';
    } else if (RegExp(r'\b(cash|atm)\b', caseSensitive: false).hasMatch(text)) {
      paymentMethod = 'Cash';
    } else if (RegExp(r'\b(wallet|amazon\s*pay|apple\s*pay)\b', caseSensitive: false).hasMatch(text)) {
      paymentMethod = 'Wallet';
    }

    // 3. Merchant Extraction
    String merchant = '';
    final merchantPatterns = [
      RegExp(r'\b(?:at|to|towards|for|merchant)\s+([A-Za-z0-9&._\- ]{2,34}?)(?=\s+(?:on|via|ref|upi|avl|bal|using|from|not|\d{2}[-/]|$|\.))', caseSensitive: false),
      RegExp(r'VPA\s+([A-Za-z0-9._-]+)@', caseSensitive: false),
    ];
    for (final p in merchantPatterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        final candidate = (m.group(1) ?? '').trim();
        if (candidate.isNotEmpty &&
            !RegExp(r'^(?:a/c|account|xx+\d+|\d+|bank)$', caseSensitive: false).hasMatch(candidate)) {
          merchant = candidate;
          break;
        }
      }
    }
    if (merchant.isEmpty) {
      merchant = text
          .replaceAll(RegExp(r'(?:debited|credited|spent|paid|rs\.?|inr|upi|ref\s*no\.?\s*\d+|avl\s*bal.*)', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'[\d,]+(?:\.\d{1,2})?'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (merchant.length > 32) merchant = merchant.substring(0, 32).trim();
    }
    if (merchant.isNotEmpty) {
      merchant = merchant[0].toUpperCase() + merchant.substring(1);
    }

    // 4. Category: learned merchant rules first, then deterministic keywords
    String category = 'General';
    final mLower = merchant.toLowerCase();
    for (final entry in learnedRules.entries) {
      if (mLower.contains(entry.key.toLowerCase()) || lower.contains(entry.key.toLowerCase())) {
        category = entry.value;
        break;
      }
    }
    if (category == 'General') {
      if (RegExp(r'swiggy|zomato|starbucks|cafe|coffee|restaurant|dining|dinner|lunch|pizza|burger|bistro|bakery|food').hasMatch(lower)) {
        category = 'Food & Dining';
      } else if (RegExp(r'uber|ola|rapido|metro|fuel|petrol|diesel|shell|cab|flight|hotel|airbnb|indigo|irctc|makemytrip').hasMatch(lower)) {
        category = 'Travel & Stay';
      } else if (RegExp(r'zara|uniqlo|h&m|myntra|ajio|apparel|shirt|shoes|clothing').hasMatch(lower)) {
        category = 'Clothing';
      } else if (RegExp(r'book|kindle|course|udemy|coursera|stationery|tuition|study').hasMatch(lower)) {
        category = 'Study & Books';
      }
    }

    return ParsedSmsTransaction(
      amount: amount,
      currencyCode: currency,
      merchant: merchant.isEmpty ? 'Expense' : merchant,
      paymentMethod: paymentMethod,
      category: category,
    );
  }
}

enum EnvelopePaceStatus { onTrack, watchPace, overBudget }

/// Pace & projection calculator for a monthly budget envelope.
class EnvelopePaceMetrics {
  final double spent;
  final double allocated;
  final double percentUsed;
  final double monthElapsedFraction;
  final double projectedTotal;
  final double safeDailyAllowance;
  final EnvelopePaceStatus status;

  const EnvelopePaceMetrics({
    required this.spent,
    required this.allocated,
    required this.percentUsed,
    required this.monthElapsedFraction,
    required this.projectedTotal,
    required this.safeDailyAllowance,
    required this.status,
  });

  static EnvelopePaceMetrics compute({
    required double spent,
    required double allocated,
    DateTime? activeMonth,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final target = activeMonth ?? DateTime(clock.year, clock.month);
    final daysInMonth = DateTime(target.year, target.month + 1, 0).day;
    final isCurrentMonth = target.year == clock.year && target.month == clock.month;
    final isPastMonth = target.year < clock.year || (target.year == clock.year && target.month < clock.month);

    final dayOfMonth = isCurrentMonth ? clock.day.clamp(1, daysInMonth) : (isPastMonth ? daysInMonth : 1);
    final elapsedFraction = (dayOfMonth / daysInMonth).clamp(0.05, 1.0);
    final remainingDays = isCurrentMonth ? ((daysInMonth - dayOfMonth) + 1) : (isPastMonth ? 0 : daysInMonth);
    final remaining = (allocated - spent).clamp(0.0, double.infinity);
    final safeDaily = remainingDays > 0 ? remaining / remainingDays : 0.0;
    final projected = isCurrentMonth ? (spent / elapsedFraction) : spent;
    final pctUsed = allocated > 0 ? (spent / allocated).clamp(0.0, 10.0) : 0.0;

    EnvelopePaceStatus status;
    if (spent > allocated) {
      status = EnvelopePaceStatus.overBudget;
    } else if (isCurrentMonth && spent > 0 && (pctUsed > elapsedFraction + 0.12 || pctUsed >= 0.85)) {
      status = EnvelopePaceStatus.watchPace;
    } else {
      status = EnvelopePaceStatus.onTrack;
    }

    return EnvelopePaceMetrics(
      spent: spent,
      allocated: allocated,
      percentUsed: pctUsed,
      monthElapsedFraction: elapsedFraction,
      projectedTotal: projected,
      safeDailyAllowance: safeDaily,
      status: status,
    );
  }
}
