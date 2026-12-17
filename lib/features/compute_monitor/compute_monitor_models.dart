import 'dart:math' as math;

/// 无相灯塔 · Telos 实时算力监控数据模型与中文映射表。

const Map<String, String> kComputeModelDisplayNames = {
  'turtle-1.0-telos': '小无相智能总入口',
  'telos-gateway': '小无相智能总网关',
  'deepseek-v4-flash': '深度思考旗舰 · DeepSeek',
  'deepseek-v4-pro': '深度思考旗舰 · DeepSeek Pro',
  'qwen4-35b-a3b': '千问4 · 日常快答',
  'qwen3.5-4b-vision': '轻量视觉识图',
  'qwen35-4b-vision': '轻量视觉识图',
  'z-image-turbo': '极速 AI 画图',
  'qwen3-embedding-0.6b': '知识库向量引擎',
  'qwen3-embedding': '知识库向量引擎',
  'qwen3-reranker-0.6b': '知识库精排引擎',
  'qwen3-reranker': '知识库精排引擎',
  'qwen3-asr-1.7b': '语音转文字',
  'qwen3-asr': '语音转文字',
};

const Map<String, String> kComputeRouteReasonLabels = {
  'auto_fast_qwen4': '日常快答自动分流',
  'auto_heavy_ds': '复杂任务/代码自动分流',
  'auto_heavy_ds_kw': '复杂任务/代码自动分流',
  'auto_heavy_ds_len': '超长文本自动分流',
  'auto_heavy_ds_think': '深度思考自动分流',
  'vision_complex_qwen4': '复杂图表识图',
  'vision_fast_4b': '常规快速识图',
  'vision': '常规快速识图',
  'auto_chat_image': '对话直接生图',
  'direct': '指定能力直连',
  'failover_qwen4_to_ds': '千问故障自动切旗舰',
  'failover_ds_to_qwen4': '旗舰故障自动切千问',
  'failover_vis_to_qwen4': '识图自动兜底千问',
};

const Map<String, String> kComputeAlertLabels = {
  'node_1_memory_low': '1号机内存预占偏高（DeepSeek 1M 缓存常驻）',
  'node_2_memory_low': '2号机内存预占偏高（DeepSeek 1M 缓存常驻）',
  'node_3_memory_low': '3号机内存预占偏高（千问4 1M 缓存常驻）',
  'node_4_memory_low': '4号机内存余量偏低',
  'meter_stale': '计量同步短暂延迟',
  'probes_unknown': '服务探活暂未返回',
};

String computeModelNameCn(String raw) {
  final key = raw.trim();
  return kComputeModelDisplayNames[key] ?? key;
}

String computeRouteReasonCn(String raw) {
  final key = raw.trim();
  return kComputeRouteReasonLabels[key] ?? (key.isEmpty ? '默认路由' : key);
}

String computeAlertCn(String code) {
  final key = code.trim();
  return kComputeAlertLabels[key] ?? key;
}

String computePoolNameCn(String poolId) {
  return switch (poolId.trim().toLowerCase()) {
    'flagship' => '旗舰池',
    'general' => '通用池',
    'specialist' => '专家池',
    _ => poolId,
  };
}

String computePoolSubtitleCn(String poolId, List<int> nodeIds) {
  final nodesText = nodeIds.isEmpty ? '' : '${nodeIds.join("+")}号机';
  return switch (poolId.trim().toLowerCase()) {
    'flagship' => '$nodesText · DeepSeek 旗舰',
    'general' => '$nodesText · 千问4 快答',
    'specialist' => '$nodesText · 视觉/生图/语音',
    _ => nodesText,
  };
}

String formatComputeTokens(int tokens) {
  if (tokens >= 100000000) {
    return '${(tokens / 100000000).toStringAsFixed(2)} 亿';
  }
  if (tokens >= 10000) {
    return '${(tokens / 10000).toStringAsFixed(tokens >= 1000000 ? 0 : 1)} 万';
  }
  return '$tokens';
}

({String number, String unit}) splitComputeTokens(int tokens) {
  if (tokens >= 100000000) {
    return (number: (tokens / 100000000).toStringAsFixed(2), unit: '亿 tokens');
  }
  if (tokens >= 10000) {
    return (
      number: (tokens / 10000).toStringAsFixed(tokens >= 1000000 ? 1 : 2),
      unit: '万 tokens',
    );
  }
  return (number: '$tokens', unit: 'tokens');
}

double _numToDouble(Object? raw, [double fallback = 0]) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

double? _numToNullableDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}

int _numToInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _numToNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

class ComputeProductionBucket {
  const ComputeProductionBucket({
    this.records = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.referenceCny,
    this.aliasEstimateCny,
    this.ttftP95Ms,
    this.coveragePct,
  });

  final int records;
  final int inputTokens;
  final int outputTokens;
  final double? referenceCny;
  final double? aliasEstimateCny;
  final double? ttftP95Ms;
  final double? coveragePct;

  int get totalTokens => inputTokens + outputTokens;

  double get totalEstimatedCny =>
      (referenceCny ?? 0) + (aliasEstimateCny ?? 0);

