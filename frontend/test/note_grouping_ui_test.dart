import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/app/theme/app_theme.dart';
import 'package:notteodo/core/performance/sanctuary_motion_engine.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/features/notes/presentation/notes_screen.dart';

Future<void> _pumpFrames(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Widget _wrap(ProviderContainer c) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        scrollBehavior: const SanctuaryScrollBehavior(),
        home: Scaffold(body: NotesScreen(onOpenAiModal: (_) {})),
      ),
    );

void main() {
  void setPhoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  NoteItem add(ProviderContainer c, String title) =>
      c.read(notesProvider.notifier).addNote(title: title, space: 'General Space', tag: '', excerpt: '', content: '$title body');

  NoteItem byId(ProviderContainer c, String id) => c.read(notesProvider).firstWhere((n) => n.id == id);

  /// Opens a card's "More" menu (the [index]th card on screen) and picks the group entry.
  Future<void> openGroupSheet(WidgetTester tester, {int index = 0}) async {
    final more = find.byTooltip('More').at(index);
    await tester.ensureVisible(more);
    await _pumpFrames(tester, 4);
    await tester.tap(more);
    await _pumpFrames(tester, 8);
    await tester.tap(find.textContaining(RegExp(r'^(Add to a group…|Group: )')).last);
    await _pumpFrames(tester, 10);
  }

  testWidgets('a note can start a new group from its menu, without dragging', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final note = add(c, 'Trip packing list');

    await tester.pumpWidget(_wrap(c));
    await _pumpFrames(tester);

    await openGroupSheet(tester);
    expect(find.text('New group…'), findsOneWidget);
    await tester.tap(find.text('New group…'));
    await _pumpFrames(tester, 10);
    await tester.enterText(find.byType(TextField).last, 'Travel');
    await tester.tap(find.text('Create'));
    await _pumpFrames(tester, 12);

    expect(byId(c, note.id).group, 'Travel');
  });

  testWidgets('a note can join an existing group from its menu', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final first = add(c, 'Flights');
    final second = add(c, 'Hotel booking');
    c.read(notesProvider.notifier).setGroup([first.id], 'Travel');

    await tester.pumpWidget(_wrap(c));
    await _pumpFrames(tester);

    // Grouped notes sit inside their folder, so the loose note is the first card.
    await openGroupSheet(tester);
    expect(find.text('Add to an existing group'), findsOneWidget);
    await tester.tap(find.text('Travel').last);
    await _pumpFrames(tester, 12);

    expect(byId(c, second.id).group, 'Travel');
  });

  testWidgets('dragging a note near the bottom edge scrolls the page up to the groups', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    for (var i = 0; i < 30; i++) {
      add(c, 'Note number $i');
    }

    await tester.pumpWidget(_wrap(c));
    await _pumpFrames(tester);

    final scrollable = find.byType(Scrollable).first;
    final position = tester.state<ScrollableState>(scrollable).position;
    // Start partway down the page so there is room to scroll both ways.
    position.jumpTo(position.maxScrollExtent / 2);
    await _pumpFrames(tester, 4);
    final start = position.pixels;

    // Hold a visible note, then park the finger by the top edge.
    final note = find.textContaining('Note number').hitTestable().first;
    final gesture = await tester.startGesture(tester.getCenter(note));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(const Offset(270, 30));
    for (var i = 0; i < 40; i++) {
      await gesture.moveBy(const Offset(0, -0.5));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scrolled = position.pixels;
    await gesture.up();
    await _pumpFrames(tester, 10);

    expect(scrolled, lessThan(start - 50), reason: 'holding a dragged note at the top edge should scroll the page up');
  });

  testWidgets('groups show as folders and as tabs next to All, and open on tap', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final a = add(c, 'Flights');
    final b = add(c, 'Hotel booking');
    add(c, 'Groceries');
    c.read(notesProvider.notifier).setGroup([a.id, b.id], 'Travel');

    await tester.pumpWidget(_wrap(c));
    await _pumpFrames(tester);

    // On All: a Travel folder with its count, the loose note as a card.
    expect(find.bySemanticsLabel('Group Travel, 2 notes'), findsOneWidget);
    expect(find.text('2 notes'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    // The group is also a tab beside All.
    expect(find.text('Travel'), findsWidgets);

    // Tapping the folder opens the group: only its notes, with actions.
    await tester.tap(find.bySemanticsLabel('Group Travel, 2 notes'));
    await _pumpFrames(tester, 12);
    expect(find.text('Ungroup'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);
    expect(find.text('Flights'), findsWidgets);

    // Back to everything.
    await tester.tap(find.text('All notes'));
    await _pumpFrames(tester, 12);
    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Ungroup'), findsNothing);

    // And the tab opens it too.
    await tester.tap(find.text('Travel').first);
    await _pumpFrames(tester, 12);
    expect(find.text('Ungroup'), findsOneWidget);
  });
}
