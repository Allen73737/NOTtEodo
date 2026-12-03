import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';
import 'package:notteodo/core/services/receipt_scanner_service.dart';
import 'package:notteodo/core/state/app_settings.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/core/utils/date_labels.dart';
import 'package:notteodo/core/widgets/atelier_ceremony_animations.dart';
import 'package:notteodo/core/widgets/media_source_sheet.dart';
import 'package:notteodo/core/widgets/sending_animation_overlay.dart';
import 'package:notteodo/features/expenses/presentation/bill_splitter_sheet.dart';
import 'package:notteodo/features/expenses/presentation/expenses_screen.dart';
import 'package:notteodo/features/expenses/presentation/paper_receipt_sheet.dart';
import 'package:notteodo/features/settings/presentation/look_and_feel_page.dart';

void main() {
  final monday = DateTime(2026, 11, 2); // a Monday

  group('habits', () {
    test('a counted habit is done once the target is reached', () {
      final n = HabitsNotifier();
      final h = n.addHabit(title: 'Water', time: '08:00 AM', target: 3, unit: 'glasses');
      expect(n.bump(h.id, on: monday), isFalse);
      expect(n.bump(h.id, on: monday), isFalse);
      expect(n.bump(h.id, on: monday), isTrue);
      final saved = n.state.single;
      expect(saved.countOn(monday), 3);
      expect(saved.isDoneOn(monday), isTrue);
      n.bump(h.id, by: -1, on: monday);
      expect(n.state.single.isDoneOn(monday), isFalse);
    });

    test('days it is not scheduled on, and skipped days, keep the streak alive', () {
      // Due Mon/Wed/Fri; done Mon and Wed, Thu is a rest day, Fri skipped.
      final h = HabitItem(
        id: 'h',
        title: 'Gym',
        time: '07:00 AM',
        weekdays: const {1, 3, 5},
        completedDays: {DateLabels.dayKey(monday), DateLabels.dayKey(monday.add(const Duration(days: 2)))},
        skippedDays: {DateLabels.dayKey(monday.add(const Duration(days: 4)))},
        createdAt: monday,
      );
      expect(h.streakAt(monday.add(const Duration(days: 5))), 2);
      expect(h.bestStreak, 2);
    });

    test('a missed due day breaks the streak', () {
      final h = HabitItem(
        id: 'h',
        title: 'Read',
        time: '09:00 PM',
        completedDays: {DateLabels.dayKey(monday)},
        createdAt: monday,
      );
      expect(h.streakAt(monday.add(const Duration(days: 2))), 0);
    });

    test('new fields round-trip through JSON and old rows still load', () {
      final h = HabitItem(id: 'h', title: 'Walk', time: '06:00 PM', target: 5, unit: 'km', weekdays: const {6, 7}, paused: true);
      final back = HabitItem.fromJson(h.toJson());
      expect([back.target, back.unit, back.weekdays, back.paused], [5, 'km', {6, 7}, true]);
      final legacy = HabitItem.fromJson({'id': 'x', 'title': 'Old', 'time': '08:00 AM', 'completedDays': []});
      expect([legacy.target, legacy.weekdays.isEmpty, legacy.paused], [1, true, false]);
    });
  });

  group('tasks', () {
    test('subtasks can be added, ticked and removed', () {
      final n = TasksNotifier();
      final t = n.addTask(title: 'Move house');
      n.addSubtask(t.id, 'Book van');
      n.addSubtask(t.id, 'Pack books');
      final sub = n.state.single.subtasks.first;
      n.toggleSubtask(t.id, sub.id);
      expect(n.state.single.subtasksDone, 1);
      n.removeSubtask(t.id, sub.id);
      expect(n.state.single.subtasks.map((s) => s.title), ['Pack books']);
      expect(TaskItem.fromJson(n.state.single.toJson()).subtasks.single.title, 'Pack books');
    });

    test('move to tomorrow keeps the time of day', () {
      final n = TasksNotifier();
      final t = n.addTask(title: 'Call', dueAt: DateTime(2026, 11, 2, 15, 30));
      n.moveToTomorrow(t.id, now: DateTime(2026, 11, 2, 18));
      expect(n.state.single.dueAt, DateTime(2026, 11, 3, 15, 30));
    });

    test('reordering a filtered subset leaves other items in their slots', () {
      final n = TasksNotifier();
      final c = n.addTask(title: 'c');
      final b = n.addTask(title: 'b');
      final a = n.addTask(title: 'a'); // state: a, b, c
      n.reorderSubset([c.id, a.id]); // drag c above a, b not visible
      expect(n.state.map((t) => t.title), ['c', 'b', 'a']);
      expect(b.title, 'b');
    });
  });

  group('expenses', () {
    test('a recurring expense gains one copy per missed month', () {
      final n = ExpensesNotifier();
      final rent = n.addExpense(title: 'Rent', amount: 1000, spentAt: DateTime(2026, 8, 31));
      n.setRecurring(rent.id, true);
      // Sep 30 (clamped to the month's last day) and Oct 31 are due by Nov 8; Nov 30 is not.
      expect(n.rollRecurring(DateTime(2026, 11, 8)), 2);
      final rents = n.state.expenses.where((e) => e.title == 'Rent').toList();
      expect(rents.map((e) => e.spentAt), [DateTime(2026, 10, 31), DateTime(2026, 9, 30), DateTime(2026, 8, 31)]);
      expect(rents.where((e) => e.recurring).length, 1);
      expect(rents.first.recurring, isTrue);
      expect(n.rollRecurring(DateTime(2026, 11, 8)), 0);
    });
  });

  group('wardrobe, shopping, travel, moodboard', () {
    test('wear log drives cost per wear', () {
      final n = WardrobeNotifier();
      final o = n.addOutfit(title: 'Linen suit');
      n.setCost(o.id, 300);
      n.toggleWorn(o.id, on: monday);
      n.toggleWorn(o.id, on: monday.add(const Duration(days: 1)));
      expect(n.state.single.costPerWear, 150);
      n.toggleWorn(o.id, on: monday);
      expect(n.state.single.timesWorn, 1);
    });

    test('shopping quantity multiplies the line total', () {
      final n = ShoppingNotifier();
      final i = n.addItem(name: 'Eggs', store: 'Market', price: 12);
      n.setQuantity(i.id, 6);
      expect(n.state.single.lineTotal, 72);
    });

    test('itinerary entries sort by day, undated last; trips know their days', () {
      final n = TravelNotifier();
      final t = n.addTrip(title: 'Lisbon', flight: '', destination: 'Lisbon', startDate: monday, endDate: monday.add(const Duration(days: 3)));
      n.addItineraryEntry(t.id, 'Pack snacks');
      n.addItineraryEntry(t.id, 'Tram 28', day: monday.add(const Duration(days: 1)));
      n.addItineraryEntry(t.id, 'Arrive', day: monday);
      expect(n.state.single.itinerary.map((e) => e.text), ['Arrive', 'Tram 28', 'Pack snacks']);
      expect(n.state.single.covers(monday.add(const Duration(days: 3))), isTrue);
      expect(n.state.single.covers(monday.add(const Duration(days: 4))), isFalse);
    });

    test('pins move between boards', () {
      final n = MoodboardNotifier();
      final p = n.addPin(title: 'Terracotta', imageUrl: '');
      expect(n.state.single.boardLabel, 'Unsorted');
      n.moveToBoard(p.id, ' Kitchen ');
      expect(MoodboardPin.fromJson(n.state.single.toJson()).board, 'Kitchen');
    });
  });

  group('expenses, receipt scanner, bill splitter & camera upload', () {
    test('receipt text parser extracts merchant, items, tax, tip, discount and total', () {
      const sampleReceipt = '''
BLUE TOKAI COFFEE ROASTERS
12-03-2026
2x Pour Over Coffee     480.00
Avocado Toast           320.00
Subtotal                800.00
GST 5%                   40.00
Tip                      60.00
Discount                -50.00
Grand Total             850.00
''';
      final parsed = ReceiptScannerService.parseReceiptTextSync(sampleReceipt);
      expect(parsed.merchant.toLowerCase(), contains('blue tokai'));
      expect(parsed.items.length, 2);
      expect(parsed.items.first.quantity, 2);
      expect(parsed.items.first.amount, 480.0);
      expect(parsed.tax, 40.0);
      expect(parsed.tip, 60.0);
      expect(parsed.discount, 50.0);
      expect(parsed.total, 850.0);
    });

    test('bill splitter computes equal, itemized, and custom shares accurately', () {
      final equal = BillSplitCalculator.computeShares(
        participants: const ['You', 'Asha', 'Rohan'],
        splitMode: 'equal',
        items: const [],
        manualSubtotal: 100.0,
        tax: 0,
        tip: 0,
        discount: 0,
        customShares: const {},
      );
      expect(equal.fold<double>(0, (s, e) => s + e.amount), closeTo(100.0, 0.02));
      expect(equal.length, 3);

      final items = [
        const BillLineItem(id: '1', title: 'Pasta', amount: 300, assignedTo: ['You', 'Asha']),
        const BillLineItem(id: '2', title: 'Steak', amount: 700, assignedTo: ['Rohan']),
      ];
      final itemized = BillSplitCalculator.computeShares(
        participants: const ['You', 'Asha', 'Rohan'],
        splitMode: 'items',
        items: items,
        manualSubtotal: 0,
        tax: 100,
        tip: 0,
        discount: 0,
        customShares: const {},
      );
      // Subtotal 1000 + 100 tax (10% extra): You 165, Asha 165, Rohan 770.
      final byName = {for (final s in itemized) s.name: s.amount};
      expect(byName['You'], closeTo(165.0, 0.02));
      expect(byName['Asha'], closeTo(165.0, 0.02));
      expect(byName['Rohan'], closeTo(770.0, 0.02));
    });

    test('SplitBillsNotifier & SavingsGoalsNotifier round-trip and update cleanly', () {
      final bills = SplitBillsNotifier();
      final bill = SplitBillRecord(
        id: 'b1',
        title: 'Dinner',
        participants: const ['You', 'Sam'],
        items: const [BillLineItem(id: 'i1', title: 'Pizza', amount: 600)],
        shares: const [
          SplitParticipantShare(name: 'You', amount: 300, settled: true),
          SplitParticipantShare(name: 'Sam', amount: 300, settled: false),
        ],
      );
      bills.upsertBill(bill);
      expect(bills.state.single.settled, isFalse);
      bills.toggleParticipantSettled('b1', 'Sam');
      expect(bills.state.single.settled, isTrue);
      final restoredBill = SplitBillRecord.fromJson(bills.state.single.toJson());
      expect(restoredBill.title, 'Dinner');
      expect(restoredBill.items.single.amount, 600);

      final goals = SavingsGoalsNotifier();
      goals.addGoal(title: 'Emergency Fund', target: 10000, initialSaved: 2500);
      final gid = goals.state.single.id;
      goals.contribute(gid, 1500);
      expect(goals.state.single.saved, 4000);
      final restoredGoal = SavingsGoalItem.fromJson(goals.state.single.toJson());
      expect(restoredGoal.progress, closeTo(0.4, 0.001));
    });

    testWidgets('photo picker modal offers live camera and device storage options', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => pickImageWithSourceChoice(context),
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      expect(find.text('Take Photo with Camera'), findsOneWidget);
      expect(find.text('Upload Photo from Device'), findsOneWidget);
    });

    testWidgets('ExpensesScreen has analytics pods and zero Wardrobe coupling', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: ExpensesScreen()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('Add to Wardrobe'), findsNothing);
      expect(find.textContaining('Auto-add to Wardrobe'), findsNothing);
      expect(find.text('Split & Scan'), findsOneWidget);
      expect(find.text('CATEGORY ALLOCATION'), findsOneWidget);
      expect(find.text('SAVINGS GOALS & RESERVES'), findsOneWidget);
    });

    testWidgets('PaperReceiptDialog runs thermal feed animation and settles cleanly', (tester) async {
      final bill = SplitBillRecord(
        id: 'paper_1',
        title: 'Cafe Noir',
        participants: const ['You', 'Asha'],
        items: const [BillLineItem(id: 'i1', title: 'Espresso', amount: 240)],
        shares: const [
          SplitParticipantShare(name: 'You', amount: 120, settled: true),
          SplitParticipantShare(name: 'Asha', amount: 120, settled: false),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperReceiptDialog(bill: bill, currencySymbol: '₹'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('80MM THERMAL RECEIPT READY'), findsOneWidget);
      expect(find.text('Print / PDF'), findsOneWidget);
      expect(find.text('Cafe Noir'.toUpperCase()), findsOneWidget);
    });

    testWidgets('runWithSendingAnimation plays dispatch overlay and executes action', (tester) async {
      var dispatched = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => runWithSendingAnimation(
                  context,
                  title: 'Test Dispatched',
                  subtitle: 'Sending bill packet',
                  action: () async {
                    dispatched = true;
                  },
                ),
                child: const Text('Dispatch'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Dispatch'));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(dispatched, isTrue);
    });

    testWidgets('creative ceremony animations (laser scan, coin drop, passport stamp, vault seal, boutique tag) settle cleanly', (tester) async {
      var scanned = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showOpticalScanCeremony(
                      context,
                      task: () async {
                        scanned = true;
                        return 'ok';
                      },
                    ),
                    child: const Text('Scan'),
                  ),
                  ElevatedButton(
                    onPressed: () => showVaultCoinCeremony(
                      context,
                      title: 'Coffee',
                      amountText: '₹180',
                    ),
                    child: const Text('Coin'),
                  ),
                  ElevatedButton(
                    onPressed: () => showPassportStampCeremony(
                      context,
                      destination: 'Kyoto',
                    ),
                    child: const Text('Stamp'),
                  ),
                  ElevatedButton(
                    onPressed: () => showVaultSealCeremony(
                      context,
                      title: 'Private Note',
                    ),
                    child: const Text('Seal'),
                  ),
                  ElevatedButton(
                    onPressed: () => showBoutiqueTagCeremony(
                      context,
                      title: 'Winter Capsule',
                    ),
                    child: const Text('Tag'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      for (final label in ['Scan', 'Coin', 'Stamp', 'Seal', 'Tag']) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pumpAndSettle();
      }

      expect(scanned, isTrue);
    });

    testWidgets('editorial ceremony finish & paper slip settle cleanly', (tester) async {
      final prevActive = EditorialMode.active;
      final prevFinish = EditorialMode.ceremonyFinish;
      final prevEnabled = EditorialMode.tactileCeremonies;
      EditorialMode.active = true;
      EditorialMode.ceremonyFinish = 'editorial';
      EditorialMode.tactileCeremonies = true;
      addTearDown(() {
        EditorialMode.active = prevActive;
        EditorialMode.ceremonyFinish = prevFinish;
        EditorialMode.tactileCeremonies = prevEnabled;
      });

      var scanned = false;
      var dispatched = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => SingleChildScrollView(
                child: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => showOpticalScanCeremony(
                        context,
                        task: () async {
                          scanned = true;
                          return 'ed_ok';
                        },
                      ),
                      child: const Text('EdScan'),
                    ),
                    ElevatedButton(
                      onPressed: () => runWithSendingAnimation(
                        context,
                        title: 'Dispatched',
                        action: () async {
                          dispatched = true;
                        },
                      ),
                      child: const Text('EdSend'),
                    ),
                    ElevatedButton(
                      onPressed: () => showVaultCoinCeremony(
                        context,
                        title: 'Settled',
                        amountText: '₹420',
                      ),
                      child: const Text('EdCoin'),
                    ),
                    ElevatedButton(
                      onPressed: () => showPassportStampCeremony(
                        context,
                        destination: 'Tokyo',
                      ),
                      child: const Text('EdStamp'),
                    ),
                    ElevatedButton(
                      onPressed: () => showVaultSealCeremony(
                        context,
                        title: 'Private Memo',
                      ),
                      child: const Text('EdSeal'),
                    ),
                    ElevatedButton(
                      onPressed: () => showBoutiqueTagCeremony(
                        context,
                        title: 'Silk Shirt',
                      ),
                      child: const Text('EdTag'),
                    ),
                    ElevatedButton(
                      onPressed: () => showPaperReceiptDialog(
                        context,
                        currencySymbol: '₹',
                        headerLabel: 'EDITORIAL NOTE SLIP',
                        subjectLabel: 'NOTE',
                        ownerLabel: 'SPACE',
                        showTotals: false,
                        showSplitSettlement: false,
                        slipNotes: const ['Line 1', 'Line 2'],
                        bill: SplitBillRecord(
                          id: 'ed_slip_1',
                          title: 'Press Slip',
                          paidBy: 'Notebook',
                          splitMode: 'note',
                          billDate: DateTime(2026, 12, 3),
                          subtotal: 0,
                          items: const [],
                          shares: const [],
                        ),
                      ),
                      child: const Text('EdSlip'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      for (final label in ['EdScan', 'EdSend', 'EdCoin', 'EdStamp', 'EdSeal', 'EdTag']) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pumpAndSettle();
      }
      expect(scanned, isTrue);
      expect(dispatched, isTrue);

      await tester.tap(find.text('EdSlip'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('PRESS SLIP'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    test('UiPrefs exposes tactileCeremonies and ceremonyFinish defaults', () {
      const defaults = UiPrefs({});
      expect(defaults.tactileCeremonies, isTrue);
      expect(defaults.ceremonyFinish, 'adaptive');

      const custom = UiPrefs({'tactileCeremonies': false, 'ceremonyFinish': 'editorial'});
      expect(custom.tactileCeremonies, isFalse);
      expect(custom.ceremonyFinish, 'editorial');
    });

    testWidgets('LookAndFeelPage exposes tactile ceremonies option & showcase triggers', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: LookAndFeelPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pageScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Tactile ceremonies'), 300, scrollable: pageScroll);
      expect(find.text('Tactile ceremonies'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Paper press'), 300, scrollable: pageScroll);
      expect(find.text('Paper press'), findsOneWidget);
      expect(find.text('Sculpted cards'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Paper bill'), 300, scrollable: pageScroll);
      expect(find.text('Paper bill'), findsOneWidget);
      expect(find.text('Paper plane'), findsOneWidget);
      expect(find.text('Laser scan'), findsOneWidget);
    });
  });
}
