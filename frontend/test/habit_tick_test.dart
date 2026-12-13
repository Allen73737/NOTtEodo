import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/rewards/rewards_ledger.dart';
import 'package:notteodo/core/state/app_settings.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/core/tour/app_tour_script.dart';
import 'package:notteodo/core/tour/spotlight_tour.dart';
import 'package:notteodo/core/utils/date_labels.dart';
import 'package:notteodo/core/widgets/ultra_micro_interactions.dart';
import 'package:notteodo/main.dart';

/// Ticks a habit in the whole app at phone size, with every celebration on.
void main() {
  for (final style in ['bento', 'editorial']) {
    for (final streak in [0, 6]) {
      testWidgets('ticking a habit never fails · $style · after $streak days', (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final errors = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) => errors.add('${d.exception}\n${d.stack.toString().split('\n').take(12).join('\n')}');

        await tester.pumpWidget(ProviderScope(
          overrides: [
            appSettingsProvider.overrideWith((ref) => AppSettingsNotifier()
              ..completeOnboarding()
              ..setCardStyle(style)
              ..setUi('craftFlourishes', true)
              ..setUi(AppTourScript.seenKey, AppTourScript.version)
              ..setRewards({'v': 1, 'welcomed': true, 'streakSeen': RewardsLedger.dayKey(DateTime.now())})),
          ],
          child: const NOTtEodoApp(),
        ));
        Future<void> run(int frames) async {
          for (var i = 0; i < frames; i++) {
            await tester.pump(const Duration(milliseconds: 60));
          }
        }

        await run(80);
        final c = ProviderScope.containerOf(tester.element(find.byType(MainShellScreen)));
        final n = c.read(habitsProvider.notifier);
        final habit = n.addHabit(title: 'Read ten pages', time: '8:00 AM');
        final now = DateTime.now();
        n.edit(habit.id, (h) => h.copyWith(completedDays: {for (var i = 1; i <= streak; i++) DateLabels.dayKey(DateTime(now.year, now.month, now.day - i))}));
        await run(60);
        TourHost.navigate!(9);
        await run(40);
        // Close whatever celebrated adding the habit.
        for (var i = 0; i < 6; i++) {
          tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
          await run(12);
        }
        final check = style == 'bento' ? find.byType(LiquidCheckmark) : find.text('○');
        expect(check, findsWidgets);
        await tester.ensureVisible(check.last);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(check.last);
        await run(120);
        FlutterError.onError = old;
        expect(c.read(habitsProvider).firstWhere((h) => h.id == habit.id).isDoneOn(now), isTrue);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
        expect(errors, isEmpty, reason: errors.join('\n\n'));
      });
    }
  }
}
