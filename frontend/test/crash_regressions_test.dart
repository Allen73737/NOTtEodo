import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notteodo/core/enterprise/offline_sync_queue_engine.dart';
import 'package:notteodo/core/widgets/bento_pod.dart';

/// Crashes reported from real phones, replayed.
void main() {
  group('editing while a sync is running', () {
    final queue = OfflineSyncQueueEngine();
    void add(String c) => queue.enqueue(entityTable: 'user_collections', operation: MutationOp.update, payload: {'collection': c});
    setUp(queue.purgeAll);
    tearDown(queue.purgeAll);

    test('keeps the new edit for the next push', () async {
      add('notes');
      add('tasks');
      final sent = <Object?>[];
      final gate = Completer<void>();
      final running = queue.replayQueue((m) async {
        sent.add(m.payload['collection']);
        await gate.future;
        return true;
      });
      add('habits');
      add('notes'); // edited again after its push began
      gate.complete();
      expect(await running, 2);
      expect(sent, ['notes', 'tasks']);
      expect(queue.pendingMutations.map((m) => m.payload['collection']), ['habits', 'notes']);
      expect(queue.isProcessing, isFalse);
      expect(await queue.replayQueue((_) async => true), 2);
      expect(queue.queueLength, 0);
    });

    test('a failed push is retried once, not twice', () async {
      add('habits');
      await queue.replayQueue((_) async {
        add('habits');
        throw StateError('offline');
      });
      expect(queue.queueLength, 1);
    });

    test('signing out mid-push leaves nothing behind', () async {
      add('habits');
      await queue.replayQueue((_) async {
        queue.purgeAll();
        return false;
      });
      expect(queue.queueLength, 0);
    });
  });

  testWidgets('a card removed while it is held lets go quietly', (tester) async {
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: show,
            builder: (_, on, __) => on ? BentoPod(onTap: () {}, child: const SizedBox(width: 200, height: 120, child: Text('Card'))) : const SizedBox(),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2));
    final finger = await tester.startGesture(tester.getCenter(find.text('Card')));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 200));
    show.value = false;
    await tester.pump();
    await finger.moveBy(const Offset(0, 60));
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
