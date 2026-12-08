import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'account_deletion_controller.dart';
import 'gps_session_ownership.dart';
import 'gps_session_store.dart';
import 'legacy_asset_transfer.dart';
import 'legacy_claim_ledger.dart';
import 'owner_scoped_local_store.dart';

/// Run before opening personal repositories, with the native producer idle.
/// The encrypted receipt is the authority; callers supply no session list.
class AccountLocalErasure {
  AccountLocalErasure({
    required this.receipts,
    required this.endpoint,
    required this.ownership,
    required this.gps,
    required this.journalId,
    required this.storeRoot,
    required this.ledger,
    required this.importRoot,
    this.boundary,
    this.requireIdle,
  });
  final AccountDeletionReceiptStore receipts;
  final String endpoint, journalId;
  final GpsOwnershipStore ownership;
  final GpsSessionStore gps;
  final Directory storeRoot, importRoot;
  final LegacyClaimLedger? ledger;
  final Future<void> Function(String stage)? boundary;
  final Future<void> Function()? requireIdle;

  Future<void> run(String ownerId, String request) async {
    final owner = GpsOwner.account(ownerId);
    final receipt = await receipts.read(ownerId);
    if (receipt == null ||
        receipt['serverCompleted'] != true ||
        receipt['owner'] != ownerId ||
        receipt['requestId'] != request ||
        receipt['endpoint'] != endpoint ||
        receipt['receiptToken'] is! String ||
        !RegExp(
          r'^[a-f0-9]{64}$',
        ).hasMatch(receipt['receiptToken'] as String) ||
        !RegExp(
          r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
        ).hasMatch(request)) {
      throw StateError('Verified completion required');
    }
    final digest = sha256
        .convert(
          utf8.encode(
            jsonEncode([endpoint, ownerId, request, receipt['receiptToken']]),
          ),
        )
        .toString();
    final journalRoot = await File(gps.db.path).parent.resolveSymbolicLinks();
    if (sha256.convert(utf8.encode(journalRoot)).toString() != journalId ||
        (await File(ownership.db.path).parent.resolveSymbolicLinks()) !=
            journalRoot ||
        File(gps.db.path).uri.pathSegments.last != 'gps.db' ||
        File(ownership.db.path).uri.pathSegments.last != 'owners.db') {
      throw StateError('Journal pair mismatch');
    }
    var phase = await ownership.db.transaction((tx) async {
      final prior = await tx.query(
        'account_cleanup_jobs',
        where: 'owner=?',
        whereArgs: [ownerId],
      );
      if (prior.isNotEmpty) {
        final job = prior.single;
        if (job['request_id'] != request ||
            (job['phase'] != 'done' && job['receipt_digest'] != digest) ||
            job['journal_id'] != journalId) {
          throw StateError('Cleanup identity mismatch');
        }
        return job['phase'] as String;
      }
      await tx.insert('account_cleanup_jobs', {
        'owner': ownerId,
        'target_store': owner.targetStore,
        'request_id': request,
        'receipt_digest': digest,
        'journal_id': journalId,
        'phase': 'planning',
      });
      return 'planning';
    });
    await OwnerScopedLocalStore.sealDeletedAccount(storeRoot, owner);
    await requireIdle?.call();
    if (ledger == null &&
        await Directory('${importRoot.path}/legacy_imports_v1').exists()) {
      throw StateError('Import ownership ledger required');
    }
    if (phase == 'planning') {
      await _sealScope(request, owner);
      phase = 'sealed';
    }
    final scope = await ownership.db.query(
      'account_cleanup_sessions',
      where: 'request_id=?',
      whereArgs: [request],
    );
    final ids = scope.map((s) => s['session_id'] as String).toList();
    if (phase == 'sealed') {
      await _eraseGps(request, digest, ids, owner);
      phase = 'gps';
    }
    if (phase == 'gps') {
      await _eraseOwnerBindings(request, owner, ids, scope);
      phase = 'owners';
    }
    if (phase == 'owners') {
      await _eraseLegacy(request, owner);
      phase = 'legacy';
    }
    if (phase == 'legacy') {
      await OwnerScopedLocalStore.eraseAccountDirectory(
        root: storeRoot,
        owner: owner,
        request: request,
      );
      await _advance(request, 'legacy', 'hive');
      phase = 'hive';
    }
    if (phase == 'hive') {
      await _verifyAndComplete(request, owner, ids);
    }
    await gps.db.delete(
      'account_erasure_commits',
      where: 'request_id=? AND scope_digest=?',
      whereArgs: [request, digest],
    );
  }

