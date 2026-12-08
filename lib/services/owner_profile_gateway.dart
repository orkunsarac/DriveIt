import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_environment_policy.dart';
import '../config/supabase_public_key_policy.dart';

/// A single request's credential is immutable and cannot follow SDK changes.
class OwnerProfileGateway {
  OwnerProfileGateway({
    required this.authClient,
    required this.url,
    required this.publicKey,
    required this.applicationId,
    required this.approvedOwner,
    required this.approvedEpoch,
    required this.isLeaseCurrent,
    this.strictDev = false,
    this.approvedProdProjectRef = const String.fromEnvironment(
      'DRIVEIT_APPROVED_PROD_PROJECT_REF',
    ),
    this.transport,
  });

  final SupabaseClient authClient;
  final String url, publicKey, applicationId;
  final bool strictDev;
  final String approvedProdProjectRef;
  final String? Function() approvedOwner;
  final int Function() approvedEpoch;
  final bool Function(int) isLeaseCurrent;
  final http.Client? transport;

  bool get isAuthorized {
    try {
      final session = authClient.auth.currentSession;
      final uid = approvedOwner();
      return SupabasePublicKeyPolicy.permits(publicKey) &&
          SupabaseEnvironmentPolicy.permits(
            applicationId: applicationId,
            url: url,
            strictDev: strictDev,
            approvedProdProjectRef: approvedProdProjectRef,
          ) &&
          uid != null &&
          session?.user.id == uid &&
          session!.accessToken.isNotEmpty &&
          isLeaseCurrent(approvedEpoch());
    } catch (_) {
      return false;
    }
  }

  Future<T> run<T>(Future<T> Function(SupabaseClient, String) action) async {
    if (!SupabasePublicKeyPolicy.permits(publicKey) ||
        !SupabaseEnvironmentPolicy.permits(
          applicationId: applicationId,
          url: url,
          strictDev: strictDev,
          approvedProdProjectRef: approvedProdProjectRef,
        )) {
      throw StateError('Unapproved data project');
    }
    final session = authClient.auth.currentSession;
    final uid = approvedOwner();
    final epoch = approvedEpoch();
    if (session == null ||
        uid == null ||
        session.user.id != uid ||
        session.accessToken.isEmpty ||
        !isLeaseCurrent(epoch)) {
      throw StateError('Owner context unavailable');
    }
    final token = session.accessToken;
    void check() {
      final now = authClient.auth.currentSession;
      if (!isLeaseCurrent(epoch) ||
          approvedOwner() != uid ||
          now?.user.id != uid ||
          now?.accessToken != token) {
        throw StateError('Owner context revoked');
      }
    }

    check();
    final data = SupabaseClient(
      url,
      publicKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: transport,
      accessToken: () async {
        check();
        return token;
      },
    );
    try {
      final result = await action(data, uid);
      check();
      return result;
    } finally {
      await data.dispose();
    }
  }
}
