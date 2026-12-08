import 'dart:convert';
import 'dart:io';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_bootstrap.dart';
import '../config/play_release_profile.dart';
import '../config/supabase_environment_policy.dart';
import '../config/supabase_public_key_policy.dart';
import 'account_deletion_controller.dart';
import 'owner_profile_gateway.dart';
import 'supabase_account_service.dart';
import 'account_local_erasure.dart';
import 'owned_foreground_bootstrap.dart';
import 'gps_session_store.dart';
import 'gps_session_ownership.dart';
import 'legacy_claim_ledger.dart';
import 'legacy_asset_transfer.dart';
import 'owner_session_vault.dart';

class SecureAccountDeletionReceiptStore implements AccountDeletionReceiptStore {
  SecureAccountDeletionReceiptStore(this.endpoint);
  final String endpoint;
  final FlutterSecureStorage storage = const FlutterSecureStorage();
  String get pointer =>
      'driveit.deletion.last.${AccountDeletionController.receiptKey(endpoint, 'pointer')}';
  String key(String owner) =>
      'driveit.deletion.${AccountDeletionController.receiptKey(endpoint, owner)}';
  @override
  Future<Map<String, dynamic>?> read(String? owner) async {
    final selected = owner ?? await storage.read(key: pointer);
    if (selected == null) return null;
    final value = await storage.read(key: key(selected));
    return value == null ? null : jsonDecode(value) as Map<String, dynamic>;
  }

  @override
  Future<void> write(Map<String, dynamic> receipt) async {
    final owner = receipt['owner'] as String;
    await storage.write(key: key(owner), value: jsonEncode(receipt));
    await storage.write(key: pointer, value: owner);
  }

  @override
  Future<void> remove(String owner) async {
    await storage.delete(key: key(owner));
    if (await storage.read(key: pointer) == owner) {
      await storage.delete(key: pointer);
    }
  }
}

/// Play's request action uses a credential-pinned owner gateway. Receipt-only
/// `run` calls intentionally send no Authorization header: after the server
/// revokes the account session, the random receipt is the recovery capability.
class OwnerScopedAccountDeletionTransport {
  OwnerScopedAccountDeletionTransport({
    required this.endpoint,
    required this.publicKey,
    required this.applicationId,
    required this.gatewayForOwner,
    this.receiptClient,
    this.strictDev = false,
    this.approvedProdProjectRef = const String.fromEnvironment(
      'DRIVEIT_APPROVED_PROD_PROJECT_REF',
    ),
  });

  final String endpoint;
  final String publicKey;
  final String applicationId;
  final String approvedProdProjectRef;
  final bool strictDev;
  final OwnerProfileGateway Function(String owner) gatewayForOwner;
  final http.Client? receiptClient;

  static final _requestIdPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final _receiptPattern = RegExp(r'^[0-9a-f]{64}$');

  Future<AccountDeletionReply> send(Map<String, dynamic> body) async {
    _requirePlayProject();
    final action = body['action'];
    if (action == 'request') return _request(body);
    if (action == 'run') return _resume(body);
    throw StateError('Deletion action is not allowed');
  }

  void _requirePlayProject() {
    if (!SupabasePublicKeyPolicy.permits(publicKey) ||
        !SupabaseEnvironmentPolicy.permits(
          applicationId: applicationId,
          url: endpoint,
          approvedProdProjectRef: approvedProdProjectRef,
          strictDev: strictDev,
        )) {
      throw StateError('Account deletion project is not approved');
    }
  }

  Future<AccountDeletionReply> _request(Map<String, dynamic> body) async {
    final owner = body['expectedOwner'];
    final requestId = body['requestId'];
    final receiptToken = body['receiptToken'];
    if (owner is! String ||
        owner.isEmpty ||
        requestId is! String ||
        !_requestIdPattern.hasMatch(requestId) ||
        receiptToken is! String ||
        !_receiptPattern.hasMatch(receiptToken) ||
        body['confirm'] != 'DELETE_MY_ACCOUNT' ||
        body['password'] is! String ||
        (body['password'] as String).isEmpty) {
      throw StateError('Account deletion confirmation is invalid');
    }
    return gatewayForOwner(owner).run((client, uid) async {
      if (uid != owner || body['expectedOwner'] != uid) {
        throw StateError('Account deletion owner mismatch');
      }
      final requestBody = <String, Object?>{
        'action': 'request',
        'requestId': requestId,
        'receiptToken': receiptToken,
        'expectedOwner': uid,
        'confirm': 'DELETE_MY_ACCOUNT',
        'password': body['password'],
      };
      try {
        final response = await client.functions
            .invoke('delete-account', body: requestBody)
            .timeout(const Duration(seconds: 30));
        return (status: response.status, body: _map(response.data));
      } on FunctionException catch (error) {
        return (status: error.status, body: _map(error.details));
      }
    });
  }