  factory ComputeProductionBucket.fromJson(Map<String, dynamic> json) {
    return ComputeProductionBucket(
      records: _numToInt(json['records']),
      inputTokens: _numToInt(json['input_tokens']),
      outputTokens: _numToInt(json['output_tokens']),
      referenceCny: _numToNullableDouble(json['reference_cny']),
      aliasEstimateCny: _numToNullableDouble(json['alias_estimate_cny']),
      ttftP95Ms: _numToNullableDouble(json['ttft_p95_ms']),
      coveragePct: _numToNullableDouble(json['coverage_pct']),
    );
  }
}

class ComputeGatewaySnapshot {
  const ComputeGatewaySnapshot({
    this.requestsTotal = 0,
    this.dsActive = 0,
    this.dsWaiting = 0,
    this.qwen4Active = 0,
    this.qwen4Waiting = 0,
    this.visActive = 0,
    this.errors429 = 0,
    this.errors5xx = 0,
  });

  final int requestsTotal;
  final int dsActive;
  final int dsWaiting;
  final int qwen4Active;
  final int qwen4Waiting;
  final int visActive;
  final int errors429;
  final int errors5xx;

  int get totalActive => dsActive + qwen4Active + visActive;
  int get totalWaiting => dsWaiting + qwen4Waiting;
  int get totalErrors => errors429 + errors5xx;

  factory ComputeGatewaySnapshot.fromJson(Map<String, dynamic> json) {
    return ComputeGatewaySnapshot(
      requestsTotal: _numToInt(json['requests_total']),
      dsActive: _numToInt(json['ds_active']),
      dsWaiting: _numToInt(json['ds_waiting']),
      qwen4Active: _numToInt(json['qwen4_active']),
      qwen4Waiting: _numToInt(json['qwen4_waiting']),
      visActive: _numToInt(json['vis_active']),
      errors429: _numToInt(json['errors_429_total']),
      errors5xx: _numToInt(json['errors_5xx_total']),
    );
  }
}

class ComputePoolSnapshot {
  const ComputePoolSnapshot({
    required this.poolId,
    this.nodeIds = const [],
    this.active,
    this.waiting,
    this.outputTps,
  });

  final String poolId;
  final List<int> nodeIds;
  final int? active;
  final int? waiting;
  final double? outputTps;

  factory ComputePoolSnapshot.fromJson(Map<String, dynamic> json) {
    final rawIds = json['node_ids'] as List? ?? const [];
    return ComputePoolSnapshot(
      poolId: '${json['pool_id'] ?? ''}'.trim(),
      nodeIds: rawIds.map((e) => _numToInt(e)).where((e) => e > 0).toList(),
      active: _numToNullableInt(json['active']),
      waiting: _numToNullableInt(json['waiting']),
      outputTps: _numToNullableDouble(json['output_tps']),
    );
  }
}

class ComputeLinkStatus {
  const ComputeLinkStatus({
    required this.name,
    required this.up,
    this.speedMbps = 0,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.rxErrors = 0,
    this.txErrors = 0,
  });

  final String name;
  final bool up;
  final int speedMbps;
  final int rxBytes;
  final int txBytes;
  final int rxErrors;
  final int txErrors;

  factory ComputeLinkStatus.fromJson(String name, Map<String, dynamic> json) {
    final upVal = json['up'];
    final isUp = upVal == true || _numToInt(upVal) == 1;
    return ComputeLinkStatus(
      name: name,
      up: isUp,
      speedMbps: _numToInt(json['speed_mbps']),
      rxBytes: _numToInt(json['rx_bytes']),
      txBytes: _numToInt(json['tx_bytes']),
      rxErrors: _numToInt(json['rx_errors']),
      txErrors: _numToInt(json['tx_errors']),
    );
  }
}

class ComputeNodeSnapshot {
  const ComputeNodeSnapshot({
    required this.id,
    this.stale = false,
    this.gpuPct = 0,
    this.cpuPct = 0,
    this.tempC = 0,
    this.watts = 0,
    this.memTotal = 0,
    this.memAvailable = 0,
    this.diskTotal = 0,
    this.diskFree = 0,
    this.outputTps = 0,
    this.kvCacheUsagePct = 0,
    this.probes = const {},
    this.links = const [],
  });

  final int id;
  final bool stale;
  final double gpuPct;
  final double cpuPct;
  final double tempC;
  final double watts;
  final int memTotal;
  final int memAvailable;
  final int diskTotal;
  final int diskFree;
  final double outputTps;
  final double kvCacheUsagePct;
  final Map<String, bool> probes;
  final List<ComputeLinkStatus> links;

  double get memUsedPct {
    if (memTotal <= 0) return 0;
    return (((memTotal - memAvailable) / memTotal) * 100).clamp(0.0, 100.0);
  }

  double get diskUsedPct {
    if (diskTotal <= 0) return 0;
    return (((diskTotal - diskFree) / diskTotal) * 100).clamp(0.0, 100.0);
  }

  /// 环形热力评分（0~100），严格遵循对接文档第六章公式：
  /// 统一内存占用率×0.45 + GPU利用率×0.30 + min(100, 输出tok/s×1.2)×0.15 + clamp((温度-30)×2,0,100)×0.10
  int get thermalScore {
    if (stale) return 0;
    final tpsPart = math.min(100.0, outputTps * 1.2);
    final tempPart = ((tempC - 30.0) * 2.0).clamp(0.0, 100.0);
    final raw =
        memUsedPct * 0.45 + gpuPct * 0.30 + tpsPart * 0.15 + tempPart * 0.10;
    return raw.round().clamp(0, 100);
  }

