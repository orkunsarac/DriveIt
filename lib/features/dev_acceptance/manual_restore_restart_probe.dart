import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/owner_session_vault.dart';
import 'manual_dev_session_checks.dart';

class ProbeStorage implements OwnerSessionStorage {
  static const storage = FlutterSecureStorage();
  static const key = 'driveit.manual.restore.synthetic.probe.v2';
  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String value) => storage.write(key: key, value: value);
  @override
  Future<void> clear() => storage.delete(key: key);
}

void show(String text) => runApp(
  MaterialApp(
    home: Scaffold(body: Center(child: Text(text))),
  ),
);
String jwt(String uid, int expiry) =>
    'e30.${base64Url.encode(utf8.encode(jsonEncode({'sub': uid, 'exp': expiry}))).replaceAll('=', '')}.synthetic';
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  show('STARTING ISOLATED SYNTHETIC RESTORE');
  if (!const bool.fromEnvironment('DRIVEIT_ISOLATED_ANDROID_TEST') ||
      !const bool.fromEnvironment('DRIVEIT_MANUAL_DEV_ACCEPTANCE') ||
      (await PackageInfo.fromPlatform()).packageName !=
          'com.example.driveit_project.isolated_test') {
    show('DENIED');
    return;
  }
  final file = File(
    '${(await getApplicationSupportDirectory()).path}/manual_restore_probe.json',
  );
  Future<void> report(String stage, int refresh) async {
    await file.writeAsString(
      jsonEncode({
        'stage': stage,
        'refreshRequests': refresh,
        'dependency': 'synthetic_http',
        'keystore': 'android',
        'scope': 'isolated_probe_key_only',
      }),
      flush: true,
    );
    show(stage);
  }

  try {
    const uid = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    final user = {
      'id': uid,
      'aud': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'is_anonymous': false,
      'created_at': '2026-01-01T00:00:00Z',
    };
    final vault = OwnerSessionVault(ProbeStorage());
    final saved = await vault.load();
    if (saved == null) {
      await vault.save(
        Session.fromJson({
          'access_token': jwt(
            uid,
            DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60,
          ),
          'refresh_token': 'synthetic-expired',
          'token_type': 'bearer',
          'user': user,
        })!,
      );
      await report('SAVED_EXPIRED', 0);
      return;
    }
    var refresh = 0;
    final sdk = SupabaseClient(
      'https://example.invalid',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        if (r.url.path.endsWith('/user')) {
          return http.Response(
            jsonEncode(user),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (r.url.path.endsWith('/token')) {
          refresh++;
          return http.Response(
            jsonEncode({
              'access_token': jwt(
                uid,
                DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
              ),
              'refresh_token': 'synthetic-rotated',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': user,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 500);
      }),
    );
    final restored = await ManualDevSessionChecks.restoreVerified(
      client: sdk,
      vault: vault,
      expectedOwner: uid,
    );
    if (restored != uid ||
        sdk.auth.currentUser?.id != uid ||
        (await vault.load())?.refreshToken != 'synthetic-rotated') {
      throw StateError('probe_failed');
    }
    await sdk.dispose();
    await report(
      refresh == 1 ? 'ROTATED_OWNER_A' : 'RESTORED_OWNER_A',
      refresh,
    );
  } catch (_) {
    await report('FAIL', 0);
  }
}
