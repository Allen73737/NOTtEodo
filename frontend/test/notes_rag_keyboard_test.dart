import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/features/notes/presentation/notes_rag_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Ask AI dialog keeps the question box above the keyboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);

    final note = NoteItem(
      id: 'n1',
      title: 'Trip plan',
      space: 'Personal',
      tag: 'Travel',
      excerpt: 'Pack light',
      content: 'Pack light and book the train.',
      updatedAt: DateTime(2026, 12, 1),
    );

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showNotesRagModal(context, notes: [note]),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final screenHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final field = find.byType(TextField);
    expect(field, findsOneWidget);

    // Open the keyboard: it covers the bottom ~40% of the screen.
    const keyboard = 340.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 2.7);
    await tester.pumpAndSettle();

    final rect = tester.getRect(field);
    expect(rect.bottom, lessThanOrEqualTo(screenHeight - keyboard),
        reason: 'the question box must sit above the keyboard, not under it');
    expect(rect.top, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
