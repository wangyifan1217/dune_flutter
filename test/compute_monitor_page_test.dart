import 'package:dunes_app/features/compute_monitor/compute_monitor_models.dart';
import 'package:dunes_app/features/compute_monitor/compute_monitor_page.dart';
import 'package:dunes_app/features/compute_monitor/compute_monitor_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeComputeMonitorService extends ComputeMonitorService {
  _FakeComputeMonitorService()
    : super(baseUrl: 'http://test', wsUrl: 'ws://test/ws', authToken: 'test');

  @override
  Future<ComputeRealtimeSnapshot> fetchRealtime() async {
    return ComputeRealtimeSnapshot.fromJson({
      'stream_id': 'ops-internal',
      'sequence': 100,
      'observed_at': '2026-12-16T13:00:00+08:00',
      'online_nodes': 4,
      'quality': 'ok',
      'new_api': {'ok': true, 'latency_ms': 3.8},
      'alerts': ['node_1_memory_low'],
      'gateway': {
        'requests_total': 128,
        'ds_active': 1,
        'ds_waiting': 0,
        'qwen4_active': 2,
        'qwen4_waiting': 0,
        'vis_active': 0,
        'errors_429_total': 0,
        'errors_5xx_total': 0,
      },
      'production': {
        'today': {
          'records': 99,
          'input_tokens': 812600,
          'output_tokens': 102212,
          'reference_cny': '1.19',
          'alias_estimate_cny': '0.10',
          'ttft_p95_ms': 2400.0,
        },
        'month': {
          'records': 4200,
          'input_tokens': 160000000,
          'output_tokens': 22000000,
          'reference_cny': '320.50',
          'alias_estimate_cny': '45.20',
          'ttft_p95_ms': 2100.0,
        },
        'year': {
          'records': 12800,
          'input_tokens': 480000000,
          'output_tokens': 66000000,
          'reference_cny': '980.00',
          'alias_estimate_cny': '120.00',
          'ttft_p95_ms': 2050.0,
        },
      },
      'pools': [
        {
          'pool_id': 'flagship',
          'node_ids': [1, 2],
          'active': 1,
          'waiting': 0,
          'output_tps': 38.9,
        },
        {
          'pool_id': 'general',
          'node_ids': [3],
          'active': 2,
          'waiting': 0,
          'output_tps': 42.5,
        },
        {
          'pool_id': 'specialist',
          'node_ids': [4],
          'active': 0,
          'waiting': 0,
          'output_tps': 5.0,
        },
      ],
      'nodes': [
        {
          'id': 1,
          'stale': false,
          'gpu_pct': 75.0,
          'cpu_pct': 5.0,
          'temp_c': 54.0,
          'watts': 48.0,
          'mem_total': 1000,
          'mem_available': 100,
          'output_tps': 38.9,
          'kv_cache_usage_perc': 0.08,
          'probes': {'deepseek-v4-flash': 1},
          'links': {
            'enp1s0f1np1': {'up': 1, 'speed_mbps': 200000},
          },
        },
        {
          'id': 2,
          'stale': false,
          'gpu_pct': 72.0,
          'cpu_pct': 4.0,
          'temp_c': 52.0,
          'watts': 45.0,
          'mem_total': 1000,
          'mem_available': 120,
          'output_tps': 38.9,
        },
        {
          'id': 3,
          'stale': false,
          'gpu_pct': 45.0,
          'cpu_pct': 6.0,
          'temp_c': 46.0,
          'watts': 32.0,
          'mem_total': 1000,
          'mem_available': 200,
          'output_tps': 42.5,
        },
        {
          'id': 4,
          'stale': false,
          'gpu_pct': 18.0,
          'cpu_pct': 3.0,
          'temp_c': 39.0,
          'watts': 18.0,
          'mem_total': 1000,
          'mem_available': 500,
          'output_tps': 5.0,
        },
      ],
    });
  }

  @override
  Future<List<ComputeSparkBar>> fetchHeatmapBars() async {
    return List.generate(
      24,
      (i) => ComputeSparkBar(
        label: '${i.toString().padLeft(2, '0')}:00',
        value: 15.0 + (i % 7) * 10.0,
        peak: 80.0,
        secondary: '峰值 80%',
        isCurrent: i == 23,
      ),
    );
  }

  @override
  Future<List<ComputeModelUsageItem>> fetchModelUsage({
    String? period,
    int hours = 24,
    String? application,
  }) async {
    return const [
      ComputeModelUsageItem(
        modelName: 'turtle-1.0-telos',
        records: 99,
        inputTokens: 812600,
        outputTokens: 102212,
        ttftP95Ms: 2200,
        referenceCny: 1.19,
        aliasEstimateCny: 0.10,
      ),
      ComputeModelUsageItem(
        modelName: 'deepseek-v4-flash',
        records: 42,
        inputTokens: 520000,
        outputTokens: 64000,
        ttftP95Ms: 3100,
        referenceCny: 0.85,
      ),
    ];
  }

  @override
  Future<List<ComputeApplicationUsageItem>> fetchApplicationUsage({
    String period = 'today',
  }) async {
    return const [
      ComputeApplicationUsageItem(
        application: 'Turtle',
        department: '科技研发中心',
        records: 142,
        inputTokens: 980000,
        outputTokens: 140000,
        referenceCny: 1.85,
        aliasEstimateCny: 0.25,
        ttftP95Ms: 2150,
      ),
      ComputeApplicationUsageItem(
        application: 'foliox',
        records: 56,
        inputTokens: 320000,
        outputTokens: 48000,
        referenceCny: 0.62,
        ttftP95Ms: 1800,
      ),
      ComputeApplicationUsageItem(
        application: '多渠道平台',
        records: 24,
        inputTokens: 110000,
        outputTokens: 19000,
        referenceCny: 0.21,
      ),
    ];
  }

  @override
  Future<List<ComputeTrendPoint>> fetchTrends({
    String period = 'today',
    String? application,
  }) async {
    return const [
      ComputeTrendPoint(
        label: '2026-12-17T09:00:00+08:00',
        records: 22,
        inputTokens: 180000,
        outputTokens: 25000,
      ),
      ComputeTrendPoint(
        label: '2026-12-17T10:00:00+08:00',
        records: 48,
        inputTokens: 410000,
        outputTokens: 56000,
      ),
      ComputeTrendPoint(
        label: '2026-12-17T11:00:00+08:00',
        records: 72,
        inputTokens: 390000,
        outputTokens: 59000,
      ),
    ];
  }

  @override
  Future<List<ComputeRouteItem>> fetchRoutes({int minutes = 60}) async {
    return const [
      ComputeRouteItem(
        model: 'qwen4-35b-a3b',
        reason: 'auto_fast_qwen4',
        events: 35,
        elapsedP95Sec: 1.4,
      ),
    ];
  }

  @override
  Future<ComputeHeatmapData> fetchHeatmap() async {
    final bars = await fetchHeatmapBars();
    return ComputeHeatmapData(
      day: '2026-12-16',
      bars: bars,
      rows: List.generate(
        4,
        (idx) => ComputeHeatmapRow(
          node: idx + 1,
          hours: List.generate(
            24,
            (h) => ComputeHeatmapCell(
              node: idx + 1,
              hour: h,
              gpu: ((h * 7 + idx * 13) % 85).toDouble(),
              peak: 90,
              coveragePct: 96,
              isCurrent: h == 13,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Future<ComputeCapacityData> fetchCapacity() async {
    return const ComputeCapacityData(
      slots: {'qwen4-35b-a3b': 16, 'deepseek-v4-flash': 6},
      counts: {'qwen4-35b-a3b': 336, 'deepseek-v4-flash': 102},
    );
  }

  @override
  Future<List<ComputeAlertHistoryItem>> fetchAlertHistory() async {
    return const [
      ComputeAlertHistoryItem(
        id: 1,
        code: 'meter_stale',
        started: '2026-12-16T04:51:42+00:00',
        resolved: '2026-12-16T04:51:47+00:00',
      ),
    ];
  }

  @override
  Future<ComputeDataQuality> fetchDataQuality() async {
    return const ComputeDataQuality(
      meterAgeSeconds: 3.1,
      traceReaderOnline: true,
      unmappedApplications: 3,
      matchedRecords24h: 69,
    );
  }

  @override
  Future<List<ComputePricingItem>> fetchPricing() async {
    return [
      ComputePricingItem.fromJson({
        'version': 'plan-20261215',
        'model': 'deepseek-v4-flash',
        'offpeak': '{0.02,1,4}',
        'peak': '{0.04,2,8}',
      }),
    ];
  }

  @override
  Future<ComputeCostsData> fetchCosts({String period = 'today'}) async =>
      ComputeCostsData(
        period: period,
        observedGpuKwh: 0.65,
        totalElectricityCnyApi: 0.46,
        totalDepreciationCnyApi: 113.38,
        referenceValueCny: 1.32,
        wholeSystemCostCny: 113.84,
        netSavingsCny: -112.52,
        nodes: const [
          ComputeCostsNodeItem(node: 1, avgGpuWatts: 9.2, coveragePct: 96),
          ComputeCostsNodeItem(node: 2, avgGpuWatts: 10.7, coveragePct: 96),
          ComputeCostsNodeItem(node: 3, avgGpuWatts: 12.1, coveragePct: 96),
          ComputeCostsNodeItem(node: 4, avgGpuWatts: 9.3, coveragePct: 96),
        ],
      );

  @override
  Future<List<ComputeRouteAttributionItem>> fetchUsageByRoute({
    String period = 'month',
    String? application,
  }) async {
    return const [
      ComputeRouteAttributionItem(
        modelName: 'turtle-1.0-telos',
        actualModel: 'qwen4-35b-a3b',
        records: 45,
        inputTokens: 198525,
        outputTokens: 10681,
        ttftP95Ms: 3130,
        referenceCny: 0.37,
      ),
    ];
  }

  @override
  Future<List<ComputeSpecialistDeliveryItem>> fetchSpecialistUsage({
    String period = 'month',
  }) async {
    return const [
      ComputeSpecialistDeliveryItem(
        model: 'qwen3.5-4b-vision',
        requests: 4,
        inputTokens: 161181,
        outputTokens: 254,
      ),
      ComputeSpecialistDeliveryItem(
        model: 'qwen3-embedding-0.6b',
        requests: 6,
        inputTokens: 5389,
      ),
    ];
  }

  @override
  Future<List<ComputeNodeMetricPoint>> fetchNodeMetrics(
    int nodeId, {
    int minutes = 15,
  }) async {
    return List.generate(
      10,
      (i) => ComputeNodeMetricPoint(
        ts: i.toDouble(),
        gpuPct: 20.0 + i * 6.0,
        tempC: 36.0 + i * 1.5,
      ),
    );
  }

  @override
  Future<List<ComputeModelProbeItem>> fetchModelProbes() async {
    return const [
      ComputeModelProbeItem(model: 'deepseek-v4-flash', online: true),
      ComputeModelProbeItem(model: 'qwen4-35b-a3b', online: true),
      ComputeModelProbeItem(model: 'telos-gateway', online: true),
    ];
  }

  @override
  Future<ComputeReservationsData> fetchReservations() async {
    return const ComputeReservationsData(
      enabled: false,
      reason: 'not_benchmarked',
      pools: [
        ComputeReservationPool(
          poolId: 'flagship',
          nodeIds: [1, 2],
          active: 0,
          waiting: 0,
        ),
        ComputeReservationPool(
          poolId: 'general',
          nodeIds: [3],
          active: 1,
          waiting: 0,
        ),
        ComputeReservationPool(
          poolId: 'specialist',
          nodeIds: [4],
          engineNames: ['qwen3-embedding-0.6b', 'qwen3-reranker-0.6b'],
        ),
      ],
    );
  }
}

void main() {
  test('thermalScore and dual-node TPS deduplication follow spec', () async {
    final svc = _FakeComputeMonitorService();
    final snap = await svc.fetchRealtime();
    // Node 1 + Node 2 share 38.9 tps, so total = 38.9 + 42.5 + 5.0 = 86.4
    expect(snap.totalOutputTps, closeTo(86.4, 0.01));
    // Node 1: mem=90*0.45(40.5) + gpu=75*0.30(22.5) + tps=46.68*0.15(7.002) + temp=48*0.10(4.8) = 74.8 -> 75
    expect(snap.nodes.first.thermalScore, 75);
  });

  test('WS frame without production preserves previous today/month tokens', () async {
    final svc = _FakeComputeMonitorService();
    final httpSnap = await svc.fetchRealtime();
    expect(httpSnap.today.totalTokens, 914812);
    expect(httpSnap.month.totalTokens, 182000000);

    // Simulated WS frame: only has top-level rolling_60m, no production.today/month
    final wsSnap = ComputeRealtimeSnapshot.fromJson({
      'stream_id': 'ops-internal',
      'sequence': 101,
      'online_nodes': 4,
      'rolling_60m': {
        'records': 6,
        'input_tokens': 2673,
        'output_tokens': 82,
        'reference_cny': '0.00332900',
      },
      'nodes': const [],
      'pools': const [],
    });
    expect(wsSnap.hasProductionToday, isFalse);
    expect(wsSnap.hasProductionMonth, isFalse);

    final merged = wsSnap.mergePreservingProduction(httpSnap);
    expect(merged.sequence, 101);
    expect(merged.rolling60m.totalTokens, 2755);
    expect(merged.today.totalTokens, 914812);
    expect(merged.month.totalTokens, 182000000);
    expect(merged.hasProductionToday, isTrue);
    expect(merged.hasProductionMonth, isTrue);
  });

  testWidgets('renders cleanly on APP narrow screen (360px, 1.25x) and PC wide screen (1280px)', (
    tester,
  ) async {
    final svc = _FakeComputeMonitorService();

    // 1. APP narrow screen
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 780),
            textScaler: TextScaler.linear(1.25),
          ),
          child: ComputeMonitorPage(service: svc, enableLiveStream: false),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('算力监控'), findsOneWidget);
    expect(find.text('旗舰池'), findsOneWidget);
    expect(find.text('小无相智能总入口'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Open ? methodology modal on narrow screen
    await tester.tap(find.byTooltip('指标与评分口径说明'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('算力指标与评分说明'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Tap manual refresh button & cost ? modal on narrow screen
    await tester.tap(find.byTooltip('手动刷新全部数据'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byTooltip('成本与净节省计算说明'));
    await tester.pump();
    await tester.tap(find.byTooltip('成本与净节省计算说明'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('算力成本与净节省计算口径'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Switch range pill (本年 / 累计 / 近60分) from fixed top bar
    await tester.tap(find.text('本年'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('累计'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('近60分'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    // Open node drilldown sheet (verify both GPU & temperature 15m curves)
    await tester.ensureVisible(find.text('旗舰池'));
    await tester.pump();
    await tester.tap(find.text('旗舰池'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('近 15 分钟 GPU 利用率曲线'), findsOneWidget);
    expect(find.text('近 15 分钟温度实时曲线'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Switch through all 6 tabs on narrow screen (360px, 1.25x)
    for (final tabTitle in const [
      '产品算力',
      '四机节点',
      '模型用量',
      '24h 热力',
      '算力预约',
      '综合算力',
    ]) {
      await tester.ensureVisible(find.text(tabTitle));
      await tester.pump();
      await tester.tap(find.text(tabTitle));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final err = tester.takeException();
      expect(err, isNull, reason: 'tab=$tabTitle err=$err');
    }

    // Verify 产品算力 tab + product drilldown modal
    await tester.ensureVisible(find.text('产品算力'));
    await tester.pump();
    await tester.tap(find.text('产品算力'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('全部产品算力排行'), findsOneWidget);
    expect(find.text('Turtle'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('foliox').last);
    await tester.pump();
    await tester.tap(find.text('foliox').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('实际分流模型占比'), findsOneWidget);
    expect(find.text('入口模型占比'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('综合算力'));
    await tester.pump();
    await tester.tap(find.text('综合算力'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Open upgraded model detail modal
    await tester.ensureVisible(find.text('小无相智能总入口'));
    await tester.pump();
    await tester.tap(find.text('小无相智能总入口'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('近 24 小时总消耗'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 2. PC wide screen
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: ComputeMonitorPage(service: svc, enableLiveStream: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('算力监控'), findsOneWidget);
    expect(find.text('小无相智能总入口'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
