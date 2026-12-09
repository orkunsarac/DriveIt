import 'package:http/http.dart' as http;

import '../features/dev_acceptance/isolated_dev_profile_policy.dart';

/// Defense in depth for the isolated client's project and request surface.
/// Supabase still enforces authentication, ownership and RLS server side.
final class IsolatedDevAuthTransport extends http.BaseClient {
  IsolatedDevAuthTransport([http.Client? inner])
    : _inner = inner ?? http.Client();

  final http.Client _inner;
  static final _origin = Uri.parse(IsolatedDevProfilePolicy.devUrl);
  static const _paths = {
    '/auth/v1/signup': {'POST'},
    '/auth/v1/token': {'POST'},
    '/auth/v1/logout': {'POST'},
    '/auth/v1/user': {'GET', 'PUT'},
    '/auth/v1/recover': {'POST'},
    '/rest/v1/rpc/is_username_available': {'POST'},
    '/rest/v1/profiles': {'GET', 'PATCH'},
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    if (url.origin != _origin.origin ||
        url.userInfo.isNotEmpty ||
        !_paths.containsKey(url.path) ||
        !_paths[url.path]!.contains(request.method)) {
      throw http.ClientException('Request blocked by isolated DEV Auth policy');
    }
    request.followRedirects = false;
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