  Future<void> _sealScope(String request, GpsOwner owner) async {
    final ownerId = owner.userId!;
    final claims =
        await ledger?.db.query(
          'claims',
          where: 'owner_uuid=?',
          whereArgs: [ownerId],
        ) ??
        [];
    await ownership.db.transaction((tx) async {
      final rows = await tx.query(
        'ownership',
        where: 'user_id=? OR target_store=?',
        whereArgs: [ownerId, owner.targetStore],
      );
      for (final row in rows) {
        final manifest = GpsOwnershipManifest(row);
        if (row['target_store'] != owner.targetStore ||
            manifest.owner.targetStore != owner.targetStore ||
            manifest.journalId != journalId ||
            row['session_id'] == null ||
            (row['planned_session_id'] != null &&
                row['planned_session_id'] != row['session_id']) ||
            manifest.state != 'ready' ||
            !manifest.provenance.isProven ||
            manifest.sessionId == null) {
          throw StateError('Ambiguous session ownership');
        }
        final matches = await tx.query(
          'ownership',
          where: 'journal_id=? AND (session_id=? OR planned_session_id=?)',
          whereArgs: [journalId, manifest.sessionId, manifest.sessionId],
        );
        if (matches.length != 1) {
          throw StateError('Conflicting session ownership');
        }
        await tx.insert('account_cleanup_sessions', {
          'request_id': request,
          'reservation_id': manifest.reservationId,
          'journal_id': journalId,
          'session_id': manifest.sessionId,
        });
      }
      final conflicts = await tx.rawQuery(
        '''
      SELECT 1 FROM transfers t WHERE
      (t.target_store=? AND NOT EXISTS(SELECT 1 FROM account_cleanup_sessions s WHERE
        s.request_id=? AND s.journal_id=t.journal_id AND s.session_id=t.session_id))
      OR (t.target_store<>? AND EXISTS(SELECT 1 FROM account_cleanup_sessions s WHERE
        s.request_id=? AND s.journal_id=t.journal_id AND s.session_id=t.session_id))
    ''',
        [owner.targetStore, request, owner.targetStore, request],
      );
      if (conflicts.isNotEmpty) {
        throw StateError('Ambiguous transfer ownership');
      }
      for (final claim in claims) {
        final operation = sha256
            .convert(
              utf8.encode(
                jsonEncode([
                  'legacy_import_v1',
                  claim['source_namespace'],
                  claim['fingerprint'],
                  owner.targetStore,
                ]),
              ),
            )
            .toString();
        if (!RegExp(
              r'^legacy_namespace_v1:[a-f0-9]{64}$',
            ).hasMatch(claim['source_namespace'] as String) ||
            claim['state'] != 'completed' ||
            operation != claim['operation_id']) {
          throw StateError('Unproven legacy claim');
        }
        await tx.insert('account_cleanup_claims', {
          'request_id': request,
          'namespace': claim['source_namespace'],
          'operation_id': operation,
        });
      }
      await tx.update(
        'account_cleanup_jobs',
        {'phase': 'sealed'},
        where: 'request_id=? AND phase=?',
        whereArgs: [request, 'planning'],
      );
    });
  }