  factory ComputeNodeSnapshot.fromJson(Map<String, dynamic> json) {
    final probesRaw = json['probes'];
    final probes = <String, bool>{};
    if (probesRaw is Map) {
      probesRaw.forEach((k, v) {
        probes['$k'] = v == true || _numToInt(v) == 1;
      });
    }
    final linksRaw = json['links'];
    final links = <ComputeLinkStatus>[];
    if (linksRaw is Map) {
      linksRaw.forEach((k, v) {
        if (v is Map) {
          links.add(
            ComputeLinkStatus.fromJson('$k', Map<String, dynamic>.from(v)),
          );
        }
      });
    }
    return ComputeNodeSnapshot(
      id: _numToInt(json['id'] ?? json['node'] ?? json['n']),
      stale: json['stale'] == true,
      gpuPct: _numToDouble(json['gpu_pct']),
      cpuPct: _numToDouble(json['cpu_pct']),
      tempC: _numToDouble(json['temp_c']),
      watts: _numToDouble(json['watts']),
      memTotal: _numToInt(json['mem_total']),
      memAvailable: _numToInt(json['mem_available']),
      diskTotal: _numToInt(json['disk_total']),
      diskFree: _numToInt(json['disk_free']),
      outputTps: _numToDouble(json['output_tps']),
      kvCacheUsagePct: _numToDouble(json['kv_cache_usage_perc']) * 100,
      probes: probes,
      links: links,
    );
  }
}

class ComputeRealtimeSnapshot {
  const ComputeRealtimeSnapshot({
    this.streamId = '',
    this.sequence = 0,
    this.observedAt = '',
    this.onlineNodes = 0,
    this.quality = 'ok',
    this.newApiOk = true,
    this.newApiLatencyMs = 0,
    this.alerts = const [],
    this.gateway = const ComputeGatewaySnapshot(),
    this.rolling60m = const ComputeProductionBucket(),
    this.today = const ComputeProductionBucket(),
    this.month = const ComputeProductionBucket(),
    this.year = const ComputeProductionBucket(),
    this.all = const ComputeProductionBucket(),
    this.hasProductionToday = false,
    this.hasProductionMonth = false,
    this.hasProductionYear = false,
    this.hasProductionAll = false,
    this.pools = const [],
    this.nodes = const [],
  });

  final String streamId;
  final int sequence;
  final String observedAt;
  final int onlineNodes;
  final String quality;
  final bool newApiOk;
  final double newApiLatencyMs;
  final List<String> alerts;
  final ComputeGatewaySnapshot gateway;
  final ComputeProductionBucket rolling60m;
  final ComputeProductionBucket today;
  final ComputeProductionBucket month;
  final ComputeProductionBucket year;
  final ComputeProductionBucket all;
  final bool hasProductionToday;
  final bool hasProductionMonth;
  final bool hasProductionYear;
  final bool hasProductionAll;
  final List<ComputePoolSnapshot> pools;
  final List<ComputeNodeSnapshot> nodes;

  /// WebSocket 帧仅下发 `rolling_60m`（不含 `production.today` / `month` / `year` / `all`），
  /// 合并上一份快照的累计口径，避免秒级推送把累计 token 清零。
  ComputeRealtimeSnapshot mergePreservingProduction(
    ComputeRealtimeSnapshot? previous,
  ) {
    if (previous == null) return this;
    final keepToday = !hasProductionToday && previous.hasProductionToday;
    final keepMonth = !hasProductionMonth && previous.hasProductionMonth;
    final keepYear = !hasProductionYear && previous.hasProductionYear;
    final keepAll = !hasProductionAll && previous.hasProductionAll;
    if (!keepToday && !keepMonth && !keepYear && !keepAll) return this;
    return ComputeRealtimeSnapshot(
      streamId: streamId,
      sequence: sequence,
      observedAt: observedAt,
      onlineNodes: onlineNodes,
      quality: quality,
      newApiOk: newApiOk,
      newApiLatencyMs: newApiLatencyMs,
      alerts: alerts,
      gateway: gateway,
      rolling60m: rolling60m,
      today: keepToday ? previous.today : today,
      month: keepMonth ? previous.month : month,
      year: keepYear ? previous.year : year,
      all: keepAll ? previous.all : all,
      hasProductionToday: hasProductionToday || previous.hasProductionToday,
      hasProductionMonth: hasProductionMonth || previous.hasProductionMonth,
      hasProductionYear: hasProductionYear || previous.hasProductionYear,
      hasProductionAll: hasProductionAll || previous.hasProductionAll,
      pools: pools,
      nodes: nodes,
    );
  }

  int get totalNodes => nodes.isEmpty ? 4 : nodes.length;

  double get totalWatts =>
      nodes.where((n) => !n.stale).fold(0.0, (sum, n) => sum + n.watts);

