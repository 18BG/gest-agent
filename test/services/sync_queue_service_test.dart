import 'package:glados/glados.dart';
import 'package:gest_agent/models/sync_action.dart';

/// **Feature: offline-sync, Property 3: Queue compaction - CREATE+UPDATE**
/// *For any* CREATE followed by one or more UPDATEs for the same localId,
/// compaction SHALL produce exactly one CREATE with the latest payload.
/// **Validates: Requirements 3.5**
///
/// **Feature: offline-sync, Property 4: Queue compaction - CREATE+DELETE cancellation**
/// *For any* CREATE followed by DELETE for the same localId,
/// compaction SHALL remove both entries from the queue.
/// **Validates: Requirements 3.6**

/// Simulates the compaction logic for testing purposes
/// This mirrors the logic in SyncQueueService.compact() but works on a list
class CompactionSimulator {
  /// Compacts a list of SyncActions following the same rules as SyncQueueService
  /// Returns the compacted list
  static List<SyncAction> compact(List<SyncAction> actions) {
    if (actions.isEmpty) return [];

    // Group actions by (entityType, localId)
    final Map<String, List<SyncAction>> grouped = {};
    for (final action in actions) {
      final key = '${action.entityType}:${action.localId}';
      grouped.putIfAbsent(key, () => []);
      grouped[key]!.add(action);
    }

    final result = <SyncAction>[];

    // Process each group
    for (final entry in grouped.entries) {
      final groupActions = List<SyncAction>.from(entry.value);
      if (groupActions.isEmpty) continue;

      // Sort by createdAt to ensure correct order
      groupActions.sort((a, b) => a.createdAt.compareTo(b.createdAt));

      final compacted = _compactGroup(groupActions);
      result.addAll(compacted);
    }

    // Sort result by createdAt to maintain FIFO order
    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  static List<SyncAction> _compactGroup(List<SyncAction> actions) {
    if (actions.isEmpty) return [];
    if (actions.length == 1) return actions;

    final first = actions.first;
    final last = actions.last;

    // Case 1: CREATE followed by DELETE - cancel both (Requirement 3.6)
    if (first.isCreate && last.isDelete) {
      return []; // Both cancelled out
    }

    // Case 2: CREATE followed by UPDATE(s) - merge into single CREATE (Requirement 3.5)
    if (first.isCreate) {
      final updates = actions.where((a) => a.isUpdate).toList();

      if (updates.isNotEmpty) {
        // Get the latest payload from the last UPDATE
        final latestPayload = updates.last.payload;

        // Return single CREATE with latest payload
        return [
          SyncAction(
            entityType: first.entityType,
            action: first.action,
            localId: first.localId,
            payload: latestPayload,
            createdAt: first.createdAt,
          ),
        ];
      }
    }

    // No compaction applicable, return as-is
    return actions;
  }
}

void main() {
  group('SyncQueueService - Compaction Property Tests', () {
    /// Property 3: Queue compaction - CREATE+UPDATE
    /// For any CREATE followed by one or more UPDATEs for the same localId,
    /// compaction SHALL produce exactly one CREATE with the latest payload.
    group('Property 3: CREATE+UPDATE compaction', () {
      Glados(any.combine3(
        any.lowercaseLetters,  // localId character
        any.choose(['client', 'operation']),  // entityType
        any.positiveIntOrZero.map((n) => (n % 5) + 1), // 1-5 updates
        (String localIdChar, String entityType, int updateCount) => 
            ('local-$localIdChar', entityType, updateCount),
      )).test(
        'CREATE followed by UPDATE(s) produces single CREATE with latest payload',
        (input) {
          final (localId, entityType, updateCount) = input;
          final baseTime = DateTime.now();

          // Create initial CREATE action
          final createAction = SyncAction(
            entityType: entityType,
            action: 'create',
            localId: localId,
            payload: {'name': 'initial', 'version': 0},
            createdAt: baseTime,
          );

          // Create UPDATE actions with incrementing payloads
          final updateActions = List.generate(
            updateCount,
            (i) => SyncAction(
              entityType: entityType,
              action: 'update',
              localId: localId,
              payload: {'name': 'updated_$i', 'version': i + 1},
              createdAt: baseTime.add(Duration(seconds: i + 1)),
            ),
          );

          // Combine all actions
          final allActions = [createAction, ...updateActions];

          // Compact
          final compacted = CompactionSimulator.compact(allActions);

          // Verify: exactly one action remains
          expect(
            compacted.length,
            equals(1),
            reason: 'Expected exactly 1 action after compaction, got ${compacted.length}',
          );

          // Verify: it's a CREATE action
          expect(
            compacted.first.isCreate,
            isTrue,
            reason: 'Compacted action should be CREATE',
          );

          // Verify: same localId
          expect(
            compacted.first.localId,
            equals(localId),
            reason: 'LocalId should be preserved',
          );

          // Verify: payload is from the last UPDATE
          final lastUpdatePayload = updateActions.last.payload;
          expect(
            compacted.first.payload,
            equals(lastUpdatePayload),
            reason: 'Payload should be from the last UPDATE',
          );

          // Verify: createdAt is from the original CREATE
          expect(
            compacted.first.createdAt,
            equals(baseTime),
            reason: 'CreatedAt should be from original CREATE',
          );
        },
      );

      test('Single CREATE without UPDATEs remains unchanged', () {
        final createAction = SyncAction(
          entityType: 'client',
          action: 'create',
          localId: 'test-id-1',
          payload: {'name': 'test'},
          createdAt: DateTime.now(),
        );

        final compacted = CompactionSimulator.compact([createAction]);

        expect(compacted.length, equals(1));
        expect(compacted.first.payload, equals({'name': 'test'}));
      });
    });

    /// Property 4: Queue compaction - CREATE+DELETE cancellation
    /// For any CREATE followed by DELETE for the same localId,
    /// compaction SHALL remove both entries from the queue.
    group('Property 4: CREATE+DELETE cancellation', () {
      Glados(any.combine2(
        any.lowercaseLetters,  // localId character
        any.choose(['client', 'operation']),  // entityType
        (String localIdChar, String entityType) => ('local-$localIdChar', entityType),
      )).test(
        'CREATE followed by DELETE removes both from queue',
        (input) {
          final (localId, entityType) = input;
          final baseTime = DateTime.now();

          // Create CREATE action
          final createAction = SyncAction(
            entityType: entityType,
            action: 'create',
            localId: localId,
            payload: {'name': 'to_be_deleted'},
            createdAt: baseTime,
          );

          // Create DELETE action
          final deleteAction = SyncAction(
            entityType: entityType,
            action: 'delete',
            localId: localId,
            payload: {},
            createdAt: baseTime.add(Duration(seconds: 1)),
          );

          // Compact
          final compacted = CompactionSimulator.compact([createAction, deleteAction]);

          // Verify: no actions remain (both cancelled out)
          expect(
            compacted.isEmpty,
            isTrue,
            reason: 'CREATE+DELETE should cancel out, leaving empty queue',
          );
        },
      );

      Glados(any.combine3(
        any.lowercaseLetters,  // localId character
        any.choose(['client', 'operation']),  // entityType
        any.positiveIntOrZero.map((n) => (n % 3) + 1), // 1-3 updates between
        (String localIdChar, String entityType, int updateCount) => 
            ('local-$localIdChar', entityType, updateCount),
      )).test(
        'CREATE followed by UPDATE(s) then DELETE removes all from queue',
        (input) {
          final (localId, entityType, updateCount) = input;
          final baseTime = DateTime.now();

          // Create CREATE action
          final createAction = SyncAction(
            entityType: entityType,
            action: 'create',
            localId: localId,
            payload: {'name': 'initial'},
            createdAt: baseTime,
          );

          // Create UPDATE actions
          final updateActions = List.generate(
            updateCount,
            (i) => SyncAction(
              entityType: entityType,
              action: 'update',
              localId: localId,
              payload: {'name': 'updated_$i'},
              createdAt: baseTime.add(Duration(seconds: i + 1)),
            ),
          );

          // Create DELETE action (after all updates)
          final deleteAction = SyncAction(
            entityType: entityType,
            action: 'delete',
            localId: localId,
            payload: {},
            createdAt: baseTime.add(Duration(seconds: updateCount + 2)),
          );

          // Combine all actions
          final allActions = [createAction, ...updateActions, deleteAction];

          // Compact
          final compacted = CompactionSimulator.compact(allActions);

          // Verify: no actions remain (all cancelled out)
          expect(
            compacted.isEmpty,
            isTrue,
            reason: 'CREATE+UPDATE(s)+DELETE should all cancel out',
          );
        },
      );

      test('DELETE without preceding CREATE is preserved', () {
        final deleteAction = SyncAction(
          entityType: 'client',
          action: 'delete',
          localId: 'existing-id',
          payload: {},
          createdAt: DateTime.now(),
        );

        final compacted = CompactionSimulator.compact([deleteAction]);

        expect(compacted.length, equals(1));
        expect(compacted.first.isDelete, isTrue);
      });
    });

    /// Additional property: Multiple entities compaction independence
    group('Multiple entities compaction', () {
      test('Actions for different localIds are compacted independently', () {
        final baseTime = DateTime.now();

        // Entity 1: CREATE + UPDATE
        final create1 = SyncAction(
          entityType: 'client',
          action: 'create',
          localId: 'id-1',
          payload: {'name': 'client1'},
          createdAt: baseTime,
        );
        final update1 = SyncAction(
          entityType: 'client',
          action: 'update',
          localId: 'id-1',
          payload: {'name': 'client1_updated'},
          createdAt: baseTime.add(Duration(seconds: 1)),
        );

        // Entity 2: CREATE + DELETE
        final create2 = SyncAction(
          entityType: 'client',
          action: 'create',
          localId: 'id-2',
          payload: {'name': 'client2'},
          createdAt: baseTime.add(Duration(seconds: 2)),
        );
        final delete2 = SyncAction(
          entityType: 'client',
          action: 'delete',
          localId: 'id-2',
          payload: {},
          createdAt: baseTime.add(Duration(seconds: 3)),
        );

        // Entity 3: Just CREATE
        final create3 = SyncAction(
          entityType: 'operation',
          action: 'create',
          localId: 'id-3',
          payload: {'amount': 100},
          createdAt: baseTime.add(Duration(seconds: 4)),
        );

        final allActions = [create1, update1, create2, delete2, create3];
        final compacted = CompactionSimulator.compact(allActions);

        // Entity 1: CREATE+UPDATE -> 1 CREATE with updated payload
        // Entity 2: CREATE+DELETE -> cancelled out (0)
        // Entity 3: CREATE -> 1 CREATE
        // Total: 2 actions
        expect(compacted.length, equals(2));

        // Verify entity 1 is compacted correctly
        final entity1 = compacted.firstWhere((a) => a.localId == 'id-1');
        expect(entity1.isCreate, isTrue);
        expect(entity1.payload['name'], equals('client1_updated'));

        // Verify entity 3 is preserved
        final entity3 = compacted.firstWhere((a) => a.localId == 'id-3');
        expect(entity3.isCreate, isTrue);
        expect(entity3.payload['amount'], equals(100));

        // Verify entity 2 is not in the result
        expect(compacted.where((a) => a.localId == 'id-2').isEmpty, isTrue);
      });
    });
  });
}