  Future<void> _eraseGps(
    String request,
    String digest,
    List<String> ids,
    GpsOwner owner,
  ) async {
    final ownerId = owner.userId!;
    await gps.db.transaction((tx) async {
      final commit = await tx.query(
        'account_erasure_commits',
        where: 'request_id=?',
        whereArgs: [request],
      );
      if (commit.isNotEmpty) {
        if (commit.single['scope_digest'] != digest) {
          throw StateError('GPS commit identity conflict');
        }
        await _verifyGps(tx, ids);
        return;
      }
      final requestedIds = ids.toSet();
      for (final row in await ownership.db.query(
        'ownership',
        where: 'user_id=?',
        whereArgs: [ownerId],
      )) {
        if (!requestedIds.remove(row['session_id']) ||
            row['target_store'] != owner.targetStore ||
            row['journal_id'] != journalId ||
            row['state'] != 'ready') {
          throw StateError('Sealed GPS bindings changed');
        }
      }
      if (requestedIds.isNotEmpty) throw StateError('Unbound GPS scope');
      await tx.insert('account_erasure_commits', {
        'request_id': request,
        'scope_digest': digest,
      });
      for (final id in ids) {
        if ((await tx.query(
              'sessions',
              columns: ['id'],
              where: 'id=?',
              whereArgs: [id],
            )).length !=
            1) {
          throw StateError('Sealed session missing');
        }
        await tx.insert('account_erasure_scope', {
          'session_id': id,
          'request_id': request,
          'scope_digest': digest,
        });
        for (final table in _gpsChildren) {
          await tx.delete(table, where: 'session_id=?', whereArgs: [id]);
          if (table == 'points') await boundary?.call('gps_inside');
        }
        await tx.delete(
          'account_erasure_scope',
          where: 'request_id=? AND session_id=?',
          whereArgs: [request, id],
        );
        await tx.delete('sessions', where: 'id=?', whereArgs: [id]);
      }
      await _verifyGps(tx, ids);
    });
    await boundary?.call('gps_committed');
    await _advance(request, 'sealed', 'gps');
  }

  Future<void> _eraseOwnerBindings(
    String request,
    GpsOwner owner,
    List<String> ids,
    List<Map<String, Object?>> scope,
  ) async {
    final ownerId = owner.userId!;
    await _verifyGps(gps.db, ids);
    await ownership.db.transaction((tx) async {
      for (final s in scope) {
        await tx.delete(
          'transfers',
          where: 'journal_id=? AND session_id=? AND target_store=?',
          whereArgs: [journalId, s['session_id'], owner.targetStore],
        );
        final removed = await tx.delete(
          'ownership',
          where: 'reservation_id=? AND user_id=? AND session_id=?',
          whereArgs: [s['reservation_id'], ownerId, s['session_id']],
        );
        if (removed != 1) throw StateError('Owner scope changed');
      }
      await _verifyOwner(tx, owner);
      await tx.update(
        'account_cleanup_jobs',
        {'phase': 'owners'},
        where: 'request_id=? AND phase=?',
        whereArgs: [request, 'gps'],
      );
    });
    await boundary?.call('owners_committed');
  }

  Future<void> _eraseLegacy(String request, GpsOwner owner) async {
    final ownerId = owner.userId!;
    final sealedClaims = await ownership.db.query(
      'account_cleanup_claims',
      where: 'request_id=?',
      whereArgs: [request],
    );
    for (final claim in sealedClaims) {
      final operation = claim['operation_id'] as String;
      final workspace = Directory(
        '${importRoot.path}/legacy_imports_v1/$operation',
      );
      if (await workspace.exists()) {
        await OwnerAssetTransfer.noLinks(
          workspace.path,
          trustedRoot: importRoot.path,
        );
        // The entire import partition was allocated to this immutable claim.
        await OwnerScopedLocalStore.eraseAccountDirectory(
          root: workspace,
          owner: owner,
          request: request,
        );
        final namespaces = Directory('${workspace.path}/owner_stores_v1');
        final allowed = sha256
            .convert(utf8.encode(owner.targetStore))
            .toString();
        await for (final entry in namespaces.list()) {
          if (entry.uri.pathSegments.where((s) => s.isNotEmpty).last !=
              '$allowed.account-deleted') {
            throw StateError('Unexpected import partition owner');
          }
        }
        final workspacePath = await workspace.resolveSymbolicLinks();
        final assets = Directory(
          '$workspacePath${Platform.pathSeparator}assets',
        );
        await OwnerAssetTransfer.noLinks(
          assets.path,
          trustedRoot: workspacePath,
        );
        if (await assets.exists()) {
          final evidence = await ledger!.db.query(
            'asset_receipts',
            where: 'operation_id=?',
            whereArgs: [operation],
          );
          await for (final file in assets.list(followLinks: false)) {
            if (file is! File) throw StateError('Unproven legacy asset');
            final name = 'assets/${file.uri.pathSegments.last}';
            final proof = evidence.where((r) => r['relative_path'] == name);
            if (proof.length != 1 ||
                await file.length() != proof.single['bytes'] ||
                (await sha256.bind(file.openRead()).first).toString() !=
                    proof.single['sha256']) {
              throw StateError('Legacy asset evidence mismatch');
            }
            await file.delete();
          }
          await assets.delete();
        }
        await Directory('${namespaces.path}/$allowed.account-deleted').delete();
        await namespaces.delete();
        // Non-recursive: a foreign or unproven file holds the job pending.
        await workspace.delete();
      }
      await ledger!.erasePersonalSource(
        namespace: claim['namespace'] as String,
        ownerUuid: ownerId,
        boundary: (s) async {
          await boundary?.call('legacy_$s');
        },
      );
    }
    await _advance(request, 'owners', 'legacy');
  }

