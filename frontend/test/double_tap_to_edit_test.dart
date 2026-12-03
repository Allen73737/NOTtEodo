import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/app/theme/app_dark_theme.dart';
import 'package:notteodo/app/theme/app_theme.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/core/widgets/entry_editor.dart';
import 'package:notteodo/features/expenses/presentation/expenses_editorial_view.dart';
import 'package:notteodo/features/expenses/presentation/expenses_screen.dart';
import 'package:notteodo/features/habits/presentation/habits_screen.dart';
import 'package:notteodo/features/journal/presentation/journal_editorial_view.dart';
import 'package:notteodo/features/journal/presentation/journal_screen.dart';
import 'package:notteodo/features/moodboard/presentation/moodboard_screen.dart';
import 'package:notteodo/features/notes/presentation/notes_editorial_view.dart';
import 'package:notteodo/features/notes/presentation/notes_screen.dart';
import 'package:notteodo/features/shopping/presentation/shopping_screen.dart';
import 'package:notteodo/features/tasks/presentation/tasks_screen.dart';
import 'package:notteodo/features/travel/presentation/travel_editorial_view.dart';
import 'package:notteodo/features/travel/presentation/travel_screen.dart';
import 'package:notteodo/features/wardrobe/presentation/wardrobe_editorial_view.dart';
import 'package:notteodo/features/wardrobe/presentation/wardrobe_screen.dart';

Future<void> _pumpFrames(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _doubleTap(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final verticalScrollables = find.byWidgetPredicate(
      (w) => w is Scrollable && (w.axisDirection == AxisDirection.down || w.axisDirection == AxisDirection.up),
    );
    if (verticalScrollables.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(target, 200, scrollable: verticalScrollables.first);
      await _pumpFrames(tester, 4);
    }
  }
  await tester.ensureVisible(target);
  await _pumpFrames(tester, 4);
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tap(target);
  await _pumpFrames(tester, 12);
}

Future<void> _closeEditor(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Close'));
  await _pumpFrames(tester, 10);
}

Widget _wrap(ProviderContainer c, Widget child) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppDarkTheme.darkTheme,
        home: Scaffold(body: child),
      ),
    );

