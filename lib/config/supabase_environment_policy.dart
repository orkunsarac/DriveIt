abstract final class SupabaseEnvironmentPolicy {
  static const verifiedExistingProdProjectRef = 'arwnbogcswisfesayosy';

  static bool permits({
    required String applicationId,
    required String url,
    bool strictDev = false,
    String approvedProdProjectRef = const String.fromEnvironment(
      'DRIVEIT_APPROVED_PROD_PROJECT_REF',
    ),
  }) {
    final uri = Uri.tryParse(url);
    final String host;
    if (applicationId == 'com.osaracx.driveit' && !strictDev) {
      if (!RegExp(r'^[a-z]{20}$').hasMatch(approvedProdProjectRef) ||
          const [
            'viqngnjfgknpxtoapzcg',
            'jidyfemjzztlwjmijndx',
          ].contains(approvedProdProjectRef)) {
        return false;
      }
      host = '$approvedProdProjectRef.supabase.co';
    } else if (strictDev &&
        (applicationId == 'com.example.driveit_project' ||
            applicationId == 'com.example.driveit_project.isolated_test')) {
      host = 'viqngnjfgknpxtoapzcg.supabase.co';
    } else {
      return !strictDev &&
          applicationId == 'com.example.driveit_project' &&
          uri?.host != '$verifiedExistingProdProjectRef.supabase.co';
    }
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == host &&
        !uri.hasPort &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }
}