  Future<AccountDeletionReply> _resume(Map<String, dynamic> body) async {
    final requestId = body['requestId'];
    final token = body['receiptToken'];
    if (requestId is! String ||
        !_requestIdPattern.hasMatch(requestId) ||
        token is! String ||
        !_receiptPattern.hasMatch(token)) {
      throw StateError('Account deletion receipt is invalid');
    }
    final root = Uri.parse(endpoint);
    final uri = root.replace(path: '/functions/v1/delete-account');
    final client = receiptClient ?? http.Client();
    final ownsClient = receiptClient == null;
    try {
      final response = await client
          .post(
            uri,
            headers: {'apikey': publicKey, 'content-type': 'application/json'},
            body: jsonEncode({
              'action': 'run',
              'requestId': requestId,
              'receiptToken': token,
            }),
          )
          .timeout(const Duration(seconds: 30));
      return (status: response.statusCode, body: _decodeMap(response.body));
    } finally {
      if (ownsClient) client.close();
    }
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  static Map<String, dynamic> _decodeMap(String value) {
    try {
      return _map(jsonDecode(value));
    } on FormatException {
      return <String, dynamic>{};
    }
  }
}

abstract final class AccountDeletionRuntime {
  static const localErasureEnabled = bool.fromEnvironment(
    'DRIVEIT_LOCAL_ACCOUNT_ERASURE_ENABLED',
  );

  /// Only local terminal receipts are resumed here. Never submit an account
  /// deletion request or use a user session during cold-start recovery.
  static Future<void> recoverLocalErasureAtStartup() async {
    if (SupabaseConfig.url.isEmpty) return;
    final store = SecureAccountDeletionReceiptStore(SupabaseConfig.url);
    final saved = await store.storage.readAll();
    for (final entry in saved.entries.toList(growable: false)) {
      if (!entry.key.startsWith('driveit.deletion.') ||
          entry.key.startsWith('driveit.deletion.last.')) {
        continue;
      }
      final receipt = jsonDecode(entry.value) as Map<String, dynamic>;
      if (receipt['endpoint'] != store.endpoint ||
          receipt['serverCompleted'] != true) {
        continue;
      }
      final owner = receipt['owner'] as String;
      if (entry.key != store.key(owner)) {
        throw StateError('Recovery receipt mismatch');
      }
      if (await _cleanLocal(store, receipt, deferFenced: true)) {
        await store.remove(owner);
      }
    }
  }

  static Future<bool> _cleanLocal(
    SecureAccountDeletionReceiptStore store,
    Map<String, dynamic> receipt, {
    bool deferFenced = false,
  }) async {
    final support = await getApplicationSupportDirectory();
    final descriptor = await OwnedForegroundBootstrap.prepareForProduction();
    for (final path in [descriptor.journalPath, descriptor.sidecarPath]) {
      await OwnerAssetTransfer.noLinks(path, trustedRoot: descriptor.root);
    }
    if (await File(descriptor.journalPath).exists() !=
        await File(descriptor.sidecarPath).exists()) {
      throw StateError('Incomplete owner journal pair');
    }
    final owners = await GpsOwnershipStore.open(
      factory: databaseFactory,
      path: descriptor.sidecarPath,
    );
    try {
      final gps = await GpsSessionStore.open(
        factory: databaseFactory,
        path: descriptor.journalPath,
      );
      try {
        // LegacyAccountImporter is dormant in production. When an import
        // partition is present, require its matching ledger before cleanup.
        final (importRoot, ledger) = await openLegacyErasureInputs(
          support,
          databaseFactory,
        );
        try {
          final owner = receipt['owner'] as String;
          var fenced = false;
          try {
            await AccountLocalErasure(
              receipts: store,
              endpoint: store.endpoint,
              ownership: owners,
              requireIdle: () async {
                fenced = true;
                if (!localErasureEnabled) {
                  throw StateError('Local erasure disabled');
                }
                if (await FlutterForegroundTask.isRunningService) {
                  throw StateError('Native producer is running');
                }
              },
              gps: gps,
              journalId: descriptor.journalId,
              storeRoot: support,
              importRoot: importRoot,
              ledger: ledger,
            ).run(owner, receipt['requestId'] as String);
          } catch (_) {
            if (deferFenced && fenced) return false;
            rethrow;
          }
          final vault = OwnerSessionVault(const AndroidOwnerSessionStorage());
          if ((await vault.load())?.user.id == owner) await vault.clear();
          return true;
        } finally {
          await ledger?.close();
        }
      } finally {
        await gps.db.close();
      }
    } finally {
      await owners.close();
    }
  }

  static const _configuredEnabled =
      PlayReleaseProfile.selected ||
      bool.fromEnvironment('DRIVEIT_ACCOUNT_DELETION_ENABLED');

