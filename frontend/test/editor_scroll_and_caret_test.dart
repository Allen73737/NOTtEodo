import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/app/theme/app_theme.dart';
import 'package:notteodo/core/performance/sanctuary_motion_engine.dart';
import 'package:notteodo/core/state/sanctuary_state.dart';
import 'package:notteodo/core/widgets/entry_editor.dart';

Future<void> _pumpFrames(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// The app's own scroll behaviour, so physics match what people get on the phone.
Widget _wrap(ProviderContainer c, Widget child) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        scrollBehavior: const SanctuaryScrollBehavior(),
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

  TextFormField bodyField(WidgetTester tester, String text) =>
      tester.widgetList<TextFormField>(find.byType(TextFormField)).firstWhere((f) => f.controller?.text == text);

  testWidgets('dragging on a long note body scrolls the form instead of bouncing the field', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final long = List.generate(160, (i) => 'Line ${i + 1} of a long note that keeps going').join('\n');
    final note = c.read(notesProvider.notifier).addNote(title: 'Long note', space: 'General Space', tag: '', excerpt: '', content: long);

    await tester.pumpWidget(_wrap(c, EntryEditor(kind: EntryKind.note, editing: note, onClose: () {})));
    await _pumpFrames(tester);

    final field = find.byWidget(bodyField(tester, long));
    final before = tester.getTopLeft(field).dy;
    // Start the drag on the visible text itself, the way a reader would.
    await tester.dragFrom(Offset(tester.getCenter(field).dx, before + 160), const Offset(0, -500));
    await _pumpFrames(tester, 20);
    final after = tester.getTopLeft(field).dy;

    expect(after, lessThan(before - 300), reason: 'the form should have scrolled with the drag');
  });

  testWidgets('double-tapping a word in the reader puts the caret there', (tester) async {
    setPhoneSize(tester);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    // Long enough to wrap, so the first visual line spans the full width.
    const body = 'Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega';
    final note = c.read(notesProvider.notifier).addNote(title: 'Caret note', space: 'General Space', tag: '', excerpt: '', content: body);

    await tester.pumpWidget(_wrap(c, EntryEditor(kind: EntryKind.note, editing: note, readFirst: true, onClose: () {})));
    await _pumpFrames(tester);

    // Double-tap partway along the first visual line.
    final line = find.text(body);
    final rect = tester.getRect(line);
    final target = Offset(rect.left + rect.width * 0.5, rect.top + 8);
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(target);
    await _pumpFrames(tester, 12);

    final selection = bodyField(tester, body).controller!.selection;
    expect(selection.isCollapsed, isTrue);
    // Not the start and not the end: inside the first line, where the tap was.
    expect(selection.baseOffset, greaterThan(8));
    expect(selection.baseOffset, lessThan(body.length ~/ 2));
  });

  test('a tap on formatted text maps back to the raw note text', () {
    const raw = 'Groceries\n- [ ] **milk** and eggs\n- [x] bread';
    // The reader shows "milk and eggs" without the markdown; tap just before "and".
    const shown = 'milk and eggs';
    final at = shown.indexOf('and');
    final offset = matchTapInRaw(raw, shown, at)!;
    expect(raw.substring(offset).startsWith('and eggs'), isTrue);
  });
}
