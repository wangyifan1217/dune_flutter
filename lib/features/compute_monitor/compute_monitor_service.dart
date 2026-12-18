import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocket;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import 'compute_monitor_models.dart';

/// 实时算力监控客户端（通过沙丘后端 `/api/v1/compute-monitor/*` 代理转发，客户端不持有上游密钥）。
///
/// 支持 WebSocket 秒级推送（带 `after` 续传与指数退避重连），
/// 断线或 Web 端自动无缝降级为 5 秒轮询 `/realtime`。
class ComputeMonitorService {
  ComputeMonitorService({
    required this.baseUrl,
    required this.wsUrl,
    required this.authToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  factory ComputeMonitorService.fromSession(
    AuthSession session, {
    http.Client? client,
  }) {
    final origin = session.apiBase.trim().replaceFirst(RegExp(r'/+$'), '');
    final httpBase = '$origin/compute-monitor';
    final wsBase = httpBase.startsWith('https://')
        ? httpBase.replaceFirst('https://', 'wss://')
        : httpBase.replaceFirst('http://', 'ws://');
    return ComputeMonitorService(
      baseUrl: httpBase,
      wsUrl: '$wsBase/ws',
      authToken: session.token,
      client: client,
    );
  }

  final String baseUrl;
  final String wsUrl;
  final String authToken;
  final http.Client _client;

  Map<String, String> get _headers => {
    if (authToken.isNotEmpty) 'Authorization': 'Bearer $authToken',
    'Accept': 'application/json',
  };

  Future<dynamic> _getJson(String pathWithQuery) async {
    final uri = Uri.parse('$baseUrl$pathWithQuery');
    final resp = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('监控接口 HTTP ${resp.statusCode}');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  Future<ComputeRealtimeSnapshot> fetchRealtime() async {
    final raw = await _getJson('/realtime');
    if (raw is! Map) throw Exception('实时快照格式异常');
    return ComputeRealtimeSnapshot.fromJson(Map<String, dynamic>.from(raw));
  }

  /// 获取今日 24 小时集群聚合柱状图 + 4 节点 × 24 小时热力图矩阵。
  Future<ComputeHeatmapData> fetchHeatmap() async {
    final raw = await _getJson('/heatmap');
    if (raw is! Map) return const ComputeHeatmapData();
    final day = '${raw['day'] ?? ''}'.trim();
    final rows = raw['rows'] as List? ?? const [];
    final gpuSum = List<double>.filled(24, 0);
    final peakMax = List<double>.filled(24, 0);
    final counts = List<int>.filled(24, 0);
    final isCurr = List<bool>.filled(24, false);
    final heatRows = <ComputeHeatmapRow>[];

    for (final row in rows) {
      if (row is! Map) continue;
      final nodeId = (row['node'] as num?)?.toInt() ?? 0;
      final hours = row['hours'] as List? ?? const [];
      final cells = <ComputeHeatmapCell>[];
      for (final h in hours) {
        if (h is! Map) continue;
        final hour = (h['hour'] ?? h['h']) as num?;
        if (hour == null) continue;
        final idx = hour.toInt();
        if (idx < 0 || idx >= 24) continue;
        final gpu = (h['gpu'] as num?)?.toDouble() ?? 0;
        final peak = (h['peak'] as num?)?.toDouble() ?? 0;
        final cov = (h['coverage_pct'] as num?)?.toDouble() ?? 0;
        final curr = h['current'] == true;
        cells.add(
          ComputeHeatmapCell(
            node: nodeId,
            hour: idx,
            gpu: gpu,
            peak: peak,
            coveragePct: cov,
            isCurrent: curr,
          ),
        );
        gpuSum[idx] += gpu;
        if (peak > peakMax[idx]) peakMax[idx] = peak;
        counts[idx]++;
        if (curr) isCurr[idx] = true;
      }
      cells.sort((a, b) => a.hour.compareTo(b.hour));
      if (nodeId > 0) {
        heatRows.add(ComputeHeatmapRow(node: nodeId, hours: cells));
      }
    }
    heatRows.sort((a, b) => a.node.compareTo(b.node));

    final bars = List<ComputeSparkBar>.generate(24, (i) {
      final avg = counts[i] > 0 ? gpuSum[i] / counts[i] : 0.0;
      return ComputeSparkBar(
        label: '${i.toString().padLeft(2, '0')}:00',
        value: avg,
        peak: peakMax[i],
        secondary: '峰值 ${peakMax[i].toStringAsFixed(0)}%',
        isCurrent: isCurr[i],
      );
    });
    return ComputeHeatmapData(day: day, rows: heatRows, bars: bars);
  }

  /// 获取今日 24 小时集群聚合柱状图数据（每小时平均 GPU 与峰值）。
  Future<List<ComputeSparkBar>> fetchHeatmapBars() async {
    return (await fetchHeatmap()).bars;
  }

  Future<ComputeCapacityData> fetchCapacity() async {
    final raw = await _getJson('/capacity');
    if (raw is! Map) return const ComputeCapacityData();
    return ComputeCapacityData.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<ComputeAlertHistoryItem>> fetchAlertHistory() async {
    final raw = await _getJson('/alerts/history');
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .take(15)
        .map(
          (e) => ComputeAlertHistoryItem.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false);
  }

  Future<ComputeDataQuality> fetchDataQuality() async {
    final raw = await _getJson('/data-quality');
    if (raw is! Map) return const ComputeDataQuality();
    return ComputeDataQuality.fromJson(Map<String, dynamic>.from(raw));
  }

  /// 获取月 / 年永久历史硬件算力趋势柱状图（优先使用统一 period 参数）。
  Future<List<ComputeSparkBar>> fetchHistoryBars({
    String? period,
    int days = 30,
  }) async {
    final query = period != null && period.isNotEmpty
        ? '/history/hardware?period=$period'
        : '/history/hardware?granularity=daily&days=$days';
    final raw = await _getJson(query);
    if (raw is! Map) return const [];
    final cluster = raw['cluster'] as List? ?? const [];
    final out = <ComputeSparkBar>[];
    for (var i = 0; i < cluster.length; i++) {
      final item = cluster[i];
      if (item is! Map) continue;
      final day = '${item['day'] ?? ''}'.trim();
      final shortDay = day.length >= 10 ? day.substring(5) : day;
      final gpuAvg = (item['gpu_avg'] as num?)?.toDouble();
      if (gpuAvg == null) continue;
      final gpuMax = (item['gpu_max'] as num?)?.toDouble() ?? 0;
      final kwh = (item['total_gpu_kwh'] as num?)?.toDouble();
      out.add(
        ComputeSparkBar(
          label: period == '60m' ? '近60分钟' : shortDay,
          value: gpuAvg,
          peak: gpuMax,
          secondary:
              '峰值 ${gpuMax.toStringAsFixed(0)}%${kwh == null ? '' : ' · ${kwh.toStringAsFixed(2)} kWh'}',
          isCurrent: i == cluster.length - 1,
        ),
      );
    }
    return out;
  }

  Future<List<ComputeModelUsageItem>> fetchModelUsage({
    String? period,
    int hours = 24,
    String? application,
  }) async {
    final params = <String, String>{};
    if (period != null && period.isNotEmpty) {
      params['period'] = period;
    } else {
      params['hours'] = '$hours';
    }
    if (application != null && application.trim().isNotEmpty) {
      params['application'] = application.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final raw = await _getJson('/usage/tokens?$qs');
    final list = raw is List
        ? raw
        : (raw is Map ? (raw['items'] ?? raw['models'] ?? raw['data']) : null);
    if (list is! List) return const [];
    final items = list
        .whereType<Map>()
        .map(
          (e) => ComputeModelUsageItem.fromJson(Map<String, dynamic>.from(e)),
        )
        .where((e) => e.modelName.isNotEmpty)
        .toList();
    items.sort((a, b) => b.totalTokens.compareTo(a.totalTokens));
    return items;
  }

  /// 获取各产品维度的算力消耗排行（对应 `GET /ops/v1/usage/applications`）。
  Future<List<ComputeApplicationUsageItem>> fetchApplicationUsage({
    String period = 'today',
  }) async {
    final qs = Uri(queryParameters: {'period': period}).query;
    final raw = await _getJson('/usage/applications?$qs');
    final list = raw is List
        ? raw
        : (raw is Map
              ? (raw['items'] ??
                    raw['applications'] ??
                    raw['rows'] ??
                    raw['data'])
              : null);
    if (list is! List) return const [];
    final items = list
        .whereType<Map>()
        .map(
          (e) => ComputeApplicationUsageItem.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .where(
          (e) =>
              !e.isUnassigned &&
              (e.totalTokens > 0 || e.records > 0 || e.application.isNotEmpty),
        )
        .toList();
    items.sort((a, b) {
      final tokCmp = b.totalTokens.compareTo(a.totalTokens);
      if (tokCmp != 0) return tokCmp;
      return b.records.compareTo(a.records);
    });
    return items;
  }

  /// 获取产品或全局的 Token/调用趋势曲线（对应 `GET /ops/v1/trends`）。
  Future<List<ComputeTrendPoint>> fetchTrends({
    String period = 'today',
    String? application,
  }) async {
    final params = <String, String>{'period': period};
    if (application != null && application.trim().isNotEmpty) {
      params['application'] = application.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final raw = await _getJson('/trends?$qs');
    final list = raw is List
        ? raw
        : (raw is Map
              ? (raw['points'] ??
                    raw['buckets'] ??
                    raw['items'] ??
                    raw['series'] ??
                    raw['data'])
              : null);
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => ComputeTrendPoint.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  Future<List<ComputeRouteItem>> fetchRoutes({int minutes = 60}) async {
    final raw = await _getJson('/routes?minutes=$minutes');
    if (raw is! List) return const [];
    final items = raw
        .whereType<Map>()
        .map((e) => ComputeRouteItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    items.sort((a, b) => b.events.compareTo(a.events));
    return items;
  }

  Future<ComputeCostsData> fetchCosts({String period = 'today'}) async {
    final raw = await _getJson('/costs?period=$period');
    if (raw is! Map) return const ComputeCostsData();
    return ComputeCostsData.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<ComputeRouteAttributionItem>> fetchUsageByRoute({
    String period = 'month',
    String? application,
  }) async {
    final params = <String, String>{'period': period};
    if (application != null && application.trim().isNotEmpty) {
      params['application'] = application.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final raw = await _getJson('/usage-by-route?$qs');
    final list = raw is List
        ? raw
        : (raw is Map ? (raw['items'] ?? raw['routes'] ?? raw['data']) : null);
    if (list is! List) return const [];
    final items = list
        .whereType<Map>()
        .map(
          (e) => ComputeRouteAttributionItem.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .where((e) => e.records > 0)
        .toList();
    items.sort((a, b) => b.totalTokens.compareTo(a.totalTokens));
    return items;
  }

  Future<List<ComputeSpecialistDeliveryItem>> fetchSpecialistUsage({
    String period = 'month',
  }) async {
    final raw = await _getJson('/usage-specialists?period=$period');
    if (raw is! Map) return const [];
    final list = raw['deliveries'] as List? ?? const [];
    final items = list
        .whereType<Map>()
        .map(
          (e) => ComputeSpecialistDeliveryItem.fromJson(
            Map<String, dynamic>.from(e),
          ),
        )
        .where((e) => e.model.isNotEmpty)
        .toList();
    items.sort((a, b) => b.requests.compareTo(a.requests));
    return items;
  }

  Future<List<ComputePricingItem>> fetchPricing() async {
    final raw = await _getJson('/pricing');
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => ComputePricingItem.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.model.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<ComputeModelProbeItem>> fetchModelProbes() async {
    final raw = await _getJson('/models');
    if (raw is! Map) return const [];
    final probes = raw['probes'];
    if (probes is! Map) return const [];
    final items = <ComputeModelProbeItem>[];
    probes.forEach((k, v) {
      items.add(
        ComputeModelProbeItem(
          model: '$k'.trim(),
          online: v == true || (v is num && v.round() == 1),
        ),
      );
    });
    return items;
  }

  Future<ComputeReservationsData> fetchReservations() async {
    final raw = await _getJson('/reservations/available');
    if (raw is! Map) return const ComputeReservationsData();
    return ComputeReservationsData.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<ComputeNodeMetricPoint>> fetchNodeMetrics(
    int nodeId, {
    int minutes = 15,
  }) async {
    final raw = await _getJson('/nodes/$nodeId/metrics?minutes=$minutes');
    final list = raw is List
        ? raw
        : (raw is Map
              ? (raw['points'] ?? raw['samples'] ?? raw['items'])
              : null);
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map(
          (e) => ComputeNodeMetricPoint.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(growable: false);
  }

  /// 开启秒级 WebSocket 实时订阅，断线自动指数退避重连 + 5 秒 HTTP 兜底轮询。
  ComputeRealtimeStreamController openRealtimeStream({
    required void Function(ComputeRealtimeSnapshot snapshot) onSnapshot,
    required void Function(bool wsConnected) onConnectionChanged,
  }) {
    return ComputeRealtimeStreamController(
      service: this,
      onSnapshot: onSnapshot,
      onConnectionChanged: onConnectionChanged,
    )..start();
  }

  void dispose() {
    _client.close();
  }
}

class ComputeRealtimeStreamController {
  ComputeRealtimeStreamController({
    required this.service,
    required this.onSnapshot,
    required this.onConnectionChanged,
  });

  final ComputeMonitorService service;
  final void Function(ComputeRealtimeSnapshot snapshot) onSnapshot;
  final void Function(bool wsConnected) onConnectionChanged;

  bool _disposed = false;
  int _lastSequence = 0;
  int _backoffIdx = 0;
  static const _backoffSecs = [1, 2, 4, 8, 15];

  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  Timer? _fallbackPollTimer;

  void start() {
    if (kIsWeb) {
      // Browser WebSocket API cannot send custom Authorization headers; use 5s HTTP polling.
      onConnectionChanged(false);
      _startFallbackPolling();
      return;
    }
    _connectWs();
  }

  Future<void> _connectWs() async {
    if (_disposed) return;
    try {
      final ws = await WebSocket.connect(
        service.wsUrl,
        headers: {
          if (service.authToken.isNotEmpty)
            'Authorization': 'Bearer ${service.authToken}',
        },
      ).timeout(const Duration(seconds: 8));
      if (_disposed) {
        await ws.close();
        return;
      }
      _ws = ws;
      _backoffIdx = 0;
      _stopFallbackPolling();
      onConnectionChanged(true);

      final subMsg = <String, dynamic>{
        'op': 'subscribe',
        'stream_id': 'ops-internal',
        if (_lastSequence > 0) 'after': _lastSequence,
      };
      ws.add(jsonEncode(subMsg));

      _wsSub = ws.listen(
        (event) {
          if (_disposed) return;
          try {
            final decoded = jsonDecode('$event');
            if (decoded is Map) {
              final data = decoded['data'] is Map
                  ? Map<String, dynamic>.from(decoded['data'] as Map)
                  : Map<String, dynamic>.from(decoded);
              if (data.containsKey('nodes') || data.containsKey('pools')) {
                final snap = ComputeRealtimeSnapshot.fromJson(data);
                if (snap.sequence > 0) _lastSequence = snap.sequence;
                onSnapshot(snap);
              }
            }
          } catch (_) {}
        },
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _handleDisconnect() {
    if (_disposed) return;
    _wsSub?.cancel();
    _wsSub = null;
    _ws = null;
    onConnectionChanged(false);
    _startFallbackPolling();

    final delay = _backoffSecs[_backoffIdx.clamp(0, _backoffSecs.length - 1)];
    if (_backoffIdx < _backoffSecs.length - 1) _backoffIdx++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delay), _connectWs);
  }

  void _startFallbackPolling() {
    if (_fallbackPollTimer != null || _disposed) return;
    _fallbackPollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_disposed) return;
      try {
        final snap = await service.fetchRealtime();
        if (!_disposed) {
          if (snap.sequence > 0) _lastSequence = snap.sequence;
          onSnapshot(snap);
        }
      } catch (_) {}
    });
  }

  void _stopFallbackPolling() {
    _fallbackPollTimer?.cancel();
    _fallbackPollTimer = null;
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _stopFallbackPolling();
    _wsSub?.cancel();
    _ws?.close();
  }
}
