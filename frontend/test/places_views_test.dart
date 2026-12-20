import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';
import 'package:notteodo/core/places/places.dart';
import 'package:notteodo/core/widgets/bento_pod.dart';
import 'package:notteodo/features/automation/presentation/automations_page.dart';
import 'package:notteodo/features/places/presentation/places_page.dart';

/// Places and Automations follow the chosen view: cards in the Cards view, words on
/// paper in the Editorial view.
void main() {
  tearDown(() => EditorialMode.active = false);

  for (final editorial in [false, true]) {
    final view = editorial ? 'editorial' : 'cards';
    for (final dark in [false, true]) {
      testWidgets('Places, a place and Automations render in the $view view${dark ? ' · dark' : ''}', (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        EditorialMode.active = editorial;
        final c = ProviderContainer();
        addTearDown(c.dispose);
        c.read(savedPlacesProvider.notifier).add(const SavedPlace(id: 'p1', name: 'Gym', emoji: '🏋️', lat: 10, lng: 76, radius: 150, address: 'MG Road'));

        Future<void> show(Widget page) async {
          await tester.pumpWidget(UncontrolledProviderScope(
            container: c,
            child: MaterialApp(theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light), home: page),
          ));
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          final e = tester.takeException();
          if (e != null) debugPrint('PAGE ${page.runtimeType}: $e');
          expect(e, isNull);
          // Cards in the Cards view; none in the Editorial view.
          expect(find.byType(BentoPod), editorial ? findsNothing : findsWidgets);
        }

        await show(const PlacesPage());
        expect(find.text('Gym'), findsOneWidget);
        await show(const PlaceDetailPage(placeId: 'p1'));
        expect(find.textContaining(RegExp('what happens here', caseSensitive: false), findRichText: true), findsWidgets);
        await show(const AutomationsPage());
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      });
    }
  }

  test('the copy of a rule Android keeps names its place by id, so catch-up after location was off can match it', () {
    const place = SavedPlace(id: 'p1', name: 'Gym', lat: 10, lng: 76);
    final out = PlaceRuleCompiler(places: const [place], tasks: const [], habits: const [], shopping: const [], notes: const [])
        .compile(const PlaceRule(id: 'r1', placeId: 'p1'));
    expect(out!['placeId'], 'p1');
    expect(out['trigger'], 'arrive');
  });
}