  Future<void> _verifyAndComplete(
    String request,
    GpsOwner owner,
    List<String> ids,
  ) async {
    final ownerId = owner.userId!;
    await _verifyGps(gps.db, ids);
    await _verifyOwner(ownership.db, owner);
    final ownerHash = sha256.convert(utf8.encode(owner.targetStore));
    final hivePath = '${storeRoot.path}/owner_stores_v1/$ownerHash';
    if (!await Directory('$hivePath.account-deleted').exists() ||
        await FileSystemEntity.type(hivePath, followLinks: false) !=
            FileSystemEntityType.notFound ||
        await FileSystemEntity.type(
              '${storeRoot.path}/owner_stores_v1/.erasing-$request',
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
      throw StateError('Owner storage cleanup incomplete');
    }
    for (final claim in await ownership.db.query(
      'account_cleanup_claims',
      where: 'request_id=?',
      whereArgs: [request],
    )) {
      if (ledger == null ||
          (await ledger!.db.query(
                'deleted_legacy_sources',
                where: 'source_namespace=?',
                whereArgs: [claim['namespace']],
              )).length !=
              1 ||
          await FileSystemEntity.type(
                '${importRoot.path}/legacy_imports_v1/${claim['operation_id']}',
                followLinks: false,
              ) !=
              FileSystemEntityType.notFound) {
        throw StateError('Legacy cleanup incomplete');
      }
    }
    if (ledger != null) {
      for (final table in [
        'claims',
        'owner_revisions',
        'owner_revision_pointer',
        'import_visibility',
      ]) {
        if ((await ledger!.db.query(
          table,
          where: 'owner_uuid=?',
          whereArgs: [ownerId],
          limit: 1,
        )).isNotEmpty) {
          throw StateError('Personal legacy rows remain');
        }
      }
    }
    await boundary?.call('before_verification_commit');
    await ownership.db.transaction((tx) async {
      for (final table in [
        'account_cleanup_sessions',
        'account_cleanup_claims',
      ]) {
        await tx.delete(table, where: 'request_id=?', whereArgs: [request]);
      }
      await tx.update(
        'account_cleanup_jobs',
        {'phase': 'done', 'receipt_digest': null},
        where: 'request_id=? AND phase=?',
        whereArgs: [request, 'hive'],
      );
    });
  }

  static const _gpsChildren = [
    'points',
    'session_events',
    'current_session',
    'journal_maintenance',
    'session_transfers',
  ];
  Future<void> _verifyGps(DatabaseExecutor db, List<String> ids) async {
    for (final id in ids) {
      for (final table in [
        ..._gpsChildren,
        'sessions',
        'account_erasure_scope',
      ]) {
        final column = table == 'sessions' ? 'id' : 'session_id';
        if ((await db.query(
          table,
          columns: [column],
          where: '$column=?',
          whereArgs: [id],
          limit: 1,
        )).isNotEmpty) {
          throw StateError('GPS cleanup incomplete');
        }
      }
    }
    if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw StateError('Journal integrity failure');
    }
  }

  Future<void> _verifyOwner(DatabaseExecutor db, GpsOwner owner) async {
    for (final table in ['ownership', 'transfers']) {
      if ((await db.query(
        table,
        where: 'target_store=?',
        whereArgs: [owner.targetStore],
        limit: 1,
      )).isNotEmpty) {
        throw StateError('Owner rows remain');
      }
    }
  }

  Future<void> _advance(String request, String from, String to) async {
    final n = await ownership.db.update(
      'account_cleanup_jobs',
      {'phase': to},
      where: 'request_id=? AND phase=?',
      whereArgs: [request, from],
    );
    if (n != 1) throw StateError('Cleanup phase changed');
  }
}
