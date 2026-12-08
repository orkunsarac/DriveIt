import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:driveit_project/services/account_deletion_controller.dart';
import 'package:driveit_project/services/account_local_erasure.dart';
import 'package:driveit_project/services/gps_session_ownership.dart';
import 'package:driveit_project/services/gps_session_store.dart';
import 'package:driveit_project/services/legacy_claim_ledger.dart';
import 'package:driveit_project/services/owner_scoped_local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Receipt implements AccountDeletionReceiptStore {
  Map<String, dynamic>? value;
  @override
  Future<Map<String, dynamic>?> read(String? owner) async => value;
  @override
  Future<void> write(Map<String, dynamic> receipt) async {
    value = Map.of(receipt);
  }

  @override
  Future<void> remove(String owner) async {
    value = null;
  }
}

void main() {
  sqfliteFfiInit();
  final a = GpsOwner.account('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  final b = GpsOwner.account('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
  const request = 'aaaaaaaa-1234-4321-8765-aaaaaaaaaaaa';
  final namespace = 'legacy_namespace_v1:${'a' * 64}';
  late Directory root;
  late GpsOwnershipStore owners;
  late GpsSessionStore gps;
  late LegacyClaimLedger ledger;
  late _Receipt receipt;
  String? fault;
  late String journalId;
  Future<void> open() async {
    owners = await GpsOwnershipStore.open(
      factory: databaseFactoryFfi,
      path: '${root.path}/owners.db',
    );
    gps = await GpsSessionStore.open(
      factory: databaseFactoryFfi,
      path: '${root.path}/gps.db',
    );
    ledger = await LegacyClaimLedger.open(
      factory: databaseFactoryFfi,
      path: '${root.path}/claims.sqlite',
    );
  }

  Future<void> close() async {
    await gps.db.close();
    await owners.close();
    await ledger.close();
  }

  AccountLocalErasure job() => AccountLocalErasure(
    receipts: receipt,
    endpoint: 'fixture',
    ownership: owners,
    gps: gps,
    journalId: journalId,
    storeRoot: root,
    ledger: ledger,
    importRoot: root,
    boundary: (stage) async {
      if (fault == stage) throw StateError('fixture interruption');
    },
  );
  Future<void> run() => job().run(a.userId!, request);
  setUp(() async {
    fault = null;
    root = await Directory.systemTemp.createTemp('driveit_account_erasure_');
    journalId = sha256
        .convert(utf8.encode(await root.resolveSymbolicLinks()))
        .toString();
    await open();
    receipt = _Receipt()
      ..value = {
        'owner': a.userId,
        'requestId': request,
        'endpoint': 'fixture',
        'serverCompleted': true,
        'receiptToken': 'a' * 64,
      };
    for (final record in [('A', a), ('B', b), ('unknown', null)]) {
      final (id, owner) = record;
      if (owner != null) {
        final m = await owners.prepare(journalId, owner, plannedSessionId: id);
        final bound = await owners.bind(m.reservationId, id);
        await owners.beginTransfer(bound, owner.targetStore);
        final hive = await OwnerScopedLocalStore.open(
          root: root.path,
          owner: owner,
        );
        await hive.put(owner, 'drive_names', 'drive', id);
        await hive.close();
      }
      await gps.db.insert('sessions', {
        'id': id,
        'state': 'saved',
        'started_us': 1,
      });
      await gps.db.insert('points', {
        'session_id': id,
        'sequence': 1,
        'timestamp_us': 1,
        'payload': id,
      });
      await gps.db.insert('session_events', {
        'session_id': id,
        'kind': 'started',
        'occurred_us': 1,
      });
      await gps.db.insert('session_transfers', {
        'session_id': id,
        'drive_id': id,
        'manifest': id,
        'final_sequence': 1,
        'attempted_us': 1,
        'verified_us': 2,
      });
      await gps.db.insert('journal_maintenance', {
        'session_id': id,
        'drive_id': id,
        'final_sequence': 1,
        'verified_us': 2,
        'removed_us': 3,
      });
    }
    final claim = await ledger.reserve(namespace, 'fingerprint', a);
    final partition = Directory(
      '${root.path}/legacy_imports_v1/${claim.operationId}',
    );
    final imported = await OwnerScopedLocalStore.open(
      root: partition.path,
      owner: a,
    );
    await imported.put(a, 'drive_names', 'legacy', 'personal revision');
    await imported.close();
    await ledger.db.insert('owner_revisions', {
      'revision_id': 'fixture',
      'version': 1,
      'owner_uuid': a.userId,
      'source_revision': 'old',
      'source_fingerprint': 'fingerprint',
      'source_namespace': namespace,
      'import_fingerprint': 'fixture-import',
      'plan_fingerprint': 'fixture-plan',
      'state': 'preparing',
      'record_count': 1,
      'asset_count': 0,
      'created_us': 1,
      'updated_us': 1,
    });
    await ledger.db.insert('owner_revision_records', {
      'revision_id': 'fixture',
      'record_id': 'fixture-record',
      'group_name': 'drive_names',
      'logical_key': 'old',
      'source_identity': 'legacy-fixture',
      'origin': 'legacy',
      'content_sha256': 'fixture-content',
      'payload': Uint8List.fromList(utf8.encode('personal revision')),
    });
    await ledger.db.update('owner_revisions', {
      'state': 'verified',
      'evidence': '{}',
    });
    await ledger.db.update('owner_revisions', {'state': 'published'});
    final assets = Directory('${partition.path}/assets');
    await assets.create();
    final bytes = utf8.encode('fixture asset');
    await File('${assets.path}/fixture.bin').writeAsBytes(bytes);
    await ledger.commit(claim, (tx) async {
      await tx.insert('asset_receipts', {
        'operation_id': claim.operationId,
        'asset_id': 'fixture',
        'relative_path': 'assets/fixture.bin',
        'bytes': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      });
      return {'verified': true};
    });
    final other = await ledger.reserve(
      'legacy_namespace_v1:${'b' * 64}',
      'other',
      b,
    );
    await ledger.commit(other, (_) async => {'verified': true});
  });
  tearDown(() async {
    await close();
    await root.delete(recursive: true);
  });
  Future<List<Object?>> sessions() async => (await gps.db.query(
    'sessions',
    orderBy: 'id',
  )).map((r) => r['id']).toList();
  test('owner A erased, B history and SQLite protection survive', () async {
    Future<List<Object?>> protectedRecords() async => [
      for (final tab in [
        'sessions',
        'points',
        'session_events',
        'session_transfers',
        'journal_maintenance',
      ])
        await gps.db.query(
          tab,
          where:
              "${tab == 'sessions' ? 'id' : 'session_id'} IN ('B','unknown')",
          orderBy: 'rowid',
        ),
      for (final tab in ['ownership', 'transfers'])
        await owners.db.query(
          tab,
          where: 'target_store=?',
          whereArgs: [b.targetStore],
        ),
      await ledger.db.query(
        'claims',
        where: 'owner_uuid=?',
        whereArgs: [b.userId],
      ),
    ];
    final before = await protectedRecords();
    await run();
    expect(await protectedRecords(), before);
    expect(await sessions(), ['B', 'unknown']);
    expect(
      await gps.db.query('points', where: 'session_id=?', whereArgs: ['B']),
      hasLength(1),
    );
    await expectLater(
      gps.db.delete('points', where: 'session_id=?', whereArgs: ['B']),
      throwsA(isA<DatabaseException>()),
    );
    final hive = await OwnerScopedLocalStore.open(root: root.path, owner: b);
    expect(hive.read<String>(b, 'drive_names', 'drive'), 'B');
    await hive.close();
  });
  test('unknown and legacy data survive', () async {
    await run();
    expect(
      (await gps.db.query(
        'points',
        where: "session_id='unknown'",
      )).single['payload'],
      'unknown',
    );
  });
  test('missing server confirmation rejects all deletion', () async {
    receipt.value!['serverCompleted'] = false;
    await expectLater(run(), throwsStateError);
    expect(await sessions(), ['A', 'B', 'unknown']);
    expect(await owners.db.query('account_cleanup_jobs'), isEmpty);
  });
  for (final stage in [
    'gps_inside',
    'gps_committed',
    'owners_committed',
    'legacy_payload_removed',
  ]) {
    test('interruption and reopen at $stage', () async {
      fault = stage;
      await expectLater(run(), throwsStateError);
      expect(receipt.value, isNotNull);
      expect(
        (await owners.db.query('account_cleanup_jobs')).single['phase'],
        isNot('done'),
      );
      await close();
      await open();
      fault = null;
      await run();
      expect(await sessions(), ['B', 'unknown']);
      expect(
        (await owners.db.query('account_cleanup_jobs')).single['phase'],
        'done',
      );
    });
  }
  test('repeated cleanup is safe and legacy source is blocked', () async {
    await run();
    await run();
    await expectLater(
      ledger.reserve(namespace, 'different', b),
      throwsA(anything),
    );
    expect(await ledger.db.query('deleted_legacy_sources'), hasLength(1));
    expect(await ledger.db.query('owner_revision_records'), isEmpty);
    expect(await owners.db.query('ownership'), hasLength(1));
  });
  test('unbound reservation retains the receipt and all GPS data', () async {
    await owners.prepare(journalId, a, plannedSessionId: 'unfinished');
    await expectLater(run(), throwsStateError);
    expect(receipt.value, isNotNull);
    await expectLater(
      owners.recoverBinding(journalId, 'A', journalSessionExists: true),
      throwsStateError,
    );
    expect(
      (await owners.recoverBinding(
        journalId,
        'B',
        journalSessionExists: true,
      ))?.owner.userId,
      b.userId,
    );
    expect(await sessions(), ['A', 'B', 'unknown']);
    expect(
      (await owners.db.query('account_cleanup_jobs')).single['phase'],
      'planning',
    );
  });
  test(
    'sign-out and owner change by themselves preserve all records',
    () async {
      final first = await OwnerScopedLocalStore.open(root: root.path, owner: a);
      await first.close();
      final second = await OwnerScopedLocalStore.open(
        root: root.path,
        owner: b,
      );
      await second.close();
      expect(await sessions(), ['A', 'B', 'unknown']);
      expect(await owners.db.query('account_cleanup_jobs'), isEmpty);
    },
  );
  test(
    'erased owner cannot start GPS or reopen store for cloud restore',
    () async {
      await run();
      await expectLater(
        owners.prepare('journal', a),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        OwnerScopedLocalStore.open(root: root.path, owner: a),
        throwsStateError,
      );
    },
  );
  test(
    'controller retains completion until cleanup has verified every phase',
    () async {
      AccountDeletionController controller() => AccountDeletionController(
        endpoint: 'fixture',
        store: receipt,
        currentOwner: () => null,
        guard: (f) => f(),
        signOutLocal: (_) async {},
        send: (_) async => throw StateError('unexpected network'),
        cleanCompletedOwner: (_) => run(),
      );
      fault = 'before_verification_commit';
      final first = controller();
      await first.resume();
      expect(first.state, AccountDeletionState.failed);
      expect(receipt.value, isNotNull);
      fault = null;
      final next = controller();
      await next.resume();
      expect(next.state, AccountDeletionState.completed);
      expect(receipt.value, isNull);
      expect(await gps.db.query('account_erasure_scope'), isEmpty);
      expect(await owners.db.query('account_cleanup_sessions'), isEmpty);
      expect(await ledger.completedForOwner(a.userId!), isEmpty);
    },
  );
}