  static Future<(Directory, LegacyClaimLedger?)> openLegacyErasureInputs(
    Directory support,
    DatabaseFactory factory,
  ) async {
    final base = await support.resolveSymbolicLinks();
    final roots = <Directory>[];
    for (final root in [Directory(base), Directory('$base/imports')]) {
      final partition = Directory('${root.path}/legacy_imports_v1');
      await OwnerAssetTransfer.noLinks(partition.path, trustedRoot: base);
      final type = await FileSystemEntity.type(
        partition.path,
        followLinks: false,
      );
      if (type == FileSystemEntityType.directory) {
        roots.add(root);
      } else if (type != FileSystemEntityType.notFound) {
        throw StateError('Invalid legacy partition');
      }
    }
    if (roots.length > 1) throw StateError('Ambiguous legacy import root');
    final path = '$base/claims.sqlite';
    await OwnerAssetTransfer.noLinks(path, trustedRoot: base);
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      for (final suffix in ['-wal', '-shm', '-journal']) {
        if (await FileSystemEntity.type('$path$suffix', followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('Incomplete legacy ledger');
        }
      }
      if (roots.isNotEmpty) {
        throw StateError('Import ownership ledger required');
      }
      return (support, null);
    }
    if (type != FileSystemEntityType.file) {
      throw StateError('Invalid import ledger');
    }
    for (final suffix in ['-wal', '-shm', '-journal']) {
      await OwnerAssetTransfer.noLinks('$path$suffix', trustedRoot: base);
    }
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      if (![1, 2, 3].contains(await db.getVersion()) ||
          (await db.rawQuery('PRAGMA quick_check')).single.values.single !=
              'ok' ||
          (await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty ||
          (await db.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('claims','asset_receipts','record_receipts')",
              )).length !=
              3) {
        throw StateError('Unrecognized import ledger');
      }
    } finally {
      await db.close();
    }
    return (
      roots.isEmpty ? support : roots.single,
      await LegacyClaimLedger.open(factory: factory, path: path),
    );
  }

  static bool get enabled {
    if (!_configuredEnabled || !localErasureEnabled) return false;
    if (PlayReleaseProfile.selected && !SupabaseBootstrap.isInitialized) {
      return false;
    }
    if (!SupabaseBootstrap.usesControlledAuth) return true;
    try {
      SupabaseAccountService.instance.requireAccountDeletionLease();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Existing receipts can outlive the session revoked by the server. This
  /// exposes recovery only; the request transport still requires a live lease.
  static bool get recoveryEnabled {
    if (!_configuredEnabled || !SupabaseBootstrap.isInitialized) return false;
    if (!SupabaseBootstrap.usesControlledAuth) return true;
    return SupabasePublicKeyPolicy.permits(SupabaseConfig.publishableKey) &&
        SupabaseEnvironmentPolicy.permits(
          applicationId: SupabaseBootstrap.applicationId,
          strictDev: !SupabaseBootstrap.isPlayPackage,
          url: SupabaseConfig.url,
        );
  }

  static AccountDeletionController? _controller;
  static AccountDeletionController get controller => _controller ??= create();
  static AccountDeletionController create() {
    final account = SupabaseAccountService.instance,
        client = Supabase.instance.client;
    final endpoint = SupabaseConfig.url;
    final receipts = SecureAccountDeletionReceiptStore(endpoint);
    Future<void> clean(Map<String, dynamic> receipt) =>
        account.withDeletedOwnerClosed(receipt['owner'] as String, () async {
          await _cleanLocal(receipts, receipt);
        });
    if (SupabaseBootstrap.usesControlledAuth) {
      final publicKey = SupabaseConfig.publishableKey;
      final transport = OwnerScopedAccountDeletionTransport(
        endpoint: endpoint,
        publicKey: publicKey,
        applicationId: SupabaseBootstrap.applicationId,
        strictDev: !SupabaseBootstrap.isPlayPackage,
        gatewayForOwner: (owner) => account.requireAccountDeletionGateway(
          lease: account.requireAccountDeletionLease(owner),
        ),
      );
      return AccountDeletionController(
        allowServerDeletion: localErasureEnabled,
        endpoint: endpoint,
        store: receipts,
        cleanCompletedOwner: localErasureEnabled ? clean : null,
        currentOwner: () => client.auth.currentUser?.id,
        guard: account.authorizeAccountDeletion,
        // A receipt is a one-purpose recovery capability. No user session or
        // other account's credential participates in this resume path.
        resumeGuard: (action) => action(),
        signOutLocal: (owner) async {
          if (client.auth.currentUser?.id == owner) {
            await client.auth.signOut(scope: SignOutScope.local);
          }
        },
        send: transport.send,
      );
    }
    return AccountDeletionController(
      allowServerDeletion: localErasureEnabled,
      endpoint: SupabaseConfig.url,
      store: receipts,
      cleanCompletedOwner: localErasureEnabled ? clean : null,
      currentOwner: () => client.auth.currentUser?.id,
      guard: account.authorizeAccountDeletion,
      signOutLocal: (owner) async {
        if (client.auth.currentUser?.id == owner) {
          await client.auth.signOut(scope: SignOutScope.local);
        }
      },
      send: (body) async {
        try {
          final r = await client.functions.invoke('delete-account', body: body);
          return (
            status: r.status,
            body: Map<String, dynamic>.from(r.data as Map),
          );
        } on FunctionException catch (e) {
          return (
            status: e.status,
            body: e.details is Map
                ? Map<String, dynamic>.from(e.details as Map)
                : <String, dynamic>{},
          );
        }
      },
    );
  }
}
