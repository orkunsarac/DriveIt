import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/owner_drive_sync_client.dart';
import '../../services/owner_sync_canonical_json.dart';
import '../../services/owner_session_vault.dart';

abstract final class ManualDevSessionChecks {
  static Future<String?> restoreVerified({
    required SupabaseClient client,
    required OwnerSessionVault vault,
    String? expectedOwner,
    bool forceRefresh = false,
    void Function(String stage)? onStage,
  }) async {
    if (client.auth.currentSession != null) {
      throw StateError('restore_requires_empty_sdk');
    }
    final stored = await vault.load();
    if (stored == null) return null;
    if (expectedOwner != null && stored.user.id != expectedOwner) {
      throw StateError('stored_owner_mismatch');
    }
    onStage?.call('vault_loaded');
    var candidate = stored;
    final expiry = stored.expiresAt;
    if (expiry == null) throw StateError('stored_expiry_missing');
    if (forceRefresh ||
        expiry <= DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60) {
      final response = await client.auth.refreshSession(stored.refreshToken);
      candidate =
          response.session ?? (throw StateError('refresh_session_missing'));
      if (candidate.user.id != stored.user.id) {
        throw StateError('refresh_owner_mismatch');
      }
      onStage?.call('refresh_received');
    }
    final verified = await client.auth.getUser(candidate.accessToken);
    if (verified.user?.id != stored.user.id ||
        verified.user?.isAnonymous != false) {
      throw StateError('server_owner_verification_failed');
    }
    onStage?.call('server_owner_verified');
    if (client.auth.currentSession == null) {
      await client.auth.recoverSession(
        jsonEncode(candidate.copyWith(user: verified.user!).toJson()),
      );
    }
    void checkCurrent() {
      final active = client.auth.currentSession;
      if (active?.user.id != stored.user.id ||
          active?.accessToken != candidate.accessToken ||
          active?.refreshToken != candidate.refreshToken) {
        throw StateError('restored_session_changed');
      }
    }

    checkCurrent();
    await vault.save(candidate.copyWith(user: verified.user!));
    final persisted = await vault.load();
    checkCurrent();
    if (persisted?.user.id != stored.user.id ||
        persisted?.accessToken != candidate.accessToken ||
        persisted?.refreshToken != candidate.refreshToken) {
      throw StateError('vault_readback_mismatch');
    }
    onStage?.call('vault_readback_verified');
    return stored.user.id;
  }

  static Future<({SupabaseClient client, Object? restoreError})>
  restoreForConnection({
    required SupabaseClient client,
    required SupabaseClient Function() create,
    required Future<void> Function() restore,
    required void Function() closeOwner,
  }) async {
    try {
      await restore();
      return (client: client, restoreError: null);
    } catch (error) {
      // A revoked vault session is not a failure to create the DEV client.
      // Keep the vault intact, close owner access and permit fresh login with
      // a new empty SDK. Never sign out a server session during this fallback.
      closeOwner();
      return (client: await recreate(client, create), restoreError: error);
    }
  }

  // Storage deliberately hides RLS-protected objects as not found. Require a
  // verified A read through the official download Function, never bucket SELECT.
  static bool downloadMatches(
    OwnerSyncMutation expected,
    OwnerSyncMutation actual,
  ) =>
      canonicalOwnerSyncSha256(actual.payload) == expected.payloadFingerprint &&
      canonicalOwnerSyncJson(actual.toMap()) ==
          canonicalOwnerSyncJson(expected.toMap());

  static String stagingPath(String owner, String intent) {
    final uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    );
    if (!uuid.hasMatch(owner) || !uuid.hasMatch(intent)) {
      throw const FormatException('Invalid staging path');
    }
    return '$owner/$intent/envelope.json';
  }

  static ({String kind, String diagnostic}) storageDiagnosis(
    StorageException error,
  ) {
    String? bodyStatus;
    var code = (error.error ?? '').toLowerCase().trim();
    var message = error.message.toLowerCase().trim();
    // download() uses noResolveJson: the SDK places raw JSON in message and
    // leaves error null. Never display the raw response, URLs or arbitrary text.
    if (error.message.length <= 16384) {
      try {
        final body = jsonDecode(error.message);
        if (body is Map) {
          final status = body['statusCode']?.toString();
          if (status != null && RegExp(r'^[1-5][0-9]{2}$').hasMatch(status)) {
            bodyStatus = status;
          }
          if (body['message'] is String) {
            message = (body['message'] as String).toLowerCase().trim();
          }
          if (body['code'] is String || body['error'] is String) {
            code = (body['code'] ?? body['error'])
                .toString()
                .toLowerCase()
                .trim();
          }
        }
      } on FormatException {
        /* Non-JSON responses stay unclassified. */
      }
    }
    final effective = bodyStatus ?? error.statusCode;
    final kind =
        ((error.statusCode == '400' || error.statusCode == '403') &&
            effective == '403' &&
            (code == 'accessdenied' ||
                code == 'access_denied' ||
                message == 'new row violates row-level security policy'))
        ? 'access_denied'
        : (code == 'invalidjwt' || effective == '401')
        ? 'auth_invalid'
        : (message == 'bucket not found' || code == 'nosuchbucket')
        ? 'bucket_missing'
        : (message == 'object not found' ||
              message == 'the resource was not found' ||
              code == 'nosuchkey')
        ? 'object_missing_or_hidden'
        : (code == 'invalidrequest' ||
              code == 'invalidkey' ||
              message == 'bad request')
        ? 'request_invalid'
        : 'unclassified';
    final wire = RegExp(r'^[1-5][0-9]{2}$').hasMatch(error.statusCode ?? '')
        ? error.statusCode
        : 'unknown';
    return (
      kind: kind,
      diagnostic: 'http_${wire}_body_${bodyStatus ?? 'none'}_$kind',
    );
  }

  static bool storageDenied(
    StorageException error, {
    required bool officialDownloadVerified,
  }) =>
      officialDownloadVerified &&
      storageDiagnosis(error).kind == 'access_denied';

  static bool maskedIsolationVerified({
    required StorageException existingResponse,
    required StorageException missingResponse,
    required bool officialDownloadVerified,
    required String verifiedOwner,
    required String requestingOwner,
    required String verifiedPath,
    required String requestedPath,
    required String missingPath,
  }) {
    bool hidden(StorageException e) =>
        (e.statusCode == '400' || e.statusCode == '404') &&
        storageDiagnosis(e).kind == 'object_missing_or_hidden';
    return officialDownloadVerified &&
        verifiedOwner != requestingOwner &&
        verifiedOwner.isNotEmpty &&
        requestingOwner.isNotEmpty &&
        verifiedPath.startsWith('$verifiedOwner/') &&
        missingPath.startsWith('$verifiedOwner/') &&
        verifiedPath == requestedPath &&
        requestedPath != missingPath &&
        hidden(existingResponse) &&
        hidden(missingResponse);
  }

  static Future<SupabaseClient> recreate(
    SupabaseClient old,
    SupabaseClient Function() create,
  ) async {
    // dispose releases SDK resources. signOut also revokes the server session.
    await old.dispose();
    return create();
  }
}
