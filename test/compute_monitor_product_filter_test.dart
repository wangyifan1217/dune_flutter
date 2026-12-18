import 'package:dunes_app/features/compute_monitor/compute_monitor_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'product usage omits unassigned records and keeps named products',
    () async {
      final client = MockClient(
        (_) async => http.Response(
          '[{"group_id":null,"records":9,"input_tokens":5592},'
          '{"group_id":"Turtle","records":13,"input_tokens":46914},'
          '{"group_id":"foliox","records":1950,"input_tokens":28790}]',
          200,
        ),
      );
      final service = ComputeMonitorService(
        baseUrl: 'https://example.invalid',
        wsUrl: 'wss://example.invalid/ws',
        authToken: 'test',
        client: client,
      );

      final items = await service.fetchApplicationUsage();
      expect(items.map((e) => e.application), ['Turtle', 'foliox']);
      expect(items.fold<int>(0, (sum, item) => sum + item.records), 1963);
      client.close();
    },
  );
}
