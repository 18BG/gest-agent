import 'package:glados/glados.dart';
import 'package:uuid/uuid.dart';

/// **Feature: offline-sync, Property 1: Local ID uniqueness**
/// *For any* two items created offline (clients or operations), their localIds
/// SHALL be unique (UUID collision probability negligible).
/// **Validates: Requirements 2.1, 2.2**

void main() {
  group('LocalDatabase - Local ID Uniqueness', () {
    /// Property 1: Local ID uniqueness
    /// For any batch of generated UUIDs, all IDs must be unique
    Glados(any.positiveIntOrZero.map((n) => (n % 100) + 10)).test(
      'Property 1: Local ID uniqueness - generated UUIDs are unique',
      (count) {
        final uuid = Uuid();
        final generatedIds = <String>{};

        // Generate 'count' UUIDs (between 10 and 109)
        for (var i = 0; i < count; i++) {
          final localId = uuid.v4();
          
          // Each new ID must not already exist in the set
          expect(
            generatedIds.contains(localId),
            isFalse,
            reason: 'UUID collision detected: $localId was generated twice',
          );
          
          generatedIds.add(localId);
        }

        // Verify all IDs are unique by checking set size equals count
        expect(
          generatedIds.length,
          equals(count),
          reason: 'Expected $count unique IDs but got ${generatedIds.length}',
        );
      },
    );

    /// Additional property: UUID format validation
    /// All generated UUIDs must conform to UUID v4 format
    Glados(any.positiveIntOrZero.map((n) => (n % 50) + 5)).test(
      'Property 1b: Generated UUIDs conform to v4 format',
      (count) {
        final uuid = Uuid();
        // UUID v4 regex pattern
        final uuidV4Pattern = RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          caseSensitive: false,
        );

        for (var i = 0; i < count; i++) {
          final localId = uuid.v4();
          
          expect(
            uuidV4Pattern.hasMatch(localId),
            isTrue,
            reason: 'Generated ID "$localId" does not match UUID v4 format',
          );
        }
      },
    );

    /// Unit test: Simulating client and operation creation with unique IDs
    test('Client and Operation localIds are unique when created', () {
      final uuid = Uuid();
      final allIds = <String>{};

      // Simulate creating 50 clients
      for (var i = 0; i < 50; i++) {
        final clientLocalId = uuid.v4();
        expect(allIds.add(clientLocalId), isTrue,
            reason: 'Client localId collision');
      }

      // Simulate creating 100 operations
      for (var i = 0; i < 100; i++) {
        final operationLocalId = uuid.v4();
        expect(allIds.add(operationLocalId), isTrue,
            reason: 'Operation localId collision');
      }

      // Total unique IDs should be 150
      expect(allIds.length, equals(150));
    });
  });
}
