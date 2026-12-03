import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/services/expense_intelligence_service.dart';
import 'package:notteodo/core/state/app_settings.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/core/widgets/entry_editor.dart';
import 'package:notteodo/features/expenses/presentation/bill_splitter_sheet.dart';
import 'package:notteodo/features/expenses/presentation/expenses_screen.dart';
import 'package:notteodo/features/expenses/presentation/paper_receipt_sheet.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  group('Expense Intelligence Service Unit Tests', () {
    test('SplitShareFormatter builds valid UPI URI and personalized share message', () {
      final uri = SplitShareFormatter.buildUpiUri(
        upiId: 'allen@okicici',
        payeeName: 'Allen',
        amount: 640.5,
        note: 'Dinner at Toscano',
      );
      expect(uri, startsWith('upi://pay?'));
      expect(uri, contains('pa=allen%40okicici'));
      expect(uri, contains('am=640.50'));

      final bill = SplitBillRecord(
        id: 'b1',
        title: 'Dinner at Toscano',
        paidBy: 'You',
        participants: const ['You', 'Sam'],
        splitMode: 'items',
        items: const [
          BillLineItem(id: 'i1', title: 'Pasta', amount: 800, assignedTo: ['Sam']),
          BillLineItem(id: 'i2', title: 'Salad', amount: 400, assignedTo: ['You']),
        ],
        shares: const [
          SplitParticipantShare(name: 'You', amount: 400, settled: true),
          SplitParticipantShare(name: 'Sam', amount: 800, settled: false),
        ],
      );
      final msg = SplitShareFormatter.buildShareMessage(
        bill,
        '₹',
        upiId: 'allen@okicici',
        payeeName: 'Allen',
        forPerson: 'Sam',
      );
      expect(msg, contains('Sam'));
      expect(msg, contains('₹800'));
      expect(msg, contains('1x Pasta'));
      expect(msg, isNot(contains('Salad')));
      expect(msg, contains('upi://pay?'));
    });

    test('NetPersonLedgerCalculator merges IOUs and standalone split bills without double-counting', () {
      final settlements = [
        const SettlementItem(id: 's1', from: 'Sam', to: 'You', amount: '500', splitBillId: 'bill_a'),
        const SettlementItem(id: 's2', from: 'You', to: 'Sam', amount: '120'),
        const SettlementItem(id: 's3', from: 'Alex', to: 'You', amount: '200', settled: true),
      ];
      final splitBills = [
        // Already linked via s1.splitBillId == 'bill_a' -> must NOT double-count!
        SplitBillRecord(
          id: 'bill_a',
          title: 'Lunch',
          paidBy: 'You',
          shares: const [
            SplitParticipantShare(name: 'You', amount: 500, settled: true),
            SplitParticipantShare(name: 'Sam', amount: 500, settled: false),
          ],
        ),
        // Standalone split bill -> should count!
        SplitBillRecord(
          id: 'bill_b',
          title: 'Coffee',
          paidBy: 'You',
          shares: const [
            SplitParticipantShare(name: 'You', amount: 150, settled: true),
            SplitParticipantShare(name: 'Sam', amount: 150, settled: false),
            SplitParticipantShare(name: 'Priya', amount: 150, settled: false),
          ],
        ),
      ];

      final net = NetPersonLedgerCalculator.compute(settlements: settlements, splitBills: splitBills);
      final sam = net.firstWhere((e) => e.name == 'Sam');
      final priya = net.firstWhere((e) => e.name == 'Priya');
      expect(sam.netAmount, closeTo(530.0, 0.01)); // 500 - 120 + 150
      expect(priya.netAmount, closeTo(150.0, 0.01));
      expect(net.where((e) => e.name == 'Alex'), isEmpty); // settled
    });

    test('SmsTransactionParser extracts amount, payment method, merchant, currency & learned rules', () {
      final upiSms = SmsTransactionParser.parse(
        'Rs. 450.00 debited from A/c XX4321 via UPI to Starbucks Coffee on 02-12-26 Ref 123456',
      );
      expect(upiSms.amount, 450.0);
      expect(upiSms.currencyCode, 'INR');
      expect(upiSms.paymentMethod, 'UPI');
      expect(upiSms.merchant, contains('Starbucks'));
      expect(upiSms.category, 'Food & Dining');

      final fxCard = SmsTransactionParser.parse(
        'Spent EUR 42.50 on Visa Card at Louvre Museum',
        learnedRules: const {'louvre': 'Travel & Stay'},
      );
      expect(fxCard.amount, 42.5);
      expect(fxCard.currencyCode, 'EUR');
      expect(fxCard.paymentMethod, 'Card');
      expect(fxCard.category, 'Travel & Stay');
    });

    test('CurrencyFxHelper & EnvelopePaceMetrics compute conversions and pace correctly', () {
      final inr = CurrencyFxHelper.convert(amount: 10, fromCode: 'USD', toSymbol: '₹');
      expect(inr, greaterThan(500));

      final onTrack = EnvelopePaceMetrics.compute(
        spent: 1000,
        allocated: 3000,
        activeMonth: DateTime(2026, 6),
        now: DateTime(2026, 6, 15), // 50% month elapsed, 33% spent
      );
      expect(onTrack.status, EnvelopePaceStatus.onTrack);
      expect(onTrack.safeDailyAllowance, greaterThan(100));

      final watch = EnvelopePaceMetrics.compute(
        spent: 2200,
        allocated: 3000,
        activeMonth: DateTime(2026, 6),
        now: DateTime(2026, 6, 10), // 33% elapsed, 73% spent -> high pace!
      );
      expect(watch.status, EnvelopePaceStatus.watchPace);
      expect(watch.projectedTotal, greaterThan(3000));
    });
  });

  group('Upgraded Expenses Widget Tests (360px @ 1.3x)', () {
    testWidgets('BillSplitterSheet supports batch names, squads & UPI handle without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(appSettingsProvider.notifier).setUpiProfile(upiId: 'allen@okicici');
      c.read(appSettingsProvider.notifier).upsertSplitSquadData(
            const SplitSquad(id: 'sq1', name: 'Flatmates', members: ['You', 'Sam', 'Alex']).toJson(),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const Scaffold(body: BillSplitterSheet()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Pick from Phone Contacts'), findsOneWidget);
      expect(find.text('Flatmates (3)'), findsOneWidget);
      expect(find.text('Share Split'), findsOneWidget);

      // Batch comma add via keyboard submit
      final friendField = find.widgetWithText(TextField, 'Add names (e.g. Sam, Alex)');
      await tester.ensureVisible(friendField);
      await tester.pump();
      await tester.enterText(friendField, 'Priya, Kabir');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Priya'), findsWidgets);
      expect(find.text('Kabir'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PaperReceiptDialog renders UPI QR code cleanly when UPI ID is provided', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final bill = SplitBillRecord(
        id: 'qr1',
        title: 'Cafe Noir',
        paidBy: 'You',
        subtotal: 600,
        participants: const ['You', 'Sam'],
        shares: const [
          SplitParticipantShare(name: 'You', amount: 300, settled: true),
          SplitParticipantShare(name: 'Sam', amount: 300, settled: false),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperReceiptDialog(
              bill: bill,
              currencySymbol: '₹',
              upiId: 'allen@okicici',
              payeeName: 'Allen',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.textContaining('SCAN TO PAY · allen@okicici'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExpensesScreen shows Net Person Balances and settles all in one tap', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(expensesProvider.notifier).addExpense(
            title: 'Museum Tickets',
            amount: 3800,
            category: 'Travel & Stay',
            originalCurrency: 'EUR',
            originalAmount: 42,
          );
      c.read(expensesProvider.notifier).addSettlement(from: 'Sam', to: 'You', amount: '400');
      c.read(splitBillsProvider.notifier).upsertBill(
            SplitBillRecord(
              id: 'sb1',
              title: 'Brunch',
              paidBy: 'You',
              shares: const [
                SplitParticipantShare(name: 'You', amount: 250, settled: true),
                SplitParticipantShare(name: 'Sam', amount: 250, settled: false),
              ],
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(
            home: Scaffold(body: ExpensesScreen()),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Receipts'), findsOneWidget);
      expect(find.text('Sam owes you'), findsOneWidget);
      expect(find.text('Settle All'), findsOneWidget);

      await tester.ensureVisible(find.text('Settle All'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Settle All'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Sam owes you'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('EntryEditor Expense mode supports Paste SMS, FX currency, Trip link & rule learning', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(travelProvider.notifier).addTrip(title: 'Kyoto Autumn', destination: 'Kyoto', flight: 'NH101');
      final kyotoTrip = c.read(travelProvider).first;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: EntryEditor(
                kind: EntryKind.expense,
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Paste SMS'), findsOneWidget);
      expect(find.text('Kyoto'), findsOneWidget);
      expect(find.text('INR ₹'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'Matcha Cafe');
      await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '10');

      // Select USD currency & Kyoto trip
      await tester.ensureVisible(find.byType(DropdownButton<String>));
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(r'USD $').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Kyoto'));
      await tester.tap(find.text('Kyoto'));
      await tester.pump();

      await tester.ensureVisible(find.text('Food & Dining'));
      await tester.tap(find.text('Food & Dining'));
      await tester.pump();

      await tester.ensureVisible(find.text('Save Expense'));
      await tester.tap(find.text('Save Expense'));
      await tester.pumpAndSettle();

      final saved = c.read(expensesProvider).expenses.single;
      expect(saved.title, 'Matcha Cafe');
      expect(saved.originalCurrency, 'USD');
      expect(saved.originalAmount, 10.0);
      expect(saved.amount, greaterThan(500));
      expect(saved.tripId, kyotoTrip.id);
      expect(UiPrefs.of(c.read(appSettingsProvider)).merchantRules['matcha cafe'], 'Food & Dining');
      expect(tester.takeException(), isNull);
    });
  });
}
