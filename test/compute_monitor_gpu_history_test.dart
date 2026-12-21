import 'package:dunes_app/features/compute_monitor/compute_monitor_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('uses actual rolling 60-minute GPU average, including zero', () async {
    var calls = 0;
    final client = MockClient((request) async {
      expect(request.url.path, '/history/hardware');
      expect(request.url.queryParameters['period'], '60m');
      calls++;
      return http.Response(
        calls == 1
            ? '{"cluster":[{"gpu_avg":2.21,"gpu_max":96}]}'
            : '{"cluster":[{"gpu_avg":0,"gpu_max":96}]}',
        200,
      );
    });
    final service = ComputeMonitorService(
      baseUrl: 'https://example.invalid',
      wsUrl: 'wss://example.invalid/ws',
      authToken: 'test',
      client: client,
    );
    final first = await service.fetchHistoryBars(period: '60m');
    expect(first.single.value, 2.21);
    expect(first.single.label, '近60分钟');
    expect((await service.fetchHistoryBars(period: '60m')).single.value, 0);
    client.close();
  });
}
