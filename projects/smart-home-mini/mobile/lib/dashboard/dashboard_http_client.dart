import 'dart:io';

import 'dashboard_transport.dart';

class DashboardHttpClient {
  Future<DashboardDeviceDiagnostics?> fetchDiagnostics({
    required DashboardTransportConfig config,
    required String host,
  }) async {
    final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final Uri uri = Uri.parse(config.diagnosticsUrlFor(host));
      final HttpClientRequest request = await client.getUrl(uri);
      final HttpClientResponse response = await request.close();
      final String payload =
          await response.transform(const SystemEncoding().decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        return null;
      }

      final Map<String, dynamic>? decoded = dashboardDecodeJsonMap(payload);
      if (decoded == null) {
        return null;
      }
      return dashboardDiagnosticsFromPayload(decoded);
    } finally {
      client.close(force: true);
    }
  }
}