  double get avgGpuPct {
    final active = nodes.where((n) => !n.stale).toList(growable: false);
    if (active.isEmpty) return 0;
    return active.fold(0.0, (s, n) => s + n.gpuPct) / active.length;
  }

  double get avgMemUsedPct {
    final active = nodes.where((n) => !n.stale).toList(growable: false);
    if (active.isEmpty) return 0;
    return active.fold(0.0, (s, n) => s + n.memUsedPct) / active.length;
  }

  double get maxTempC {
    final active = nodes.where((n) => !n.stale).toList(growable: false);
    if (active.isEmpty) return 0;
    return active.map((n) => n.tempC).reduce(math.max);
  }

  /// 1+2 号机联合推理吞吐仅取 1 号机引擎值（避免重复相加）
  double get totalOutputTps {
    double sum = 0;
    final hasNode1 = nodes.any((n) => n.id == 1 && !n.stale);
    for (final n in nodes) {
      if (n.stale) continue;
      if (n.id == 2 && hasNode1) continue;
      sum += n.outputTps;
    }
    return sum;
  }

  int poolThermalScore(ComputePoolSnapshot pool) {
    final matched = nodes
        .where((n) => pool.nodeIds.contains(n.id) && !n.stale)
        .toList(growable: false);
    if (matched.isEmpty) return 0;
    final sum = matched.fold<int>(0, (s, n) => s + n.thermalScore);
    return (sum / matched.length).round();
  }

