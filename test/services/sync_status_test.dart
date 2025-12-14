import 'package:glados/glados.dart';
import 'package:gest_agent/models/sync_action.dart';
import 'package:gest_agent/models/sync_status.dart';

/// **Feature: offline-sync, Property 9: Sync status reflects queue state**
/// *For any* state of the sync_queue, the pendingCount in sync_status
/// SHALL equal the actual count of items in sync_queue.
/// **Validates: Requirements 5.1**

/// Simulates the sync queue and status management for testing purposes
/// This mirrors the logic in SyncQueueService and SyncEngine but works in-memory
class SyncStatusSimulator {
  final List<SyncAction> _queue = [];
  SyncStatus _status = SyncStatus.initial();

  /// Gets the current sync status
  SyncStatus get status => _status;

  /// Gets the actual queue count
  int get actualQueueCount => _queue.length;

  /// Enqueues an action and updates pending count (mirrors SyncQueueService.enqueue)
  void enqueue(SyncAction action) {
    _queue.add(action);
    _updatePendingCount();
  }

  /// Dequeues an action by index and updates pending count (mirrors SyncQueueService.dequeue)
  void dequeue(int index) {
    if (index >= 0 && index < _queue.length) {
      _queue.removeAt(index);
      _updatePendingCount();
    }
  }

  /// Peeks at the first action (FIFO)
  SyncAction? peek() {
    if (_queue.isEmpty) return null;
    return _queue.first;
  }

  /// Compacts the queue (mirrors SyncQueueService.compact)
  void compact() {
    if (_queue.isEmpty) return;

    // Group actions by (entityType, localId)
    final Map<String, List<int>> groupedIndices = {};
    for (var i = 0; i < _queue.length; i++) {
      final action = _queue[i];
      final key = '${action.entityType}:${action.localId}';
      groupedIndices.putIfAbsent(key, () => []);
      groupedIndices[key]!.add(i);
    }

    // Collect indices to remove
    final indicesToRemove = <int>{};

    for (final entry in groupedIndices.entries) {
      final indices = entry.value;
      if (indices.length <= 1) continue;

      final actions = indices.map((i) => _queue[i]).toList();
      actions.sort((a, b) => a.createdAt.compareTo(b.createdAt));

      final first = actions.first;
      final last = actions.last;

      // CREATE + DELETE cancellation
      if (first.isCreate && last.isDelete) {
        indicesToRemove.addAll(indices);
        continue;
      }

      // CREATE + UPDATE(s) merge
      if (first.isCreate) {
        final updateIndices = indices.where((i) => _queue[i].isUpdate).toList();
        if (updateIndices.isNotEmpty) {
          // Keep the CREATE, remove all UPDATEs
          indicesToRemove.addAll(updateIndices);
          // Update CREATE with latest payload
          final firstIndex = indices.first;
          final latestUpdate = _queue[updateIndices.last];
          _queue[firstIndex] = SyncAction(
            entityType: first.entityType,
            action: first.action,
            localId: first.localId,
            payload: latestUpdate.payload,
            createdAt: first.createdAt,
          );
        }
      }
    }

    // Remove in reverse order to maintain indices
    final sortedIndices = indicesToRemove.toList()..sort((a, b) => b.compareTo(a));
    for (final index in sortedIndices) {
      _queue.removeAt(index);
    }

    _updatePendingCount();
  }

  /// Updates the pending count in status (mirrors SyncQueueService._updatePendingCount)
  void _updatePendingCount() {
    _status = _status.copyWith(pendingCount: _queue.length);
  }

  /// Clears all data (mirrors LocalDatabase.clearAll)
  void clearAll() {
    _queue.clear();
    _status = SyncStatus.initial();
  }
}

/// Represents a queue operation for property testing
enum QueueOperation { enqueue, dequeue, compact }

