import 'dart:io';

import 'package:driveit_project/config/local_ownership_gate.dart';
import 'package:driveit_project/config/supabase_bootstrap.dart';
import 'package:driveit_project/main.dart' as app;
import 'package:driveit_project/services/account_deletion_controller.dart';
import 'package:driveit_project/services/account_deletion_runtime.dart';
import 'package:driveit_project/services/gps_session_ownership.dart';
import 'package:driveit_project/services/legacy_claim_ledger.dart';
import 'package:driveit_project/services/owner_scoped_local_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// Platform substitution confines path_provider to this test's temporary root.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationSupportPath() async => root.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const endpoint = 'https://fixture.invalid';
  const uid = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  final store = SecureAccountDeletionReceiptStore(endpoint);
  final receipt = {
    'endpoint': endpoint,
    'owner': uid,
    'serverCompleted': true,
    'requestId': 'aaaaaaaa-1234-4321-8765-aaaaaaaaaaaa',
    'receiptToken': 'a' * 64,
  };
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('d5-integration-');
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() => root.delete(recursive: true));
  test(
    'missing ledger is optional only without legacy partition or journal',
    () async {
      final (_, empty) = await AccountDeletionRuntime.openLegacyErasureInputs(
        root,
        databaseFactoryFfi,
      );
      expect(empty, isNull);
      final imports = await Directory(
        '${root.path}/imports/legacy_imports_v1',
      ).create(recursive: true);
      await expectLater(
        AccountDeletionRuntime.openLegacyErasureInputs(
          root,
          databaseFactoryFfi,
        ),
        throwsStateError,
      );
      final file = File('${root.path}/claims.sqlite');
      expect(await file.exists(), isFalse);
      await imports.delete();
      await File('${file.path}-wal').writeAsString('orphan');
      await expectLater(
        AccountDeletionRuntime.openLegacyErasureInputs(
          root,
          databaseFactoryFfi,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'actual importer fixture layout resolves; two partition roots are rejected',
    () async {
      await (await LegacyClaimLedger.open(
        factory: databaseFactoryFfi,
        path: '${root.path}/claims.sqlite',
      )).close();
      final imports = await Directory(
        '${root.path}/imports/legacy_imports_v1',
      ).create(recursive: true);
      final (
        partition,
        ledger,
      ) = await AccountDeletionRuntime.openLegacyErasureInputs(
        root,
        databaseFactoryFfi,
      );
      expect(
        await partition.resolveSymbolicLinks(),
        await imports.parent.resolveSymbolicLinks(),
      );
      await ledger!.close();
      await Directory('${root.path}/legacy_imports_v1').create();
      await expectLater(
        AccountDeletionRuntime.openLegacyErasureInputs(
          root,
          databaseFactoryFfi,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'disabled controller never starts or advances remote deletion',
    () async {
      var calls = 0;
      final c = AccountDeletionController(
        endpoint: endpoint,
        store: store,
        allowServerDeletion: false,
        guard: (f) => f(),
        currentOwner: () => uid,
        signOutLocal: (_) async {},
        send: (_) async {
          calls++;
          throw StateError('unexpected network');
        },
      );
      await c.start(password: 'fixture', confirmed: true);
      expect(await store.read(uid), isNull);
      await store.write({...receipt, 'serverCompleted': false});
      await c.resume();
      expect(c.state, AccountDeletionState.pending);
      await store.write(receipt);
      await c.resume();
      expect(c.state, AccountDeletionState.localCleanupPending);
      expect(await store.read(uid), receipt);
      expect(calls, 0);
    },
  );
  test(
    'startup handles completed receipt before opening personal stores',
    () async {
      final originalPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(root);
      databaseFactory = databaseFactoryFfi;
      const channel = MethodChannel('flutter_foreground_task/methods');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'isRunningService' ? false : null,
      );
      addTearDown(() {
        PathProviderPlatform.instance = originalPaths;
        messenger.setMockMethodCallHandler(channel, null);
      });
      final owner = GpsOwner.account(uid);
      final data = await OwnerScopedLocalStore.open(
        root: root.path,
        owner: owner,
      );
      final ownerPath = Directory(data.path);
      await data.put(owner, 'drive_names', 'sample', 'personal');
      await data.close();
      await store.write(receipt);
      final broken = File('${root.path}/claims.sqlite');
      await broken.writeAsString('corrupt fixture database');
      var opened = false;
      Future<void> boot() async {
        await app.startDriveIt(
          gate: const LocalOwnershipGate.disabled(),
          legacyBootstrap: () async {
            opened = true;
            expect(
              await ownerPath.exists(),
              !AccountDeletionRuntime.localErasureEnabled,
            );
            expect(
              await store.read(uid),
              AccountDeletionRuntime.localErasureEnabled ? isNull : receipt,
            );
            await expectLater(
              OwnerScopedLocalStore.open(root: root.path, owner: owner),
              throwsStateError,
            );
          },
        );
      }

      await expectLater(boot(), throwsA(anything));
      expect(opened, isFalse);
      expect(await store.read(uid), receipt);
      expect(await ownerPath.exists(), isTrue);
      expect(await broken.readAsString(), 'corrupt fixture database');
      await broken.delete();
      await boot();
      expect(opened, isTrue);
    },
    skip:
        SupabaseConfig.url != endpoint ||
        !LocalOwnershipGate.localProductionActivation,
  );
}
