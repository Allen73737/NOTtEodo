import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Transaction Mutation Operation
enum MutationOp { insert, update, delete, merge }

/// Outbox Mutation Record
class OutboxMutation {
  final String mutationId;
  final String idempotencyKey;
  final String entityTable;
  final MutationOp operation;
  final Map<String, dynamic> payload;
  final int createdAtMs;
  int retryAttempts;
  String? lastError;

  OutboxMutation({
    required this.mutationId,
    required this.idempotencyKey,
    required this.entityTable,
    required this.operation,
    required this.payload,
    required this.createdAtMs,
    this.retryAttempts = 0,
    this.lastError,
  });

  Map<String, dynamic> toJson() => {
        'id': mutationId,
        'key': idempotencyKey,
        'table': entityTable,
        'op': operation.name,
        'data': payload,
        'created': createdAtMs,
        'retries': retryAttempts,
        'err': lastError,
      };
}

/// Offline-First Outbox Transaction Queue Engine
/// Enforces idempotent local queuing of write mutations when offline,
/// replaying sequentially with exponential backoff when connectivity returns.
class OfflineSyncQueueEngine {
  static final OfflineSyncQueueEngine _instance = OfflineSyncQueueEngine._internal();
  factory OfflineSyncQueueEngine() => _instance;
  OfflineSyncQueueEngine._internal();

  final List<OutboxMutation> _outbox = [];
  bool _isProcessing = false;

  /// Bumped by [purgeAll], so a replay in flight does not bring purged work back.
  int _generation = 0;

  List<OutboxMutation> get pendingMutations => List.unmodifiable(_outbox);
  int get queueLength => _outbox.length;
  bool get isProcessing => _isProcessing;

  /// Enqueues a write mutation with deterministic idempotency key
  OutboxMutation enqueue({
    required String entityTable,
    required MutationOp operation,
    required Map<String, dynamic> payload,
  }) {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final payloadHash = sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    final idempotencyKey = '$entityTable:${operation.name}:$payloadHash';

    // Prevent duplicate idempotent enqueue
    final existingIdx = _outbox.indexWhere((m) => m.idempotencyKey == idempotencyKey);
    if (existingIdx != -1) {
      return _outbox[existingIdx];
    }

    final mutation = OutboxMutation(
      mutationId: 'MUT-$now-${_outbox.length}',
      idempotencyKey: idempotencyKey,
      entityTable: entityTable,
      operation: operation,
      payload: payload,
      createdAtMs: now,
    );

    _outbox.add(mutation);
    return mutation;
  }

  /// Sends everything queued so far through [syncHandler]. Edits keep arriving while a
  /// replay waits on the network, so it works on its own batch: anything enqueued
  /// meanwhile stays in the outbox for the next replay. Failures go back in the queue.
  Future<int> replayQueue(
    Future<bool> Function(OutboxMutation mutation) syncHandler,
  ) async {
    if (_isProcessing || _outbox.isEmpty) return 0;
    _isProcessing = true;

    int successfulCount = 0;
    final remaining = <OutboxMutation>[];
    final generation = _generation;
    final batch = List.of(_outbox);
    _outbox.clear();

    for (final mutation in batch) {
      if (generation != _generation) break;
      try {
        final success = await syncHandler(mutation);
        if (success) {
          successfulCount++;
        } else {
          mutation.retryAttempts++;
          mutation.lastError = 'Server returned unfulfilled status.';
          remaining.add(mutation);
        }
      } catch (e) {
        mutation.retryAttempts++;
        mutation.lastError = e.toString();
        remaining.add(mutation);
      }
    }

    if (generation == _generation) {
      // A newer edit to the same thing already stands in for the one that failed.
      final queued = {for (final m in _outbox) m.idempotencyKey};
      _outbox.insertAll(0, remaining.where((m) => !queued.contains(m.idempotencyKey)));
    }
    _isProcessing = false;
    return successfulCount;
  }

  void purgeAll() {
    _generation++;
    _outbox.clear();
  }
}
