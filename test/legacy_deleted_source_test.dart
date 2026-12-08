import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:driveit_project/services/legacy_claim_ledger.dart';
import 'package:driveit_project/services/gps_session_ownership.dart';

const a = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const b = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
final sourceA = 'legacy_namespace_v1:${'a' * 64}';
final sourceB = 'legacy_namespace_v1:${'b' * 64}';

void main() {
  sqfliteFfiInit();
  late Directory root;
  late LegacyClaimLedger ledger;
  Future<void> seed(String namespace, String owner, String revision) async {
    final claim = await ledger.reserve(
      namespace,
      'fingerprint',
      GpsOwner.account(owner),
    );
    await ledger.commit(claim, (_) async => {'verified': true});
    await ledger.db.insert('owner_revisions', {
      'revision_id': revision,
      'version': 1,
      'owner_uuid': owner,
      'source_revision': 'source',
      'source_fingerprint': 'source-hash',
      'source_namespace': namespace,
      'import_fingerprint': 'fingerprint',
      'plan_fingerprint': revision,
      'state': 'preparing',
      'record_count': 1,
      'asset_count': 0,
      'created_us': 1,
      'updated_us': 1,
    });
    await ledger.db.insert('owner_revision_records', {
      'revision_id': revision,
      'record_id': 'record',
      'group_name': 'drives',
      'logical_key': 'drive',
      'source_identity': 'source-id',
      'origin': 'owner',
      'content_sha256': 'hash',
      'payload': Uint8List.fromList([1, 2, 3]),
    });
    await ledger.db.update(
      'owner_revisions',
      {'state': 'verified', 'evidence': '{}'},
      where: 'revision_id=?',
      whereArgs: [revision],
    );
    await ledger.db.update(
      'owner_revisions',
      {'state': 'published'},
      where: 'revision_id=?',
      whereArgs: [revision],
    );
    await ledger.db.insert('owner_revision_pointer', {
      'owner_uuid': owner,
      'revision_id': revision,
      'generation': 1,
      'updated_us': 1,
    });
    await ledger.db.insert('import_visibility', {
      'source_namespace': namespace,
      'fingerprint': 'fingerprint',
      'owner_uuid': owner,
      'revision_id': revision,
      'operation_id': claim.operationId,
      'generation': 1,
      'visible_us': 1,
    });
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('driveit_deleted_source_');
    ledger = await LegacyClaimLedger.open(
      factory: databaseFactoryFfi,
      path: '${root.path}/claims.db',
    );
    await seed(sourceA, a, 'revision-a');
    await seed(sourceB, b, 'revision-b');
  });
  tearDown(() async {
    await ledger.close();
    await root.delete(recursive: true);
  });
  Future<void> erase() =>
      ledger.erasePersonalSource(namespace: sourceA, ownerUuid: a);

  test(
    'deleted source cannot be assigned to another account, including raw SQL',
    () async {
      final old = (await ledger.db.query(
        'claims',
        where: 'source_namespace=?',
        whereArgs: [sourceA],
      )).single;
      await erase();
      await expectLater(
        ledger.reserve(sourceA, 'new-fingerprint', GpsOwner.account(b)),
        throwsA(anything),
      );
      await expectLater(
        ledger.db.insert('claims', {...old, 'owner_uuid': b}),
        throwsA(anything),
      );
      await expectLater(ledger.get(sourceA), throwsA(anything));
    },
  );
  test(
    'protected personal payload is removable only through scoped erasure',
    () async {
      await expectLater(
        ledger.db.delete(
          'owner_revision_records',
          where: 'revision_id=?',
          whereArgs: ['revision-a'],
        ),
        throwsA(anything),
      );
      await erase();
      expect(
        await ledger.db.query(
          'owner_revision_records',
          where: 'revision_id=?',
          whereArgs: ['revision-a'],
        ),
        isEmpty,
      );
      final tombstone = (await ledger.db.query(
        'deleted_legacy_sources',
      )).single;
      expect(tombstone.keys.toSet(), {'source_namespace', 'deleted_us'});
      expect(tombstone.values.contains(a), isFalse);
      expect(await ledger.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await ledger.db.query('legacy_erasure_scope'), isEmpty);
    },
  );
  test(
    'other owner ownership, payload and visibility remain identical',
    () async {
      final tables = [
        'claims',
        'owner_revisions',
        'owner_revision_records',
        'owner_revision_pointer',
        'import_visibility',
      ];
      final before = {
        for (final table in tables) table: await ledger.db.query(table),
      };
      await erase();
      for (final table in tables) {
        final rows = await ledger.db.query(table);
        expect(rows, [before[table]!.last]);
      }
    },
  );
  test('normal imports and completed retries still work', () async {
    final c = await ledger.reserve('new-source', 'fp', GpsOwner.account(a));
    await ledger.attempt(c);
    await ledger.commit(c, (_) async => {'ok': true});
    expect(
      (await ledger.reserve('new-source', 'fp', GpsOwner.account(a))).completed,
      isTrue,
    );
    expect((await ledger.get(sourceB))!.completed, isTrue);
  });
  test(
    'interruption rolls back; reopen and repeated erasure retain protection',
    () async {
      for (final stage in ['tombstone', 'payload_removed', 'verified']) {
        await expectLater(
          ledger.erasePersonalSource(
            namespace: sourceA,
            ownerUuid: a,
            boundary: (current) async {
              if (stage == current) throw StateError('simulated interruption');
            },
          ),
          throwsStateError,
        );
        await ledger.close();
        ledger = await LegacyClaimLedger.open(
          factory: databaseFactoryFfi,
          path: '${root.path}/claims.db',
        );
        expect((await ledger.get(sourceA))!.owner.userId, a);
        expect(await ledger.db.query('deleted_legacy_sources'), isEmpty);
        await expectLater(
          ledger.reserve(sourceA, 'fp', GpsOwner.account(b)),
          throwsA(anything),
        );
      }
      await erase();
      await ledger.close();
      ledger = await LegacyClaimLedger.open(
        factory: databaseFactoryFfi,
        path: '${root.path}/claims.db',
      );
      await erase();
      expect(await ledger.db.query('deleted_legacy_sources'), hasLength(1));
      await expectLater(
        ledger.reserve(sourceA, 'fp', GpsOwner.account(b)),
        throwsA(anything),
      );
    },
  );
  test('unknown, conflicting and unproven ownership fail closed', () async {
    await expectLater(
      ledger.erasePersonalSource(namespace: sourceA, ownerUuid: b),
      throwsA(anything),
    );
    await expectLater(
      ledger.erasePersonalSource(namespace: 'legacy-path', ownerUuid: a),
      throwsA(anything),
    );
    await ledger.db.insert('owner_revisions', {
      'revision_id': 'conflict',
      'version': 1,
      'owner_uuid': b,
      'source_revision': 'source',
      'source_fingerprint': 'hash',
      'source_namespace': sourceA,
      'import_fingerprint': 'fp',
      'plan_fingerprint': 'other',
      'state': 'preparing',
      'record_count': 0,
      'asset_count': 0,
      'created_us': 1,
      'updated_us': 1,
    });
    await expectLater(erase(), throwsA(anything));
    expect((await ledger.get(sourceA))!.owner.userId, a);
    expect(await ledger.db.query('deleted_legacy_sources'), isEmpty);
  });
}