void main() {
  void setPhoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('EntryEditor reader switches to edit mode on double tap', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final note = c.read(notesProvider.notifier).addNote(
          title: 'Double tap note',
          space: 'General Space',
          tag: '',
          excerpt: 'Body line',
          content: 'Body line for double tap.',
        );

    await tester.pumpWidget(_wrap(
      c,
      EntryEditor(kind: EntryKind.note, editing: note, readFirst: true, onClose: () {}),
    ));
    await _pumpFrames(tester);

    expect(find.text('VIEW'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);

    await _doubleTap(tester, find.text('Body line for double tap.'));
    expect(find.text('EDIT'), findsOneWidget);
    expect(find.byType(TextFormField), findsWidgets);
  });

  testWidgets('EditorialDetail readers open editor directly on double tap', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);

    final note = c.read(notesProvider.notifier).addNote(
          title: 'Editorial Note',
          space: 'General Space',
          tag: '',
          excerpt: 'Note snippet',
          content: 'Full editorial note body.',
        );
    await tester.pumpWidget(_wrap(c, NoteReader(noteId: note.id)));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Full editorial note body.'));
    expect(find.text('EDIT'), findsOneWidget);
    expect(find.byType(TextFormField), findsWidgets);
    await _closeEditor(tester);

    final memoir = c.read(journalProvider.notifier).addMemoir(
          title: 'Editorial Memoir',
          excerpt: 'Evening thoughts to edit.',
        );
    await tester.pumpWidget(_wrap(c, MemoirReader(memoirId: memoir.id)));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Evening thoughts to edit.'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    final trip = c.read(travelProvider.notifier).addTrip(
          title: 'Kyoto',
          flight: 'JL 40',
          destination: 'Kyoto, Japan',
        );
    await tester.pumpWidget(_wrap(c, TripPage(tripId: trip.id)));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Kyoto, Japan'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);
  });

  testWidgets('Editorial list rows open editor directly on double tap', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(expensesProvider.notifier).addExpense(title: 'Matcha Latte', amount: 180, category: 'Food');

    await tester.pumpWidget(_wrap(c, const ExpensesEditorialView()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Matcha Latte'));
    expect(find.text('EDIT'), findsOneWidget);
    expect(find.byType(TextFormField), findsWidgets);
    await _closeEditor(tester);

    c.read(wardrobeProvider.notifier).addOutfit(title: 'Linen Suit', items: 'Jacket, Trousers', tag: 'Summer');
    await tester.pumpWidget(_wrap(c, const WardrobeEditorialView()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Linen Suit'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);
  });

  testWidgets('Card pages with Edit option open editor directly on double tap', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);

    // Notes card
    c.read(notesProvider.notifier).addNote(title: 'Card Note', space: 'General Space', tag: 'Idea', excerpt: 'Quick thought');
    await tester.pumpWidget(_wrap(c, NotesScreen(onOpenAiModal: (_) {})));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Card Note'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Tasks card
    c.read(tasksProvider.notifier).addTask(title: 'Card Task');
    await tester.pumpWidget(_wrap(c, const TasksScreen()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Card Task'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Journal featured card and list card
    c.read(journalProvider.notifier).addMemoir(title: 'Card Memoir', excerpt: 'Long morning reflection');
    await tester.pumpWidget(_wrap(c, const JournalScreen()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Long morning reflection').first);
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    await _doubleTap(tester, find.text('Long morning reflection').last);
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Habits tile
    c.read(habitsProvider.notifier).addHabit(title: 'Card Habit', time: '08:00');
    await tester.pumpWidget(_wrap(c, const HabitsScreen()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Card Habit'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Shopping item
    c.read(shoppingProvider.notifier).addItem(name: 'Card Espresso', store: 'Roastery', price: 450);
    await tester.pumpWidget(_wrap(c, const ShoppingScreen()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Card Espresso'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Moodboard pin card
    c.read(moodboardProvider.notifier).addPin(title: 'Card Pin', imageUrl: '', note: 'Mood note');
    await tester.pumpWidget(_wrap(c, const MoodboardScreen()));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Card Pin'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Expenses transaction row & receipt modal
    c.read(expensesProvider.notifier).addExpense(title: 'Card Dinner', amount: 640, category: 'Food');
    await tester.pumpWidget(_wrap(c, const ExpensesScreen()));
    await _pumpFrames(tester);
    await tester.ensureVisible(find.text('Card Dinner'));
    await _pumpFrames(tester, 4);
    await _doubleTap(tester, find.text('Card Dinner'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Expenses receipt modal double-tap
    await tester.ensureVisible(find.text('Card Dinner'));
    await _pumpFrames(tester, 4);
    await tester.tap(find.text('Card Dinner'));
    await _pumpFrames(tester, 10);
    expect(find.text('Expense Details'), findsOneWidget);
    await _doubleTap(tester, find.text('NOTtEodo verified expense'));
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Travel card
    c.read(travelProvider.notifier).addTrip(title: 'Oslo', flight: 'SK 12', destination: 'Oslo');
    await tester.pumpWidget(_wrap(c, TravelScreen(onOpenAiModal: (_) {})));
    await _pumpFrames(tester);
    await _doubleTap(tester, find.text('Oslo').first);
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);

    // Wardrobe card
    c.read(wardrobeProvider.notifier).addOutfit(title: 'Silk Coat', items: 'Coat', tag: 'Evening');
    await tester.pumpWidget(_wrap(c, const WardrobeScreen()));
    await _pumpFrames(tester);
    await tester.ensureVisible(find.text('Silk Coat').last);
    await _pumpFrames(tester, 4);
    await _doubleTap(tester, find.text('Silk Coat').last);
    expect(find.text('EDIT'), findsOneWidget);
    await _closeEditor(tester);
  });
}