void main() {
  group('SyncStatus - Property Tests', () {
    /// Property 9: Sync status reflects queue state
    /// For any state of the sync_queue, the pendingCount in sync_status
    /// SHALL equal the actual count of items in sync_queue.
    group('Property 9: Sync status reflects queue state', () {
      Glados(any.positiveIntOrZero.map((n) => (n % 20) + 1)).test(
        'pendingCount equals actual queue count after enqueue operations',
        (count) {
          final simulator = SyncStatusSimulator();
          final baseTime = DateTime.now();

          // Enqueue 'count' actions
          for (var i = 0; i < count; i++) {
            final action = SyncAction(
              entityType: i % 2 == 0 ? 'client' : 'operation',
              action: 'create',
              localId: 'local-$i',
              payload: {'index': i},
              createdAt: baseTime.add(Duration(seconds: i)),
            );
            simulator.enqueue(action);

            // After each enqueue, pendingCount must equal actual count
            expect(
              simulator.status.pendingCount,
              equals(simulator.actualQueueCount),
              reason: 'After enqueue $i: pendingCount (${simulator.status.pendingCount}) '
                  'should equal actual count (${simulator.actualQueueCount})',
            );
          }

          // Final verification
          expect(simulator.status.pendingCount, equals(count));
          expect(simulator.actualQueueCount, equals(count));
        },
      );

      Glados(any.positiveIntOrZero.map((n) => (n % 15) + 5)).test(
        'pendingCount equals actual queue count after dequeue operations',
        (initialCount) {
          final simulator = SyncStatusSimulator();
          final baseTime = DateTime.now();

          // First, enqueue 'initialCount' actions
          for (var i = 0; i < initialCount; i++) {
            final action = SyncAction(
              entityType: 'client',
              action: 'create',
              localId: 'local-$i',
              payload: {'index': i},
              createdAt: baseTime.add(Duration(seconds: i)),
            );
            simulator.enqueue(action);
          }

          // Dequeue half of them (FIFO - always from front)
          final dequeueCount = initialCount ~/ 2;
          for (var i = 0; i < dequeueCount; i++) {
            simulator.dequeue(0); // Always dequeue from front (FIFO)

            // After each dequeue, pendingCount must equal actual count
            expect(
              simulator.status.pendingCount,
              equals(simulator.actualQueueCount),
              reason: 'After dequeue $i: pendingCount (${simulator.status.pendingCount}) '
                  'should equal actual count (${simulator.actualQueueCount})',
            );
          }

          // Final verification
          final expectedRemaining = initialCount - dequeueCount;
          expect(simulator.status.pendingCount, equals(expectedRemaining));
          expect(simulator.actualQueueCount, equals(expectedRemaining));
        },
      );

      Glados(any.positiveIntOrZero.map((n) => (n % 10) + 2)).test(
        'pendingCount equals actual queue count after compaction',
        (pairCount) {
          final simulator = SyncStatusSimulator();
          final baseTime = DateTime.now();

          // Create pairs of CREATE + DELETE for the same localId (will cancel out)
          for (var i = 0; i < pairCount; i++) {
            final localId = 'local-$i';
            
            // CREATE
            simulator.enqueue(SyncAction(
              entityType: 'client',
              action: 'create',
              localId: localId,
              payload: {'name': 'client_$i'},
              createdAt: baseTime.add(Duration(seconds: i * 2)),
            ));
            
            // DELETE
            simulator.enqueue(SyncAction(
              entityType: 'client',
              action: 'delete',
              localId: localId,
              payload: {},
              createdAt: baseTime.add(Duration(seconds: i * 2 + 1)),
            ));
          }

          // Before compaction: 2 * pairCount items
          expect(simulator.status.pendingCount, equals(pairCount * 2));
          expect(simulator.actualQueueCount, equals(pairCount * 2));

          // Compact
          simulator.compact();

          // After compaction: all CREATE+DELETE pairs should cancel out
          expect(
            simulator.status.pendingCount,
            equals(simulator.actualQueueCount),
            reason: 'After compaction: pendingCount (${simulator.status.pendingCount}) '
                'should equal actual count (${simulator.actualQueueCount})',
          );
          expect(simulator.status.pendingCount, equals(0));
        },
      );

      Glados(any.combine3(
        any.positiveIntOrZero.map((n) => (n % 8) + 2), // enqueue count
        any.positiveIntOrZero.map((n) => (n % 5) + 1), // dequeue count (will be capped)
        any.bool, // whether to compact
        (int e, int d, bool c) => (enqueueCount: e, dequeueCount: d, shouldCompact: c),
      )).test(
        'pendingCount equals actual queue count after mixed operations',
        (input) {
          final simulator = SyncStatusSimulator();
          final baseTime = DateTime.now();

          // Enqueue actions
          for (var i = 0; i < input.enqueueCount; i++) {
            final action = SyncAction(
              entityType: i % 2 == 0 ? 'client' : 'operation',
              action: i % 3 == 0 ? 'create' : (i % 3 == 1 ? 'update' : 'delete'),
              localId: 'local-${i % 3}', // Some will share localId for compaction
              payload: {'index': i},
              createdAt: baseTime.add(Duration(seconds: i)),
            );
            simulator.enqueue(action);
          }

          // Verify after enqueue
          expect(
            simulator.status.pendingCount,
            equals(simulator.actualQueueCount),
            reason: 'After enqueue phase',
          );

          // Dequeue some (capped to actual queue size)
          final actualDequeueCount = input.dequeueCount.clamp(0, simulator.actualQueueCount);
          for (var i = 0; i < actualDequeueCount; i++) {
            simulator.dequeue(0);
          }

          // Verify after dequeue
          expect(
            simulator.status.pendingCount,
            equals(simulator.actualQueueCount),
            reason: 'After dequeue phase',
          );

          // Optionally compact
          if (input.shouldCompact) {
            simulator.compact();
          }

          // Final verification
          expect(
            simulator.status.pendingCount,
            equals(simulator.actualQueueCount),
            reason: 'Final state: pendingCount (${simulator.status.pendingCount}) '
                'should equal actual count (${simulator.actualQueueCount})',
          );
        },
      );

      test('pendingCount is 0 after clearAll', () {
        final simulator = SyncStatusSimulator();
        final baseTime = DateTime.now();

        // Add some items
        for (var i = 0; i < 5; i++) {
          simulator.enqueue(SyncAction(
            entityType: 'client',
            action: 'create',
            localId: 'local-$i',
            payload: {'index': i},
            createdAt: baseTime.add(Duration(seconds: i)),
          ));
        }

        expect(simulator.status.pendingCount, equals(5));

        // Clear all
        simulator.clearAll();

        // Verify
        expect(simulator.status.pendingCount, equals(0));
        expect(simulator.actualQueueCount, equals(0));
      });

      test('pendingCount starts at 0 for initial status', () {
        final simulator = SyncStatusSimulator();
        
        expect(simulator.status.pendingCount, equals(0));
        expect(simulator.actualQueueCount, equals(0));
        expect(
          simulator.status.pendingCount,
          equals(simulator.actualQueueCount),
        );
      });
    });
  });
}