  factory ComputeRealtimeSnapshot.fromJson(Map<String, dynamic> json) {
    final newApi = json['new_api'] is Map
        ? Map<String, dynamic>.from(json['new_api'] as Map)
        : const <String, dynamic>{};
    final gw = json['gateway'] is Map
        ? Map<String, dynamic>.from(json['gateway'] as Map)
        : const <String, dynamic>{};
    final prod = json['production'] is Map
        ? Map<String, dynamic>.from(json['production'] as Map)
        : const <String, dynamic>{};
    final r60Raw = prod['rolling_60m'] ?? json['rolling_60m'];
    final todayRaw = prod['today'];
    final monthRaw = prod['month'];
    final yearRaw = prod['year'];
    final allRaw = prod['all'];

    final pools = (json['pools'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => ComputePoolSnapshot.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    final nodes = (json['nodes'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => ComputeNodeSnapshot.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    nodes.sort((a, b) => a.id.compareTo(b.id));

    return ComputeRealtimeSnapshot(
      streamId: '${json['stream_id'] ?? ''}'.trim(),
      sequence: _numToInt(json['sequence']),
      observedAt: '${json['observed_at'] ?? ''}'.trim(),
      onlineNodes: _numToInt(
        json['online_nodes'],
        nodes.where((n) => !n.stale).length,
      ),
      quality: '${json['quality'] ?? 'ok'}'.trim(),
      newApiOk: newApi['ok'] != false,
      newApiLatencyMs: _numToDouble(newApi['latency_ms']),
      alerts: (json['alerts'] as List? ?? const [])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false),
      gateway: ComputeGatewaySnapshot.fromJson(gw),
      rolling60m: r60Raw is Map
          ? ComputeProductionBucket.fromJson(Map<String, dynamic>.from(r60Raw))
          : const ComputeProductionBucket(),
      today: todayRaw is Map
          ? ComputeProductionBucket.fromJson(
              Map<String, dynamic>.from(todayRaw),
            )
          : const ComputeProductionBucket(),
      month: monthRaw is Map
          ? ComputeProductionBucket.fromJson(
              Map<String, dynamic>.from(monthRaw),
            )
          : const ComputeProductionBucket(),
      year: yearRaw is Map
          ? ComputeProductionBucket.fromJson(
              Map<String, dynamic>.from(yearRaw),
            )
          : const ComputeProductionBucket(),
      all: allRaw is Map
          ? ComputeProductionBucket.fromJson(
              Map<String, dynamic>.from(allRaw),
            )
          : const ComputeProductionBucket(),
      hasProductionToday: todayRaw is Map,
      hasProductionMonth: monthRaw is Map,
      hasProductionYear: yearRaw is Map,
      hasProductionAll: allRaw is Map,
      pools: pools,
      nodes: nodes,
    );
  }
}

class ComputeSparkBar {
  const ComputeSparkBar({
    required this.label,
    required this.value,
    this.peak = 0,
    this.secondary = '',
    this.isCurrent = false,
  });

  final String label;
  final double value;
  final double peak;
  final String secondary;
  final bool isCurrent;
}

class ComputeModelUsageItem {
  const ComputeModelUsageItem({
    required this.modelName,
    this.records = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.ttftP95Ms,
    this.referenceCny,
    this.aliasEstimateCny,
  });

  final String modelName;
  final int records;
  final int inputTokens;
  final int outputTokens;
  final double? ttftP95Ms;
  final double? referenceCny;
  final double? aliasEstimateCny;

  int get totalTokens => inputTokens + outputTokens;
  double get estimatedCny => (referenceCny ?? 0) + (aliasEstimateCny ?? 0);
  String get displayName => computeModelNameCn(modelName);

  factory ComputeModelUsageItem.fromJson(Map<String, dynamic> json) {
    return ComputeModelUsageItem(
      modelName: '${json['model_name'] ?? ''}'.trim(),
      records: _numToInt(json['records']),
      inputTokens: _numToInt(json['input_tokens']),
      outputTokens: _numToInt(json['output_tokens']),
      ttftP95Ms: _numToNullableDouble(json['ttft_p95_ms']),
      referenceCny: _numToNullableDouble(json['reference_cny']),
      aliasEstimateCny: _numToNullableDouble(json['alias_estimate_cny']),
    );
  }
}

class ComputeRouteItem {
  const ComputeRouteItem({
    required this.model,
    required this.reason,
    this.events = 0,
    this.httpErrors = 0,
    this.elapsedP95Sec = 0,
  });

  final String model;
  final String reason;
  final int events;
  final int httpErrors;
  final double elapsedP95Sec;

  factory ComputeRouteItem.fromJson(Map<String, dynamic> json) {
    return ComputeRouteItem(
      model: '${json['model'] ?? ''}'.trim(),
      reason: '${json['reason'] ?? ''}'.trim(),
      events: _numToInt(json['events']),
      httpErrors: _numToInt(json['http_errors']),
      elapsedP95Sec: _numToDouble(json['elapsed_p95_seconds']),
    );
  }
}

class ComputeCostsNodeItem {
  const ComputeCostsNodeItem({
    required this.node,
    this.gpuKwh = 0,
    this.avgGpuWatts = 0,
    this.coveragePct = 0,
    this.electricityCny,
    this.depreciationCny,
  });

  final int node;
  final double gpuKwh;
  final double avgGpuWatts;
  final double coveragePct;
  final double? electricityCny;
  final double? depreciationCny;

  factory ComputeCostsNodeItem.fromJson(Map<String, dynamic> json) {
    return ComputeCostsNodeItem(
      node: _numToInt(json['node']),
      gpuKwh: _numToDouble(json['gpu_kwh']),
      avgGpuWatts: _numToDouble(json['avg_gpu_watts']),
      coveragePct: _numToDouble(json['coverage_pct']),
      electricityCny: _numToNullableDouble(json['observed_gpu_electricity_cny']),
      depreciationCny: _numToNullableDouble(json['depreciation_cny']),
    );
  }
}

class ComputeCostsData {
  const ComputeCostsData({
    this.period = 'today',
    this.observedGpuKwh = 0,
    this.totalElectricityCnyApi,
    this.totalDepreciationCnyApi,
    this.totalFixedCny,
    this.referenceValueCny,
    this.wholeSystemCostCny,
    this.netSavingsCny,
    this.nodes = const [],
  });

  final String period;
  final double observedGpuKwh;
  final double? totalElectricityCnyApi;
  final double? totalDepreciationCnyApi;
  final double? totalFixedCny;
  final double? referenceValueCny;
  final double? wholeSystemCostCny;
  final double? netSavingsCny;
  final List<ComputeCostsNodeItem> nodes;

  double get totalElectricityCny {
    if (totalElectricityCnyApi != null) return totalElectricityCnyApi!;
    var sum = 0.0;
    var hasAny = false;
    for (final n in nodes) {
      if (n.electricityCny != null) {
        sum += n.electricityCny!;
        hasAny = true;
      }
    }
    return hasAny ? sum : -1;
  }

  double get totalDepreciationCny {
    if (totalDepreciationCnyApi != null) return totalDepreciationCnyApi!;
    var sum = 0.0;
    var hasAny = false;
    for (final n in nodes) {
      if (n.depreciationCny != null) {
        sum += n.depreciationCny!;
        hasAny = true;
      }
    }
    return hasAny ? sum : -1;
  }

  factory ComputeCostsData.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'] as List? ?? const [];
    final nodes = rawNodes
        .whereType<Map>()
        .map(
          (e) => ComputeCostsNodeItem.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList()
      ..sort((a, b) => a.node.compareTo(b.node));
    return ComputeCostsData(
      period: '${json['period'] ?? 'today'}'.trim(),
      observedGpuKwh: _numToDouble(json['observed_gpu_kwh']),
      totalElectricityCnyApi: _numToNullableDouble(
        json['total_electricity_cny'],
      ),
      totalDepreciationCnyApi: _numToNullableDouble(
        json['total_depreciation_cny'],
      ),
      totalFixedCny: _numToNullableDouble(json['total_fixed_cny']),
      referenceValueCny: _numToNullableDouble(json['reference_value_cny']),
      wholeSystemCostCny: _numToNullableDouble(json['whole_system_cost_cny']),
      netSavingsCny: _numToNullableDouble(json['net_savings_cny']),
      nodes: nodes,
    );
  }
}

class ComputeHeatmapCell {
  const ComputeHeatmapCell({
    required this.node,
    required this.hour,
    this.gpu = 0,
    this.peak = 0,
    this.coveragePct = 0,
    this.isCurrent = false,
  });

  final int node;
  final int hour;
  final double gpu;
  final double peak;
  final double coveragePct;
  final bool isCurrent;
}

class ComputeHeatmapRow {
  const ComputeHeatmapRow({
    required this.node,
    required this.hours,
  });

  final int node;
  final List<ComputeHeatmapCell> hours;
}

class ComputeHeatmapData {
  const ComputeHeatmapData({
    this.day = '',
    this.rows = const [],
    this.bars = const [],
  });

  final String day;
  final List<ComputeHeatmapRow> rows;
  final List<ComputeSparkBar> bars;
}

class ComputeCapacityData {
  const ComputeCapacityData({
    this.slots = const {},
    this.counts = const {},
    this.basis = '',
  });

  final Map<String, int> slots;
  final Map<String, int> counts;
  final String basis;

  factory ComputeCapacityData.fromJson(Map<String, dynamic> json) {
    final cal = json['latest_joint_text_calibration'];
    if (cal is! Map) return const ComputeCapacityData();
    final slots = <String, int>{};
    if (cal['slots'] is Map) {
      (cal['slots'] as Map).forEach((k, v) {
        slots['$k'] = _numToInt(v);
      });
    }
    final counts = <String, int>{};
    if (cal['counts'] is Map) {
      (cal['counts'] as Map).forEach((k, v) {
        counts['$k'] = _numToInt(v);
      });
    }
    return ComputeCapacityData(
      slots: slots,
      counts: counts,
      basis: '${cal['basis'] ?? ''}'.trim(),
    );
  }
}

class ComputeAlertHistoryItem {
  const ComputeAlertHistoryItem({
    required this.id,
    required this.code,
    required this.started,
    this.resolved = '',
  });

  final int id;
  final String code;
  final String started;
  final String resolved;

  bool get isResolved => resolved.isNotEmpty;

  factory ComputeAlertHistoryItem.fromJson(Map<String, dynamic> json) {
    return ComputeAlertHistoryItem(
      id: _numToInt(json['id']),
      code: '${json['code'] ?? ''}'.trim(),
      started: '${json['started'] ?? ''}'.trim(),
      resolved: '${json['resolved'] ?? ''}'.trim(),
    );
  }
}

class ComputeDataQuality {
  const ComputeDataQuality({
    this.meterAgeSeconds = 0,
    this.traceReaderOnline = false,
    this.unmappedApplications = 0,
    this.matchedRecords24h = 0,
    this.unlinkedRecords24h = 0,
  });

  final double meterAgeSeconds;
  final bool traceReaderOnline;
  final int unmappedApplications;
  final int matchedRecords24h;
  final int unlinkedRecords24h;

  factory ComputeDataQuality.fromJson(Map<String, dynamic> json) {
    var matched = 0;
    var unlinked = 0;
    final traces = json['trace_24h'] as List? ?? const [];
    for (final t in traces) {
      if (t is! Map) continue;
      final state = '${t['trace_state'] ?? ''}'.trim();
      final rec = _numToInt(t['records']);
      if (state == 'matched') {
        matched += rec;
      } else {
        unlinked += rec;
      }
    }
    return ComputeDataQuality(
      meterAgeSeconds: _numToDouble(json['meter_age_seconds']),
      traceReaderOnline: json['trace_reader_online'] == true,
      unmappedApplications: _numToInt(json['unmapped_applications']),
      matchedRecords24h: matched,
      unlinkedRecords24h: unlinked,
    );
  }
}

class ComputePricingTier {
  const ComputePricingTier({
    this.cacheHit = '',
    this.input = '',
    this.output = '',
  });

  final String cacheHit;
  final String input;
  final String output;

  bool get isEmpty => cacheHit.isEmpty && input.isEmpty && output.isEmpty;

  /// 解析服务端 Postgres 数组字符串 `"{0.02,1,4}"` -> 缓存/输入/输出单价（元/百万 tokens）。
  factory ComputePricingTier.parse(Object? raw) {
    if (raw == null) return const ComputePricingTier();
    final cleaned = '$raw'.replaceAll('{', '').replaceAll('}', '').trim();
    if (cleaned.isEmpty) return const ComputePricingTier();
    final parts = cleaned.split(',').map((e) => e.trim()).toList();
    return ComputePricingTier(
      cacheHit: parts.isNotEmpty ? parts[0] : '',
      input: parts.length > 1 ? parts[1] : '',
      output: parts.length > 2 ? parts[2] : '',
    );
  }

  String formatLabel() {
    final segs = <String>[
      if (input.isNotEmpty) '入¥$input',
      if (output.isNotEmpty) '出¥$output',
      if (cacheHit.isNotEmpty) '缓¥$cacheHit',
    ];
    return segs.join(' / ');
  }
}

class ComputePricingItem {
  const ComputePricingItem({
    required this.model,
    this.version = '',
    this.offpeak = const ComputePricingTier(),
    this.peak = const ComputePricingTier(),
  });

  final String model;
  final String version;
  final ComputePricingTier offpeak;
  final ComputePricingTier peak;

  String get displayName => computeModelNameCn(model);

  factory ComputePricingItem.fromJson(Map<String, dynamic> json) {
    return ComputePricingItem(
      model: '${json['model'] ?? ''}'.trim(),
      version: '${json['version'] ?? ''}'.trim(),
      offpeak: ComputePricingTier.parse(json['offpeak']),
      peak: ComputePricingTier.parse(json['peak']),
    );
  }
}

class ComputeNodeMetricPoint {
  const ComputeNodeMetricPoint({
    required this.ts,
    this.gpuPct = 0,
    this.tempC = 0,
    this.watts = 0,
    this.outputTps = 0,
    this.cpuPct = 0,
  });

  final double ts;
  final double gpuPct;
  final double tempC;
  final double watts;
  final double outputTps;
  final double cpuPct;

  factory ComputeNodeMetricPoint.fromJson(Map<String, dynamic> json) {
    final p = json['payload'] is Map
        ? Map<String, dynamic>.from(json['payload'] as Map)
        : json;
    return ComputeNodeMetricPoint(
      ts: _numToDouble(json['ts']),
      gpuPct: _numToDouble(p['gpu_pct']),
      tempC: _numToDouble(p['temp_c']),
      watts: _numToDouble(p['watts']),
      outputTps: _numToDouble(p['output_tps']),
      cpuPct: _numToDouble(p['cpu_pct']),
    );
  }
}

class ComputeModelProbeItem {
  const ComputeModelProbeItem({required this.model, required this.online});

  final String model;
  final bool online;

  String get displayName => computeModelNameCn(model);
}

class ComputeReservationPool {
  const ComputeReservationPool({
    required this.poolId,
    this.nodeIds = const [],
    this.active,
    this.waiting,
    this.outputTps,
    this.availableSlots,
    this.reason = '',
    this.engineNames = const [],
  });

  final String poolId;
  final List<int> nodeIds;
  final int? active;
  final int? waiting;
  final double? outputTps;
  final int? availableSlots;
  final String reason;
  final List<String> engineNames;

  factory ComputeReservationPool.fromJson(Map<String, dynamic> json) {
    final rawIds = json['node_ids'] as List? ?? const [];
    final enginesRaw = json['engines'];
    final engineNames = <String>[];
    if (enginesRaw is Map) {
      for (final k in enginesRaw.keys) {
        engineNames.add('$k');
      }
    }
    return ComputeReservationPool(
      poolId: '${json['pool_id'] ?? ''}'.trim(),
      nodeIds: rawIds.map((e) => _numToInt(e)).where((e) => e > 0).toList(),
      active: _numToNullableInt(json['active']),
      waiting: _numToNullableInt(json['waiting']),
      outputTps: _numToNullableDouble(json['output_tps']),
      availableSlots: _numToNullableInt(json['available_slots']),
      reason: '${json['reason'] ?? ''}'.trim(),
      engineNames: engineNames,
    );
  }
}

class ComputeRouteAttributionItem {
  const ComputeRouteAttributionItem({
    required this.modelName,
    required this.actualModel,
    this.traceState = '',
    this.records = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.ttftP95Ms,
    this.referenceCny,
  });

  final String modelName;
  final String actualModel;
  final String traceState;
  final int records;
  final int inputTokens;
  final int outputTokens;
  final double? ttftP95Ms;
  final double? referenceCny;

  int get totalTokens => inputTokens + outputTokens;

  factory ComputeRouteAttributionItem.fromJson(Map<String, dynamic> json) {
    return ComputeRouteAttributionItem(
      modelName: '${json['model_name'] ?? ''}'.trim(),
      actualModel: '${json['actual_model'] ?? ''}'.trim(),
      traceState: '${json['trace_state'] ?? ''}'.trim(),
      records: _numToInt(json['records']),
      inputTokens: _numToInt(json['input_tokens']),
      outputTokens: _numToInt(json['output_tokens']),
      ttftP95Ms: _numToNullableDouble(json['ttft_p95_ms']),
      referenceCny: _numToNullableDouble(json['reference_cny']),
    );
  }
}

class ComputeSpecialistDeliveryItem {
  const ComputeSpecialistDeliveryItem({
    required this.model,
    this.requests = 0,
    this.exactRoutes = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.deliveredImages,
    this.referenceCny,
  });

  final String model;
  final int requests;
  final int exactRoutes;
  final int inputTokens;
  final int outputTokens;
  final int? deliveredImages;
  final double? referenceCny;

  int get totalTokens => inputTokens + outputTokens;
  String get displayName => computeModelNameCn(model);

  factory ComputeSpecialistDeliveryItem.fromJson(Map<String, dynamic> json) {
    return ComputeSpecialistDeliveryItem(
      model: '${json['model'] ?? ''}'.trim(),
      requests: _numToInt(json['requests']),
      exactRoutes: _numToInt(json['exact_routes']),
      inputTokens: _numToInt(json['input_tokens']),
      outputTokens: _numToInt(json['output_tokens']),
      deliveredImages: _numToNullableInt(json['delivered_images']),
      referenceCny: _numToNullableDouble(json['reference_cny']),
    );
  }
}

class ComputeReservationsData {
  const ComputeReservationsData({
    this.enabled = false,
    this.reason = '',
    this.pools = const [],
  });

  final bool enabled;
  final String reason;
  final List<ComputeReservationPool> pools;

  String get reasonCn {
    return switch (reason.trim().toLowerCase()) {
      'not_benchmarked' => '混合压测标定中，完成后开放自助预约',
      'disabled' => '当前预约通道已关闭',
      '' => enabled ? '算力预约通道已开放' : '暂未开放预约',
      _ => reason,
    };
  }

  factory ComputeReservationsData.fromJson(Map<String, dynamic> json) {
    final rawPools = json['pools'] as List? ?? const [];
    return ComputeReservationsData(
      enabled: json['enabled'] == true,
      reason: '${json['reason'] ?? ''}'.trim(),
      pools: rawPools
          .whereType<Map>()
          .map(
            (e) => ComputeReservationPool.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(growable: false),
    );
  }
}

/// 产品维度算力消耗汇总项（对应 `GET /ops/v1/usage/applications`）。
class ComputeApplicationUsageItem {
  const ComputeApplicationUsageItem({
    required this.application,
    this.department = '',
    this.records = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.explicitTotalTokens,
    this.referenceCny,
    this.aliasEstimateCny,
    this.ttftP95Ms,
    this.activeUsers,
  });

  final String application;
  final String department;
  final int records;
  final int inputTokens;
  final int outputTokens;
  final int? explicitTotalTokens;
  final double? referenceCny;
  final double? aliasEstimateCny;
  final double? ttftP95Ms;
  final int? activeUsers;

  int get totalTokens {
    final sum = inputTokens + outputTokens;
    if (sum > 0) return sum;
    return explicitTotalTokens ?? 0;
  }

  double get estimatedCny => (referenceCny ?? 0) + (aliasEstimateCny ?? 0);

  String get displayName {
    final name = application.trim();
    if (name.isEmpty || name.toLowerCase() == 'unassigned' || name == 'unknown') {
      return '未归属应用';
    }
    return name;
  }

  bool get isUnassigned {
    final lower = application.trim().toLowerCase();
    return lower.isEmpty || lower == 'unassigned' || lower == 'unknown';
  }

  factory ComputeApplicationUsageItem.fromJson(Map<String, dynamic> json) {
    final rawName =
        json['application'] ??
        json['group_id'] ??
        json['name'] ??
        json['key'] ??
        json['dimension_value'] ??
        json['app_name'] ??
        json['product_name'] ??
        '';
    final inTok = _numToInt(json['input_tokens']);
    final outTok = _numToInt(json['output_tokens']);
    final totTok = _numToNullableInt(json['total_tokens'] ?? json['tokens']);
    return ComputeApplicationUsageItem(
      application: '$rawName'.trim(),
      department: '${json['department'] ?? json['department_name'] ?? ''}'.trim(),
      records: _numToInt(json['records'] ?? json['requests'] ?? json['calls']),
      inputTokens: inTok,
      outputTokens: outTok,
      explicitTotalTokens: totTok,
      referenceCny: _numToNullableDouble(json['reference_cny']),
      aliasEstimateCny: _numToNullableDouble(
        json['alias_estimate_cny'] ?? json['estimated_cny'],
      ),
      ttftP95Ms: _numToNullableDouble(json['ttft_p95_ms']),
      activeUsers: _numToNullableInt(json['active_users'] ?? json['users']),
    );
  }
}

/// 单产品/全局趋势分桶数据点（对应 `GET /ops/v1/trends`）。
class ComputeTrendPoint {
  const ComputeTrendPoint({
    required this.label,
    this.records = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.explicitTotalTokens,
    this.referenceCny,
    this.aliasEstimateCny,
  });

  final String label;
  final int records;
  final int inputTokens;
  final int outputTokens;
  final int? explicitTotalTokens;
  final double? referenceCny;
  final double? aliasEstimateCny;

  int get totalTokens {
    final sum = inputTokens + outputTokens;
    if (sum > 0) return sum;
    return explicitTotalTokens ?? 0;
  }

  double get estimatedCny => (referenceCny ?? 0) + (aliasEstimateCny ?? 0);

  String get shortLabel {
    final s = label.trim();
    if (s.isEmpty) return '-';
    // 2026-12-17T14:00:00+08:00 -> 14:00
    final tIdx = s.indexOf('T');
    if (tIdx >= 0 && s.length >= tIdx + 6) {
      return s.substring(tIdx + 1, tIdx + 6);
    }
    // 2026-12-17 14:00 -> 14:00
    if (s.length >= 16 && s[10] == ' ') {
      return s.substring(11, 16);
    }
    // 2026-12-17 -> 12-17
    if (s.length == 10 && s[4] == '-' && s[7] == '-') {
      return s.substring(5);
    }
    return s;
  }

  factory ComputeTrendPoint.fromJson(Map<String, dynamic> json) {
    final rawLabel =
        json['bucket'] ??
        json['day'] ??
        json['date'] ??
        json['hour'] ??
        json['label'] ??
        json['ts'] ??
        json['time'] ??
        '';
    final labelStr = rawLabel is num
        ? '${rawLabel.toInt().toString().padLeft(2, '0')}:00'
        : '$rawLabel'.trim();
    return ComputeTrendPoint(
      label: labelStr,
      records: _numToInt(json['records'] ?? json['requests']),
      inputTokens: _numToInt(json['input_tokens']),
      outputTokens: _numToInt(json['output_tokens']),
      explicitTotalTokens: _numToNullableInt(
        json['total_tokens'] ?? json['tokens'],
      ),
      referenceCny: _numToNullableDouble(json['reference_cny']),
      aliasEstimateCny: _numToNullableDouble(
        json['alias_estimate_cny'] ?? json['estimated_cny'],
      ),
    );
  }
}
