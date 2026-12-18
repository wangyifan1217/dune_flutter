import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_session.dart';
import 'compute_monitor_models.dart';
import 'compute_monitor_service.dart';

/// 实时算力监控页面（暖白极简视觉 + 呼吸灯效 + 动态交互 + APP/PC 双端适配）。
class ComputeMonitorPage extends StatefulWidget {
  const ComputeMonitorPage({
    super.key,
    this.session,
    this.service,
    this.enableLiveStream = true,
  }) : assert(
         session != null || service != null,
         'ComputeMonitorPage requires either session or service',
       );

  final AuthSession? session;
  final ComputeMonitorService? service;
  final bool enableLiveStream;

  @override
  State<ComputeMonitorPage> createState() => _ComputeMonitorPageState();
}

enum _MonitorTab {
  overview('综合算力'),
  products('产品算力'),
  nodes('四机节点'),
  models('模型用量'),
  heatmap('24h 热力'),
  reservations('算力预约');

  const _MonitorTab(this.label);
  final String label;
}

enum _RangeMode {
  recent60m('近60分', 'today'),
  today('今日', 'today'),
  month('本月', 'month'),
  year('本年', 'year'),
  all('累计', 'all');

  const _RangeMode(this.label, this.apiPeriod);
  final String label;
  final String apiPeriod;
}

class _ComputeMonitorPageState extends State<ComputeMonitorPage>
    with SingleTickerProviderStateMixin {
  late final ComputeMonitorService _service;
  late final bool _ownsService;
  late final AnimationController _pulseCtrl;

  ComputeRealtimeStreamController? _streamCtrl;
  Timer? _auxTimer;

  // 轻量内存缓存：再次打开页面 0ms 秒开，后台静默刷新。
  static ComputeRealtimeSnapshot? _cachedRealtime;
  static ComputeHeatmapData _cachedHeatmap = const ComputeHeatmapData();
  static List<ComputeSparkBar> _cachedMonthBars = const [];
  static List<ComputeSparkBar> _cachedYearBars = const [];
  static List<ComputeSparkBar> _cachedAllBars = const [];
  static List<ComputeModelUsageItem> _cachedModelUsage = const [];
  static List<ComputeRouteItem> _cachedRoutes = const [];
  static ComputeCostsData _cachedCosts = const ComputeCostsData();
  static List<ComputePricingItem> _cachedPricing = const [];
  static ComputeCapacityData _cachedCapacity = const ComputeCapacityData();
  static List<ComputeAlertHistoryItem> _cachedAlertHistory = const [];
  static ComputeDataQuality _cachedDataQuality = const ComputeDataQuality();
  static List<ComputeModelProbeItem> _cachedModelProbes = const [];
  static ComputeReservationsData _cachedReservations =
      const ComputeReservationsData();
  static List<ComputeRouteAttributionItem> _cachedRouteAttribution = const [];
  static List<ComputeSpecialistDeliveryItem> _cachedSpecialists = const [];
  static List<ComputeApplicationUsageItem> _cachedAppUsage = const [];

  _MonitorTab _tab = _MonitorTab.overview;
  _RangeMode _range = _RangeMode.today;
  int? _selectedBarIndex;
  ComputeHeatmapCell? _selectedHeatCell;
  int _reservationHalfDay = DateTime.now().hour >= 12 ? 1 : 0;

  bool _loading = true;
  bool _manualRefreshing = false;
  double _refreshTurns = 0;
  bool _routesLoaded = false;
  bool _routesLoading = false;
  bool _healthLoaded = false;
  bool _reservationsLoaded = false;
  bool _appUsageLoading = false;
  String? _error;
  bool _wsConnected = false;

  ComputeRealtimeSnapshot? _realtime;
  ComputeHeatmapData _heatmap = const ComputeHeatmapData();
  List<ComputeSparkBar> _recent60mBars = const [];
  List<ComputeSparkBar> _dayBars = const [];
  List<ComputeSparkBar> _monthBars = const [];
  List<ComputeSparkBar> _yearBars = const [];
  List<ComputeSparkBar> _allBars = const [];
  List<ComputeModelUsageItem> _modelUsage = const [];
  List<ComputeRouteItem> _routes = const [];
  ComputeCostsData _costs = const ComputeCostsData();
  List<ComputePricingItem> _pricing = const [];
  ComputeCapacityData _capacity = const ComputeCapacityData();
  List<ComputeAlertHistoryItem> _alertHistory = const [];
  ComputeDataQuality _dataQuality = const ComputeDataQuality();
  List<ComputeModelProbeItem> _modelProbes = const [];
  ComputeReservationsData _reservations = const ComputeReservationsData();
  List<ComputeRouteAttributionItem> _routeAttribution = const [];
  List<ComputeSpecialistDeliveryItem> _specialists = const [];
  List<ComputeApplicationUsageItem> _appUsage = const [];

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service =
        widget.service ?? ComputeMonitorService.fromSession(widget.session!);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    if (widget.enableLiveStream && _cachedRealtime != null) {
      _realtime = _cachedRealtime;
      _heatmap = _cachedHeatmap;
      _dayBars = _cachedHeatmap.bars;
      _monthBars = _cachedMonthBars;
      _yearBars = _cachedYearBars;
      _allBars = _cachedAllBars;
      _modelUsage = _cachedModelUsage;
      _routes = _cachedRoutes;
      _costs = _cachedCosts;
      _pricing = _cachedPricing;
      _capacity = _cachedCapacity;
      _alertHistory = _cachedAlertHistory;
      _dataQuality = _cachedDataQuality;
      _modelProbes = _cachedModelProbes;
      _reservations = _cachedReservations;
      _routeAttribution = _cachedRouteAttribution;
      _specialists = _cachedSpecialists;
      _appUsage = _cachedAppUsage;
      _loading = false;
    }

    _loadInitial();
    if (widget.enableLiveStream) {
      _streamCtrl = _service.openRealtimeStream(
        onSnapshot: (snap) {
          if (!mounted) return;
          final merged = snap.mergePreservingProduction(
            _realtime ?? _cachedRealtime,
          );
          _cachedRealtime = merged;
          setState(() {
            _realtime = merged;
            _loading = false;
            _error = null;
          });
        },
        onConnectionChanged: (connected) {
          if (!mounted) return;
          setState(() => _wsConnected = connected);
        },
      );
      _auxTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _refreshAuxData(),
      );
    }
  }

  @override
  void dispose() {
    _streamCtrl?.dispose();
    _auxTimer?.cancel();
    _pulseCtrl.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    // 各接口并行独立更新，绝不被慢接口（如 /routes）阻塞首屏渲染。
    final realtimeFuture = _service
        .fetchRealtime()
        .then((snap) {
          final merged =
              (_realtime != null && _realtime!.sequence > snap.sequence)
              ? _realtime!.mergePreservingProduction(snap)
              : snap.mergePreservingProduction(_realtime ?? _cachedRealtime);
          if (widget.enableLiveStream) _cachedRealtime = merged;
          if (!mounted) return;
          setState(() {
            _realtime = merged;
            _loading = false;
            _error = null;
          });
        })
        .catchError((Object e) {
          if (!mounted) return;
          if (_realtime == null) {
            setState(() {
              _loading = false;
              _error = e.toString().replaceFirst('Exception: ', '');
            });
          }
        });

    unawaited(
      _service
          .fetchHeatmap()
          .then((hm) {
            if (hm.bars.isEmpty && hm.rows.isEmpty) return;
            if (widget.enableLiveStream) _cachedHeatmap = hm;
            if (!mounted) return;
            setState(() {
              _heatmap = hm;
              _dayBars = hm.bars;
            });
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchCapacity()
          .then((cap) {
            if (widget.enableLiveStream) _cachedCapacity = cap;
            if (!mounted) return;
            setState(() => _capacity = cap);
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchModelUsage(period: _range.apiPeriod)
          .then((items) {
            if (widget.enableLiveStream) _cachedModelUsage = items;
            if (!mounted) return;
            setState(() => _modelUsage = items);
          })
          .catchError((_) {}),
    );

    unawaited(_loadApplicationUsage(period: _range.apiPeriod));

    unawaited(
      _service
          .fetchCosts(period: _range.apiPeriod)
          .then((costs) {
            if (widget.enableLiveStream) _cachedCosts = costs;
            if (!mounted) return;
            setState(() => _costs = costs);
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchPricing()
          .then((items) {
            if (widget.enableLiveStream) _cachedPricing = items;
            if (!mounted) return;
            setState(() => _pricing = items);
          })
          .catchError((_) {}),
    );

    if (_tab == _MonitorTab.models) {
      unawaited(_loadModelTabExtras());
    }
    if (_tab == _MonitorTab.heatmap) {
      unawaited(_loadHealthDetails());
    }
    if (_tab == _MonitorTab.reservations) {
      unawaited(_loadReservations());
    }

    await realtimeFuture;
  }

  Future<void> _loadApplicationUsage({required String period}) async {
    if (mounted) setState(() => _appUsageLoading = true);
    try {
      final items = await _service.fetchApplicationUsage(period: period);
      if (widget.enableLiveStream) _cachedAppUsage = items;
      if (!mounted) return;
      setState(() {
        _appUsage = items;
        _appUsageLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _appUsageLoading = false);
    }
  }

  Future<void> _loadModelTabExtras() async {
    final period = _range.apiPeriod;
    unawaited(
      _service
          .fetchModelProbes()
          .then((items) {
            if (widget.enableLiveStream) _cachedModelProbes = items;
            if (mounted) setState(() => _modelProbes = items);
          })
          .catchError((_) {}),
    );
    unawaited(
      _service
          .fetchUsageByRoute(period: period)
          .then((items) {
            if (widget.enableLiveStream) _cachedRouteAttribution = items;
            if (mounted) setState(() => _routeAttribution = items);
          })
          .catchError((_) {}),
    );
    unawaited(
      _service
          .fetchSpecialistUsage(period: period)
          .then((items) {
            if (widget.enableLiveStream) _cachedSpecialists = items;
            if (mounted) setState(() => _specialists = items);
          })
          .catchError((_) {}),
    );
    if (!_routesLoaded) {
      unawaited(_loadRoutes());
    }
  }

  Future<void> _handleManualRefresh() async {
    if (_manualRefreshing) return;
    HapticFeedback.lightImpact();
    setState(() {
      _manualRefreshing = true;
      _refreshTurns += 1.0;
    });
    try {
      await _loadInitial();
      await _refreshAuxData();
    } finally {
      if (mounted) {
        setState(() => _manualRefreshing = false);
      }
    }
  }

  Future<void> _loadReservations() async {
    if (_reservationsLoaded) return;
    _reservationsLoaded = true;
    unawaited(
      _service
          .fetchReservations()
          .then((res) {
            if (widget.enableLiveStream) _cachedReservations = res;
            if (mounted) setState(() => _reservations = res);
          })
          .catchError((_) {}),
    );
  }

  Future<void> _loadHealthDetails() async {
    if (_healthLoaded) return;
    _healthLoaded = true;
    unawaited(
      _service
          .fetchAlertHistory()
          .then((items) {
            if (widget.enableLiveStream) _cachedAlertHistory = items;
            if (mounted) setState(() => _alertHistory = items);
          })
          .catchError((_) {}),
    );
    unawaited(
      _service
          .fetchDataQuality()
          .then((dq) {
            if (widget.enableLiveStream) _cachedDataQuality = dq;
            if (mounted) setState(() => _dataQuality = dq);
          })
          .catchError((_) {}),
    );
  }

  Future<void> _loadRoutes() async {
    if (_routesLoading) return;
    setState(() => _routesLoading = true);
    try {
      final routes = await _service.fetchRoutes(minutes: 60);
      if (widget.enableLiveStream) _cachedRoutes = routes;
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _routesLoaded = true;
        _routesLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _routesLoaded = true;
        _routesLoading = false;
      });
    }
  }

  Future<void> _refreshAuxData() async {
    if (_range == _RangeMode.recent60m) {
      unawaited(_loadRecent60mGpu());
    }
    // WebSocket 帧不含 production.today / production.month，每 30 秒通过 /realtime 同步一次累计口径。
    unawaited(
      _service
          .fetchRealtime()
          .then((snap) {
            final merged =
                (_realtime != null && _realtime!.sequence > snap.sequence)
                ? _realtime!.mergePreservingProduction(snap)
                : snap.mergePreservingProduction(_realtime ?? _cachedRealtime);
            if (widget.enableLiveStream) _cachedRealtime = merged;
            if (mounted) setState(() => _realtime = merged);
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchHeatmap()
          .then((hm) {
            if (hm.bars.isEmpty && hm.rows.isEmpty) return;
            if (widget.enableLiveStream) _cachedHeatmap = hm;
            if (mounted) {
              setState(() {
                _heatmap = hm;
                _dayBars = hm.bars;
              });
            }
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchModelUsage(period: _range.apiPeriod)
          .then((items) {
            if (widget.enableLiveStream) _cachedModelUsage = items;
            if (mounted) setState(() => _modelUsage = items);
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchCosts(period: _range.apiPeriod)
          .then((costs) {
            if (widget.enableLiveStream) _cachedCosts = costs;
            if (mounted) setState(() => _costs = costs);
          })
          .catchError((_) {}),
    );

    unawaited(
      _service
          .fetchApplicationUsage(period: _range.apiPeriod)
          .then((items) {
            if (widget.enableLiveStream) _cachedAppUsage = items;
            if (mounted) setState(() => _appUsage = items);
          })
          .catchError((_) {}),
    );

    if (_tab == _MonitorTab.models || _routesLoaded) {
      unawaited(_loadModelTabExtras());
    }
    if (_tab == _MonitorTab.heatmap) {
      _healthLoaded = false;
      unawaited(_loadHealthDetails());
    }
    if (_tab == _MonitorTab.reservations) {
      _reservationsLoaded = false;
      unawaited(_loadReservations());
    }
  }

  Future<void> _switchRange(_RangeMode next) async {
    if (_range == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _range = next;
      _selectedBarIndex = null;
    });
    if (next == _RangeMode.recent60m) {
      unawaited(_loadRecent60mGpu());
    }
    final period = next.apiPeriod;
    // 切换时间周期时联动刷新成本核算、模型用量及路由/专精维度
    unawaited(
      _service
          .fetchCosts(period: period)
          .then((costs) {
            if (widget.enableLiveStream) _cachedCosts = costs;
            if (mounted) setState(() => _costs = costs);
          })
          .catchError((_) {}),
    );
    unawaited(
      _service
          .fetchModelUsage(period: period)
          .then((items) {
            if (widget.enableLiveStream) _cachedModelUsage = items;
            if (mounted) setState(() => _modelUsage = items);
          })
          .catchError((_) {}),
    );
    unawaited(_loadApplicationUsage(period: period));
    if (_tab == _MonitorTab.models) {
      unawaited(_loadModelTabExtras());
    }
    if (next == _RangeMode.month && _monthBars.isEmpty) {
      final bars = await _service
          .fetchHistoryBars(period: 'month', days: 30)
          .catchError((_) => const <ComputeSparkBar>[]);
      if (widget.enableLiveStream && bars.isNotEmpty) _cachedMonthBars = bars;
      if (mounted) setState(() => _monthBars = bars);
    } else if (next == _RangeMode.year && _yearBars.isEmpty) {
      final bars = await _service
          .fetchHistoryBars(period: 'year', days: 365)
          .catchError((_) => const <ComputeSparkBar>[]);
      if (widget.enableLiveStream && bars.isNotEmpty) _cachedYearBars = bars;
      if (mounted) setState(() => _yearBars = bars);
    } else if (next == _RangeMode.all && _allBars.isEmpty) {
      final bars = await _service
          .fetchHistoryBars(period: 'all', days: 3650)
          .catchError((_) => const <ComputeSparkBar>[]);
      if (widget.enableLiveStream && bars.isNotEmpty) _cachedAllBars = bars;
      if (mounted) setState(() => _allBars = bars);
    }
  }

  Future<void> _loadRecent60mGpu() async {
    try {
      final bars = await _service.fetchHistoryBars(period: '60m');
      if (mounted && _range == _RangeMode.recent60m) {
        setState(() => _recent60mBars = bars);
      }
    } catch (_) {
      if (mounted && _range == _RangeMode.recent60m) {
        setState(() => _recent60mBars = const []);
      }
    }
  }

  List<ComputeSparkBar> get _activeBars {
    return switch (_range) {
      _RangeMode.recent60m => _recent60mBars,
      _RangeMode.today => _dayBars,
      _RangeMode.month => _monthBars,
      _RangeMode.year => _yearBars,
      _RangeMode.all => _allBars,
    };
  }

  ComputeProductionBucket get _activeBucket {
    final rt = _realtime;
    if (rt == null) return const ComputeProductionBucket();
    return switch (_range) {
      _RangeMode.recent60m => rt.rolling60m,
      _RangeMode.today => rt.hasProductionToday ? rt.today : rt.rolling60m,
      _RangeMode.month => rt.hasProductionMonth ? rt.month : rt.rolling60m,
      _RangeMode.year =>
        rt.hasProductionYear
            ? rt.year
            : (rt.hasProductionMonth ? rt.month : rt.rolling60m),
      _RangeMode.all =>
        rt.hasProductionAll
            ? rt.all
            : (rt.hasProductionYear
                  ? rt.year
                  : (rt.hasProductionMonth ? rt.month : rt.rolling60m)),
    };
  }

  String get _rangeBadgeLabel {
    return switch (_range) {
      _RangeMode.recent60m => '近60分',
      _RangeMode.today => '今日',
      _RangeMode.month => '本月',
      _RangeMode.year => '本年',
      _RangeMode.all => '累计',
    };
  }

  String get _rangeFullLabel {
    return switch (_range) {
      _RangeMode.recent60m => '近60分',
      _RangeMode.today => '今日累计',
      _RangeMode.month => '本月累计',
      _RangeMode.year => '本年累计',
      _RangeMode.all => '上线累计',
    };
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = isDark ? const Color(0xFF0F0F13) : const Color(0xFFF5F5F7);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 860;

    final topDivider = isDark
        ? const Color(0xFF23232C)
        : const Color(0xFFE7E7EE);

    return Scaffold(
      backgroundColor: canvasBg,
      body: SafeArea(
        child: Column(
          children: [
            // 顶部固定区：标题栏 + 5 大板块切换 + 全局日期周期筛选（跨板块常驻联动）
            Container(
              decoration: BoxDecoration(
                color: canvasBg,
                border: Border(bottom: BorderSide(color: topDivider)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isWide ? 980 : 600),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 24 : 14,
                      isWide ? 14 : 10,
                      isWide ? 24 : 14,
                      10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(context, isDark),
                        const SizedBox(height: 10),
                        if (isWide)
                          Row(
                            children: [
                              Expanded(child: _buildTabBar(context, isDark)),
                              const SizedBox(width: 12),
                              _RangeSegmentedPill(
                                value: _range,
                                isDark: isDark,
                                onChanged: _switchRange,
                              ),
                            ],
                          )
                        else ...[
                          _buildTabBar(context, isDark),
                          const SizedBox(height: 8),
                          _RangeSegmentedPill(
                            value: _range,
                            isDark: isDark,
                            expand: true,
                            onChanged: _switchRange,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 可滚动内容区
            Expanded(
              child: RefreshIndicator(
                color: const Color(0xFFFF8A00),
                onRefresh: _loadInitial,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isWide ? 980 : 600,
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isWide ? 24 : 14,
                              12,
                              isWide ? 24 : 14,
                              28,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_loading && _realtime == null)
                                  _buildLoadingSkeleton(isDark)
                                else if (_error != null && _realtime == null)
                                  _buildErrorCard(context, isDark)
                                else
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 320),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      final slide = Tween<Offset>(
                                        begin: const Offset(0, 0.025),
                                        end: Offset.zero,
                                      ).animate(animation);
                                      final scale = Tween<double>(
                                        begin: 0.985,
                                        end: 1.0,
                                      ).animate(animation);
                                      return FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                          position: slide,
                                          child: ScaleTransition(
                                            scale: scale,
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey(_tab),
                                      child: _buildTabBody(
                                        context,
                                        isDark,
                                        isWide,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    final rt = _realtime;
    final online = rt?.onlineNodes ?? 0;
    final total = rt?.totalNodes ?? 4;
    final allUp = rt != null && online == total && rt.newApiOk;
    final statusColor = rt == null
        ? const Color(0xFF9CA3AF)
        : allUp
        ? const Color(0xFF10B981)
        : const Color(0xFFF59E0B);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.only(right: 10, top: 2),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E24) : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark
                    ? const Color(0xFF2D2D35)
                    : const Color(0xFFEAEAEF),
              ),
            ),
            child: Icon(Icons.arrow_back_ios_new_rounded, size: 15, color: ink),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFFFB020), Color(0xFFFF6B00)],
                      ),
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFFFF8A00,
                          ).withValues(alpha: 0.30),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '算力监控',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: ink,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFFFF8A00,
                              ).withValues(alpha: isDark ? 0.18 : 0.10),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Color(0xFFEA580C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '集群实时监测 · 看谁最热',
                style: TextStyle(
                  fontSize: 12.5,
                  color: muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: '手动刷新全部数据',
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _manualRefreshing ? null : _handleManualRefresh,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1C1C22) : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF2D2D35)
                      : const Color(0xFFEAEAEF),
                ),
                boxShadow: isDark
                    ? null
                    : const [
                        BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
              ),
              child: AnimatedRotation(
                turns: _refreshTurns,
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.refresh_rounded,
                  size: 16,
                  color: _manualRefreshing ? const Color(0xFFFF8A00) : muted,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Tooltip(
          message: '指标与评分口径说明',
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              HapticFeedback.lightImpact();
              _openMethodologyModal(context, isDark);
            },
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1C1C22) : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF2D2D35)
                      : const Color(0xFFEAEAEF),
                ),
                boxShadow: isDark
                    ? null
                    : const [
                        BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
              ),
              child: Icon(Icons.help_outline_rounded, size: 16, color: muted),
            ),
          ),
        ),
        const SizedBox(width: 6),
        // Live breathing status pill with subtle luminous border
        Tooltip(
          message: _wsConnected ? 'WebSocket 秒级实时推送中' : 'HTTP 5 秒自动轮询中',
          child: AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (_, child) {
              final t = Curves.easeInOut.transform(_pulseCtrl.value);
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1C1C22) : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Color.lerp(
                      isDark
                          ? const Color(0xFF2D2D35)
                          : const Color(0xFFEAEAEF),
                      statusColor.withValues(alpha: 0.55),
                      0.25 + 0.55 * t,
                    )!,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: statusColor.withValues(
                        alpha: (isDark ? 0.14 : 0.10) + 0.10 * t,
                      ),
                      blurRadius: 8 + 6 * t,
                      spreadRadius: t * 0.6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BreathingDot(controller: _pulseCtrl, color: statusColor),
                const SizedBox(width: 6),
                Text(
                  rt == null ? '连接中' : '$online/$total 已接入',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar(BuildContext context, bool isDark) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: _MonitorTab.values
            .map((t) {
              final selected = _tab == t;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    if (_tab == t) return;
                    HapticFeedback.selectionClick();
                    setState(() => _tab = t);
                    if (t == _MonitorTab.products && _appUsage.isEmpty) {
                      unawaited(
                        _loadApplicationUsage(period: _range.apiPeriod),
                      );
                    } else if (t == _MonitorTab.models) {
                      unawaited(_loadModelTabExtras());
                    } else if (t == _MonitorTab.heatmap && !_healthLoaded) {
                      unawaited(_loadHealthDetails());
                    } else if (t == _MonitorTab.reservations &&
                        !_reservationsLoaded) {
                      unawaited(_loadReservations());
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7.5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? (isDark
                                ? const Color(0xFFF5F5F7)
                                : const Color(0xFF18181B))
                          : (isDark
                                ? const Color(0xFF1E1E24)
                                : const Color(0xFFEBEBF0)),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color:
                                    (isDark
                                            ? const Color(0xFFFFB020)
                                            : const Color(0xFF18181B))
                                        .withValues(
                                          alpha: isDark ? 0.22 : 0.16,
                                        ),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      t.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: selected
                            ? (isDark ? const Color(0xFF18181B) : Colors.white)
                            : (isDark
                                  ? const Color(0xFFA1A1AA)
                                  : const Color(0xFF52525B)),
                      ),
                    ),
                  ),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }

  Widget _buildTabBody(BuildContext context, bool isDark, bool isWide) {
    return switch (_tab) {
      _MonitorTab.overview => _buildOverviewContent(context, isDark, isWide),
      _MonitorTab.products => _buildProductsTabContent(context, isDark, isWide),
      _MonitorTab.nodes => _buildNodesTabContent(context, isDark, isWide),
      _MonitorTab.models => _buildModelsTabContent(context, isDark),
      _MonitorTab.heatmap => _buildHeatmapTabContent(context, isDark),
      _MonitorTab.reservations => _buildReservationsTabContent(context, isDark),
    };
  }

  /// 一·二、产品算力：产品消耗总览 + Top 3 热门产品 + 全量产品排行（点击下钻趋势与模型占比）
  Widget _buildProductsTabContent(
    BuildContext context,
    bool isDark,
    bool isWide,
  ) {
    final cardBg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B35) : const Color(0xFFEBEBF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final items = _appUsage;
    final totalTokens = items.fold<int>(0, (s, e) => s + e.totalTokens);
    final totalInput = items.fold<int>(0, (s, e) => s + e.inputTokens);
    final totalCalls = items.fold<int>(0, (s, e) => s + e.records);
    final totalCny = items.fold<double>(0, (s, e) => s + e.estimatedCny);
    final maxTok = items.isEmpty ? 1 : math.max(1, items.first.totalTokens);
    final top1Share = items.isNotEmpty && totalTokens > 0
        ? (items.first.totalTokens * 100 / totalTokens)
        : 0.0;
    final inPct = totalTokens > 0
        ? (totalInput * 100 / totalTokens).round()
        : 0;
    final outPct = totalTokens > 0 ? (100 - inPct) : 0;

    final cnyText = totalCny > 0 && totalCny < 0.1
        ? '¥${totalCny.toStringAsFixed(4)}'
        : '¥${totalCny.toStringAsFixed(2)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部产品算力汇总卡
        AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, child) {
            final t = Curves.easeInOut.transform(_pulseCtrl.value);
            return Container(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Color.lerp(
                    border,
                    const Color(
                      0xFFFF8A00,
                    ).withValues(alpha: isDark ? 0.34 : 0.26),
                    0.25 + 0.45 * t,
                  )!,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(
                      0xFFFF8A00,
                    ).withValues(alpha: (isDark ? 0.06 : 0.04) + 0.04 * t),
                    blurRadius: 18 + 6 * t,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: child,
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _BreathingDot(
                    controller: _pulseCtrl,
                    color: const Color(0xFFFF8A00),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '产品算力总览 · $_rangeFullLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(
                        0xFFFF8A00,
                      ).withValues(alpha: isDark ? 0.16 : 0.09),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${items.length} 个产品',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFEA580C),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (isWide)
                Row(
                  children: [
                    Expanded(
                      child: _productKpiCell(
                        label: '总 Token 消耗',
                        value: formatComputeTokens(totalTokens),
                        sub: totalTokens > 0
                            ? '输入 $inPct% · 输出 $outPct%'
                            : '暂无消耗',
                        ink: ink,
                        muted: muted,
                        highlight: true,
                      ),
                    ),
                    Expanded(
                      child: _productKpiCell(
                        label: '累计调用次数',
                        value: '$totalCalls',
                        sub: totalCalls > 0
                            ? '均耗 ${formatComputeTokens((totalTokens / totalCalls).round())}/次'
                            : '当前周期 0 次',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                    Expanded(
                      child: _productKpiCell(
                        label: '头号主力产品',
                        value: items.isNotEmpty
                            ? items.first.displayName
                            : '--',
                        sub: items.isNotEmpty
                            ? '占全部算力 ${top1Share.toStringAsFixed(1)}%'
                            : '待产生调用',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                    Expanded(
                      child: _productKpiCell(
                        label: '云端参考等值',
                        value: cnyText,
                        sub: '按外部 API 单价折算',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                  ],
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: _productKpiCell(
                        label: '总 Token 消耗',
                        value: formatComputeTokens(totalTokens),
                        sub: totalTokens > 0
                            ? '输入 $inPct% · 输出 $outPct%'
                            : '暂无消耗',
                        ink: ink,
                        muted: muted,
                        highlight: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _productKpiCell(
                        label: '累计调用次数',
                        value: '$totalCalls',
                        sub: totalCalls > 0
                            ? '均耗 ${formatComputeTokens((totalTokens / totalCalls).round())}/次'
                            : '当前周期 0 次',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _productKpiCell(
                        label: '头号主力产品',
                        value: items.isNotEmpty
                            ? items.first.displayName
                            : '--',
                        sub: items.isNotEmpty
                            ? '占比 ${top1Share.toStringAsFixed(1)}%'
                            : '待产生调用',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _productKpiCell(
                        label: '云端参考等值',
                        value: cnyText,
                        sub: '按外部单价折算',
                        ink: ink,
                        muted: muted,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_appUsageLoading && items.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 38),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Color(0xFFFF8A00),
                ),
              ),
            ),
          )
        else if (items.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.apps_outage_rounded,
                  size: 32,
                  color: muted.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 10),
                Text(
                  '$_rangeFullLabel暂无产品算力消耗记录',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '可点击顶部「本月」「本年」或「累计」查看历史各产品算力占比',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          )
        else ...[
          // Top 3 热门产品卡片（至少 2 个产品时展示）
          if (items.length >= 2) ...[
            _buildTopProductsRow(context, items, totalTokens, isDark),
            const SizedBox(height: 12),
          ],

          // 全部产品算力排行列表
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
            child: Row(
              children: [
                Text(
                  '全部产品算力排行',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const Spacer(),
                Text(
                  '点击产品下钻趋势与模型分布',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
          ),
          ...List.generate(items.length, (idx) {
            final item = items[idx];
            final sharePct = totalTokens > 0
                ? (item.totalTokens * 100 / totalTokens)
                : 0.0;
            final ringScore = sharePct.round().clamp(1, 100);
            final barFrac = (item.totalTokens / maxTok).clamp(0.04, 1.0);
            final itemCny = item.estimatedCny > 0 && item.estimatedCny < 0.1
                ? '¥${item.estimatedCny.toStringAsFixed(4)}'
                : '¥${item.estimatedCny.toStringAsFixed(2)}';
            final ttftPart = item.ttftP95Ms != null
                ? ' · P95 ${(item.ttftP95Ms! / 1000).toStringAsFixed(1)}s'
                : '';

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  HapticFeedback.lightImpact();
                  _openProductDetailModal(context, item, sharePct, isDark);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: idx == 0
                          ? const Color(
                              0xFFFF8A00,
                            ).withValues(alpha: isDark ? 0.36 : 0.28)
                          : border,
                    ),
                    boxShadow: isDark
                        ? null
                        : const [
                            BoxShadow(
                              color: Color(0x07000000),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                  ),
                  child: Row(
                    children: [
                      _MiniRingBadge(score: ringScore, isDark: isDark),
                      const SizedBox(width: 11),
                      Expanded(
                        flex: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                    ),
                                  ),
                                ),
                                if (item.department.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF262632)
                                          : const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.department,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '调用 ${item.records} · 参考 $itemCny$ttftPart',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: muted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      formatComputeTokens(item.totalTokens),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: ink,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: muted,
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                height: 6,
                                color: isDark
                                    ? const Color(0xFF252530)
                                    : const Color(0xFFF1F1F5),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: barFrac,
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            Color(0xFFFFC14D),
                                            Color(0xFFFF7A00),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
        const SizedBox(height: 6),
        Text(
          '产品归属按令牌绑定统计 · 环形数字为当前周期内该产品 Token 占比(%) · 点击任意产品可查看趋势曲线与模型分布',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10.5,
            color: muted.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }

  Widget _productKpiCell({
    required String label,
    required String value,
    required String sub,
    required Color ink,
    required Color muted,
    bool highlight = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: highlight ? const Color(0xFFEA580C) : ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            color: muted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildTopProductsRow(
    BuildContext context,
    List<ComputeApplicationUsageItem> items,
    int totalTokens,
    bool isDark,
  ) {
    final top = items.take(3).toList(growable: false);
    final cardBg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B35) : const Color(0xFFEBEBF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Row(
      children: List.generate(top.length, (i) {
        final item = top[i];
        final isFirst = i == 0;
        final sharePct = totalTokens > 0
            ? (item.totalTokens * 100 / totalTokens)
            : 0.0;
        final ringScore = sharePct.round().clamp(1, 100);

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < top.length - 1 ? 8 : 0),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                HapticFeedback.lightImpact();
                _openProductDetailModal(context, item, sharePct, isDark);
              },
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, child) {
                  final t = Curves.easeInOut.transform(_pulseCtrl.value);
                  return Container(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                    decoration: BoxDecoration(
                      color: isFirst
                          ? (isDark
                                ? const Color(0xFF221D18)
                                : const Color(0xFFFFFBF4))
                          : cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isFirst
                            ? Color.lerp(
                                const Color(
                                  0xFFFFB020,
                                ).withValues(alpha: isDark ? 0.35 : 0.40),
                                const Color(
                                  0xFFFF7A00,
                                ).withValues(alpha: isDark ? 0.72 : 0.68),
                                t,
                              )!
                            : border,
                        width: isFirst ? 1.2 : 1,
                      ),
                      boxShadow: isFirst
                          ? [
                              BoxShadow(
                                color: const Color(0xFFFF8A00).withValues(
                                  alpha: (isDark ? 0.12 : 0.08) + 0.07 * t,
                                ),
                                blurRadius: 14 + 6 * t,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : (isDark
                                ? null
                                : const [
                                    BoxShadow(
                                      color: Color(0x07000000),
                                      blurRadius: 10,
                                      offset: Offset(0, 3),
                                    ),
                                  ]),
                    ),
                    child: child,
                  );
                },
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isFirst
                                ? const Color(0xFFFFE4A8)
                                : (isDark
                                      ? const Color(0xFF282834)
                                      : const Color(0xFFF1F1F5)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isFirst ? const Color(0xFFB45309) : muted,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: muted,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _ThermalRing(
                      score: ringScore,
                      size: 56,
                      strokeWidth: 5.5,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${formatComputeTokens(item.totalTokens)} · ${item.records}次',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  void _openProductDetailModal(
    BuildContext context,
    ComputeApplicationUsageItem item,
    double sharePct,
    bool isDark,
  ) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
              child: _ProductDetailModalContent(
                service: _service,
                item: item,
                sharePct: sharePct,
                period: _range.apiPeriod,
                periodLabel: _rangeFullLabel,
                isDark: isDark,
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 6 * animation.value,
            sigmaY: 6 * animation.value,
          ),
          child: FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// 一、综合算力（主看板）：总览 + 算力成本核算（置顶）+ 三池热力环 + 模型明细 + 峰谷电价
  Widget _buildOverviewContent(BuildContext context, bool isDark, bool isWide) {
    final rt = _realtime!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeroCard(context, rt, isDark),
        const SizedBox(height: 10),
        _buildCostSummaryCard(context, isDark, isWide: isWide),
        const SizedBox(height: 10),
        _buildTickerBar(context, rt, isDark),
        const SizedBox(height: 10),
        _buildTopPoolsRow(context, rt, isDark),
        const SizedBox(height: 10),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: _buildRankedModelsSection(context, isDark, maxItems: 6),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 5,
                child: _buildNodesCompactSection(context, rt, isDark),
              ),
            ],
          )
        else ...[
          _buildRankedModelsSection(context, isDark, maxItems: 6),
          const SizedBox(height: 10),
          _buildNodesCompactSection(context, rt, isDark),
        ],
        if (_pricing.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildPricingCard(context, isDark),
        ],
        if (rt.alerts.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildDashedAlertCard(context, rt, isDark),
        ],
        const SizedBox(height: 14),
        _buildFootnote(isDark),
      ],
    );
  }

  /// 二、四机节点（DGX 1–4 实时详卡，点击任意节点打开 GPU + 温度 15 分钟双曲线与网卡下钻弹窗）
  Widget _buildNodesTabContent(BuildContext context, bool isDark, bool isWide) {
    final rt = _realtime!;
    final nodes = rt.nodes;
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    String nodeRole(int id) {
      return switch (id) {
        1 => '旗舰主节点 · DeepSeek 联合推理',
        2 => '旗舰从节点 · DeepSeek 联合推理',
        3 => '通用快答节点 · 千问4 高并发',
        4 => '专精多模态节点 · 视觉/生图/语音/向量',
        _ => '算力节点',
      };
    }

    Widget buildRichNodeCard(ComputeNodeSnapshot n) {
      final upLinks = n.links.where((l) => l.up).length;
      final onlineProbes = n.probes.values.where((ok) => ok).length;
      return InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          HapticFeedback.lightImpact();
          _openNodeDrilldown(context, n);
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: _cardDeco(cardBg, border, isDark, radius: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _ThermalRing(
                    score: n.thermalScore,
                    size: 50,
                    strokeWidth: 4.5,
                    isStale: n.stale,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'DGX ${n.id} 号机',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: ink,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    (n.stale
                                            ? const Color(0xFFEF4444)
                                            : const Color(0xFF10B981))
                                        .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                n.stale ? '离线/过期' : '在线',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: n.stale
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF059669),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          nodeRole(n.id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _nodeMiniMetric(
                      'GPU',
                      '${n.gpuPct.toStringAsFixed(0)}%',
                      ink,
                      muted,
                    ),
                  ),
                  Expanded(
                    child: _nodeMiniMetric(
                      '内存',
                      '${n.memUsedPct.toStringAsFixed(0)}%',
                      ink,
                      muted,
                    ),
                  ),
                  Expanded(
                    child: _nodeMiniMetric(
                      '温度',
                      '${n.tempC.toStringAsFixed(0)}°C',
                      ink,
                      muted,
                    ),
                  ),
                  Expanded(
                    child: _nodeMiniMetric(
                      '功耗',
                      '${n.watts.toStringAsFixed(0)}W',
                      ink,
                      muted,
                    ),
                  ),
                  Expanded(
                    child: _nodeMiniMetric(
                      'KV 缓存',
                      '${n.kvCacheUsagePct.toStringAsFixed(0)}%',
                      ink,
                      muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: _AmberProgressBar(
                      width: double.infinity,
                      fraction: (n.memUsedPct / 100).clamp(0.04, 1.0),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 6,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        '磁盘 ${n.diskUsedPct.toStringAsFixed(0)}%${n.links.isNotEmpty ? ' · 网卡 $upLinks/${n.links.length}' : ''}${n.probes.isNotEmpty ? ' · 探活 $onlineProbes/${n.probes.length}' : ''}',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isWide && nodes.length >= 2)
          Column(
            children: [
              for (var i = 0; i < nodes.length; i += 2) ...[
                if (i > 0) const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: buildRichNodeCard(nodes[i])),
                    const SizedBox(width: 10),
                    Expanded(
                      child: i + 1 < nodes.length
                          ? buildRichNodeCard(nodes[i + 1])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
            ],
          )
        else
          for (var i = 0; i < nodes.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            buildRichNodeCard(nodes[i]),
          ],
        const SizedBox(height: 10),
        _buildDashedAlertCard(context, rt, isDark),
        const SizedBox(height: 14),
        _buildFootnote(isDark),
      ],
    );
  }

  Widget _nodeMiniMetric(String label, String value, Color ink, Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// 三、模型用量：全量模型探活 + 网关智能分流 + 按实际路由归属 + 专精模型交付 + 全量中文模型消耗明细
  Widget _buildModelsTabContent(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_modelProbes.isNotEmpty) ...[
          _buildModelProbesCard(context, isDark),
          const SizedBox(height: 10),
        ],
        _buildRoutesCard(context, isDark),
        if (_routeAttribution.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildRouteAttributionCard(context, isDark),
        ],
        if (_specialists.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildSpecialistsCard(context, isDark),
        ],
        const SizedBox(height: 10),
        _buildRankedModelsSection(context, isDark, maxItems: 20),
        const SizedBox(height: 14),
        _buildFootnote(isDark),
      ],
    );
  }

  Widget _buildRouteAttributionCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);
    final maxTok = _routeAttribution.fold<int>(
      1,
      (m, e) => math.max(m, e.totalTokens),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.call_split_rounded,
                size: 16,
                color: Color(0xFF2563EB),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '总入口实际路由归属（$_rangeBadgeLabel）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in _routeAttribution.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.actualModel.isNotEmpty
                              ? '${computeModelNameCn(item.modelName)} → ${computeModelNameCn(item.actualModel)}'
                              : computeModelNameCn(item.modelName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item.records} 次${item.ttftP95Ms != null ? ' · P95 ${(item.ttftP95Ms! / 1000).toStringAsFixed(1)}s' : ''}${item.referenceCny != null ? ' · 参考 ¥${item.referenceCny!.toStringAsFixed(2)}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        formatComputeTokens(item.totalTokens),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      _AmberProgressBar(
                        width: 68,
                        fraction: item.totalTokens / maxTok,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSpecialistsCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_fix_high_rounded,
                size: 16,
                color: Color(0xFF9333EA),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '专精模型交付明细（视觉 / 向量 / 语音 / 生图）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _specialists
                .map((s) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF23232C)
                          : const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.displayName,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${s.requests} 次请求 · ${formatComputeTokens(s.totalTokens)} tok${s.deliveredImages != null && s.deliveredImages! > 0 ? ' · ${s.deliveredImages} 图' : ''}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildModelProbesCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);
    final onlineCount = _modelProbes.where((p) => p.online).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.radar_rounded,
                size: 16,
                color: Color(0xFF10B981),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '模型服务实时探活',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              Text(
                '$onlineCount/${_modelProbes.length} 在线',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: onlineCount == _modelProbes.length
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: _modelProbes
                .map((p) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF23232C)
                          : const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.online
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          p.displayName,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: p.online ? ink : muted,
                          ),
                        ),
                      ],
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildRoutesCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    if (_routesLoading && _routes.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: _cardDeco(cardBg, border, isDark, radius: 18),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFFFF8A00),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '正在加载近 60 分钟网关分流…',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ],
        ),
      );
    }

    if (_routes.isEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: _cardDeco(cardBg, border, isDark, radius: 18),
        child: Row(
          children: [
            Icon(Icons.alt_route_rounded, size: 18, color: muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '网关智能分流（近 60 分钟）',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '当前窗口暂无分流事件，有请求进入总入口后实时展示路由占比与延迟',
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final maxEvents = _routes.fold<int>(1, (m, r) => math.max(m, r.events));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.alt_route_rounded,
                size: 16,
                color: Color(0xFFEA580C),
              ),
              const SizedBox(width: 6),
              Text(
                '网关智能分流（近 60 分钟）',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final r in _routes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  _MiniRingBadge(
                    score: ((r.events / maxEvents) * 100).round(),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          computeRouteReasonCn(r.reason),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${computeModelNameCn(r.model)} · P95 ${r.elapsedP95Sec.toStringAsFixed(1)}s${r.httpErrors > 0 ? ' · 异常 ${r.httpErrors}' : ''}',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${r.events} 次',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      _AmberProgressBar(
                        width: 72,
                        fraction: r.events / maxEvents,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 四、24h 热力：四机 24h 热力分布 + 节点用电功耗 + 并发容量标定 + 数据质量与告警
  Widget _buildHeatmapTabContent(BuildContext context, bool isDark) {
    final rt = _realtime!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_heatmap.rows.isNotEmpty) ...[
          _buildHeatmapMatrixCard(context, isDark),
          const SizedBox(height: 10),
        ],
        if (_costs.nodes.isNotEmpty) ...[
          _buildNodePowerCard(context, isDark),
          const SizedBox(height: 10),
        ],
        if (_capacity.slots.isNotEmpty) ...[
          _buildCapacityCard(context, isDark),
          const SizedBox(height: 10),
        ],
        _buildDataQualityCard(context, isDark),
        const SizedBox(height: 10),
        _buildDashedAlertCard(context, rt, isDark),
        if (_alertHistory.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildAlertHistoryCard(context, isDark),
        ],
        const SizedBox(height: 14),
        _buildFootnote(isDark),
      ],
    );
  }

  /// 五、算力预约：今日三池算力 15 分钟切片排程（对接 /reservations/available + /capacity）
  Widget _buildReservationsTabContent(BuildContext context, bool isDark) {
    final rt = _realtime!;
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final res = _reservations;
    final pools = res.pools.isNotEmpty
        ? res.pools
        : rt.pools
              .map(
                (p) => ComputeReservationPool(
                  poolId: p.poolId,
                  nodeIds: p.nodeIds,
                  active: p.active,
                  waiting: p.waiting,
                  outputTps: p.outputTps,
                ),
              )
              .toList(growable: false);

    final now = DateTime.now();
    final currentSlotIndex = now.hour * 4 + (now.minute ~/ 15); // 0..95
    final startHour = _reservationHalfDay == 0 ? 0 : 12;

    int? calibratedSlotsForPool(String poolId) {
      return switch (poolId.toLowerCase()) {
        'flagship' => _capacity.slots['deepseek-v4-flash'],
        'general' => _capacity.slots['qwen4-35b-a3b'],
        _ => null,
      };
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BreathingGlowCard(
          controller: _pulseCtrl,
          backgroundColor: cardBg,
          baseBorderColor: border,
          glowColor: res.enabled
              ? const Color(0xFF10B981)
              : const Color(0xFFF59E0B),
          radius: 18,
          isDark: isDark,
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color:
                      (res.enabled
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  res.enabled
                      ? Icons.event_available_rounded
                      : Icons.schedule_rounded,
                  size: 19,
                  color: res.enabled
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      res.enabled ? '算力预约排程已开放' : '今日三池 15 分钟切片排程（预览）',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      res.reasonCn,
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
          decoration: _cardDeco(cardBg, border, isDark, radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '15 分钟切片排程 · ${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF25252E)
                          : const Color(0xFFF2F2F6),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final half in const [(0, '上午'), (1, '下午')])
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _reservationHalfDay = half.$1);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _reservationHalfDay == half.$1
                                    ? (isDark
                                          ? const Color(0xFFF5F5F7)
                                          : const Color(0xFF18181B))
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                half.$2,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: _reservationHalfDay == half.$1
                                      ? (isDark
                                            ? const Color(0xFF18181B)
                                            : Colors.white)
                                      : muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final pool in pools) ...[
                Builder(
                  builder: (_) {
                    final slotsCap = calibratedSlotsForPool(pool.poolId);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              computePoolNameCn(pool.poolId),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: ink,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                computePoolSubtitleCn(
                                  pool.poolId,
                                  pool.nodeIds,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  '活跃 ${pool.active ?? 0} · 排队 ${pool.waiting ?? 0}${slotsCap != null ? ' · $slotsCap 槽' : ''}',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            for (var s = 0; s < 48; s++)
                              Expanded(
                                child: Builder(
                                  builder: (_) {
                                    final globalSlot = startHour * 4 + s;
                                    final isPast =
                                        globalSlot < currentSlotIndex;
                                    final isCurrent =
                                        globalSlot == currentSlotIndex;
                                    final isHourEdge = s > 0 && s % 4 == 0;
                                    Color col;
                                    if (isCurrent) {
                                      col = const Color(0xFFFF6B00);
                                    } else if (isPast) {
                                      col = isDark
                                          ? const Color(0xFF282832)
                                          : const Color(0xFFE8E8EE);
                                    } else {
                                      col = res.enabled
                                          ? const Color(
                                              0xFF10B981,
                                            ).withValues(alpha: 0.38)
                                          : (isDark
                                                ? const Color(0xFF3A3224)
                                                : const Color(0xFFFFEDD5));
                                    }
                                    return Container(
                                      height: 18,
                                      margin: EdgeInsets.only(
                                        left: isHourEdge ? 2.2 : 0.5,
                                        right: 0.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: col,
                                        borderRadius: BorderRadius.circular(2),
                                        boxShadow: isCurrent
                                            ? [
                                                BoxShadow(
                                                  color: const Color(
                                                    0xFFFF6B00,
                                                  ).withValues(alpha: 0.45),
                                                  blurRadius: 5,
                                                ),
                                              ]
                                            : null,
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                        if (pool.engineNames.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: pool.engineNames
                                .map(
                                  (e) => Text(
                                    '· ${computeModelNameCn(e)}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: muted,
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ],
                        const SizedBox(height: 12),
                      ],
                    );
                  },
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var h = startHour; h <= startHour + 12; h += 3)
                    Text(
                      '${h.toString().padLeft(2, '0')}h',
                      style: TextStyle(
                        fontSize: 10,
                        color: muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _slotLegendDot(
                    isDark ? const Color(0xFF282832) : const Color(0xFFE8E8EE),
                    '已过去',
                    muted,
                  ),
                  const SizedBox(width: 12),
                  _slotLegendDot(const Color(0xFFFF6B00), '当前切片', muted),
                  const SizedBox(width: 12),
                  _slotLegendDot(
                    res.enabled
                        ? const Color(0xFF10B981).withValues(alpha: 0.45)
                        : (isDark
                              ? const Color(0xFF3A3224)
                              : const Color(0xFFFFEDD5)),
                    res.enabled ? '可预约' : '待开放',
                    muted,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_capacity.slots.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildCapacityCard(context, isDark),
        ],
        const SizedBox(height: 14),
        _buildFootnote(isDark),
      ],
    );
  }

  Widget _slotLegendDot(Color color, String label, Color muted) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 10.5, color: muted)),
      ],
    );
  }

  Widget _buildHeatmapMatrixCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    Color cellColor(ComputeHeatmapCell c) {
      if (c.coveragePct <= 0) {
        return isDark ? const Color(0xFF24242C) : const Color(0xFFF1F1F5);
      }
      final v = math.max(c.gpu, c.peak * 0.45).clamp(0.0, 100.0);
      if (v < 5) {
        return isDark ? const Color(0xFF2A2622) : const Color(0xFFFFF3E0);
      }
      if (v < 25) return const Color(0xFFFED7AA);
      if (v < 55) return const Color(0xFFFB923C);
      if (v < 80) return const Color(0xFFF97316);
      return const Color(0xFFEA580C);
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.grid_on_rounded,
                size: 16,
                color: Color(0xFFEA580C),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '24h 算力热力图${_heatmap.day.isNotEmpty ? ' · ${_heatmap.day}' : ''}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              Text('低', style: TextStyle(fontSize: 10, color: muted)),
              const SizedBox(width: 4),
              for (final col in const [
                Color(0xFFFFF3E0),
                Color(0xFFFED7AA),
                Color(0xFFFB923C),
                Color(0xFFEA580C),
              ])
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 2.5),
                  decoration: BoxDecoration(
                    color: col,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              const SizedBox(width: 2),
              Text('高', style: TextStyle(fontSize: 10, color: muted)),
            ],
          ),
          const SizedBox(height: 10),
          for (final row in _heatmap.rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${row.node}号机',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        for (var h = 0; h < 24; h++)
                          Expanded(
                            child: Builder(
                              builder: (_) {
                                final match = row.hours
                                    .where((c) => c.hour == h)
                                    .toList();
                                final cell = match.isNotEmpty
                                    ? match.first
                                    : ComputeHeatmapCell(
                                        node: row.node,
                                        hour: h,
                                      );
                                final selected =
                                    _selectedHeatCell?.node == cell.node &&
                                    _selectedHeatCell?.hour == cell.hour;
                                return GestureDetector(
                                  onTap: () => setState(() {
                                    _selectedHeatCell = selected ? null : cell;
                                  }),
                                  child: Container(
                                    height: 16,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cellColor(cell),
                                      borderRadius: BorderRadius.circular(3),
                                      border: selected || cell.isCurrent
                                          ? Border.all(
                                              color: selected
                                                  ? ink
                                                  : const Color(0xFF18181B),
                                              width: selected ? 1.5 : 1.0,
                                            )
                                          : null,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final lbl in const ['00h', '06h', '12h', '18h', '23h'])
                  Text(
                    lbl,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (_selectedHeatCell != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFF8A00).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${_selectedHeatCell!.node}号机 · ${_selectedHeatCell!.hour.toString().padLeft(2, '0')}:00 · GPU 均值 ${_selectedHeatCell!.gpu.toStringAsFixed(1)}% · 峰值 ${_selectedHeatCell!.peak.toStringAsFixed(1)}% · 覆盖率 ${_selectedHeatCell!.coveragePct.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCapacityCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.speed_rounded,
                size: 16,
                color: Color(0xFF2563EB),
              ),
              const SizedBox(width: 6),
              Text(
                '集群并发容量标定',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _capacity.slots.entries
                .map((e) {
                  final sampleCount = _capacity.counts[e.key] ?? 0;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF23232C)
                          : const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          computeModelNameCn(e.key),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${e.value} 并发槽位',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (sampleCount > 0)
                          Text(
                            '基于 $sampleCount 次短批实测',
                            style: TextStyle(fontSize: 10, color: muted),
                          ),
                      ],
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildNodePowerCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.electric_bolt_rounded,
                size: 16,
                color: Color(0xFF10B981),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '节点用电与功耗明细（近 1h）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              Text(
                '合计 ${_costs.observedGpuKwh.toStringAsFixed(3)} kWh',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF059669),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < _costs.nodes.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF23232C)
                          : const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_costs.nodes[i].node}号机',
                          style: TextStyle(fontSize: 10.5, color: muted),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${_costs.nodes[i].avgGpuWatts.toStringAsFixed(1)}W',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: ink,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '覆盖 ${_costs.nodes[i].coveragePct.toStringAsFixed(0)}%',
                            maxLines: 1,
                            style: TextStyle(fontSize: 9.5, color: muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCostSummaryCard(
    BuildContext context,
    bool isDark, {
    bool isWide = false,
  }) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final elec = _costs.totalElectricityCny;
    final depr = _costs.totalDepreciationCny;
    final totalCost = _costs.wholeSystemCostCny;
    final refVal = _costs.referenceValueCny;
    final netSave = _costs.netSavingsCny;
    final hasAny =
        elec >= 0 || depr >= 0 || totalCost != null || netSave != null;
    final periodLabel = switch (_range) {
      _RangeMode.all => '累计',
      _RangeMode.year => '本年',
      _RangeMode.month => '本月',
      _ => '今日',
    };

    String fmtCny(double v, {bool signed = false}) {
      final abs = v.abs();
      final numStr = abs > 0 && abs < 0.1
          ? abs.toStringAsFixed(4)
          : abs.toStringAsFixed(2);
      if (v < 0) return '-¥$numStr';
      if (signed && v > 0) return '+¥$numStr';
      return '¥$numStr';
    }

    Widget tile(String label, String value, bool ready, {Color? accent}) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF23232C) : const Color(0xFFF7F7FA),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 10.5, color: muted),
                ),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: ready ? FontWeight.w800 : FontWeight.w600,
                    color: ready ? (accent ?? ink) : muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final tElec = tile('电费支出', elec >= 0 ? fmtCny(elec) : '待录电价', elec >= 0);
    final tDepr = tile('硬件折旧', depr >= 0 ? fmtCny(depr) : '待录折旧', depr >= 0);
    final tTotal = tile(
      '整机成本',
      totalCost != null ? fmtCny(totalCost) : '待核算',
      totalCost != null,
    );
    final tRef = tile(
      '云端参考产值',
      refVal != null ? fmtCny(refVal) : '待核算',
      refVal != null,
      accent: const Color(0xFF2563EB),
    );
    final tNet = tile(
      '实时净节省',
      netSave != null ? fmtCny(netSave, signed: true) : '待核算',
      netSave != null,
      accent: (netSave ?? 0) >= 0
          ? const Color(0xFF059669)
          : const Color(0xFFD97706),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.payments_outlined,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '算力成本与净节省核算',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(
                          0xFFFF8A00,
                        ).withValues(alpha: isDark ? 0.18 : 0.10),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        periodLabel,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFEA580C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${_costs.observedGpuKwh.toStringAsFixed(2)} kWh',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: '成本与净节省计算说明',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _openCostMethodologyModal(context, isDark);
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF25252E)
                          : const Color(0xFFF3F3F7),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.help_outline_rounded,
                      size: 14,
                      color: muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isWide)
            Row(
              children: [
                tElec,
                const SizedBox(width: 6),
                tDepr,
                const SizedBox(width: 6),
                tTotal,
                const SizedBox(width: 6),
                tRef,
                const SizedBox(width: 6),
                tNet,
              ],
            )
          else ...[
            Row(
              children: [
                tElec,
                const SizedBox(width: 6),
                tDepr,
                const SizedBox(width: 6),
                tTotal,
              ],
            ),
            const SizedBox(height: 6),
            Row(children: [tRef, const SizedBox(width: 6), tNet]),
          ],
          if (!hasAny) ...[
            const SizedBox(height: 7),
            Text(
              '后端录入电价与设备折旧参数后，此处将自动显示实时金额与对比公有云净节省。',
              style: TextStyle(fontSize: 10.5, color: muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPricingCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.price_change_outlined,
                size: 16,
                color: Color(0xFFEA580C),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '模型峰谷计价标准（元 / 百万 tokens）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in _pricing)
            Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF23232C)
                    : const Color(0xFFF7F7FA),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        if (item.version.isNotEmpty)
                          Text(
                            '版本 ${item.version}',
                            style: TextStyle(fontSize: 10, color: muted),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '峰时 ${item.peak.formatLabel()}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFEA580C),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '谷时 ${item.offpeak.formatLabel()}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF059669),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDataQualityCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 16,
                color: Color(0xFF10B981),
              ),
              const SizedBox(width: 6),
              Text(
                '数据采集与链路质量',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _qualityMiniTile(
                  '计量延迟',
                  '${_dataQuality.meterAgeSeconds.toStringAsFixed(1)}s',
                  _dataQuality.meterAgeSeconds < 10,
                  ink,
                  muted,
                ),
              ),
              Expanded(
                child: _qualityMiniTile(
                  '链路已匹配',
                  '${_dataQuality.matchedRecords24h} 条',
                  true,
                  ink,
                  muted,
                ),
              ),
              Expanded(
                child: _qualityMiniTile(
                  '待归属应用',
                  '${_dataQuality.unmappedApplications} 个',
                  _dataQuality.unmappedApplications == 0,
                  ink,
                  muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _qualityMiniTile(
    String label,
    String value,
    bool good,
    Color ink,
    Color muted,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: good ? ink : const Color(0xFFD97706),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildAlertHistoryCard(BuildContext context, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    String shortTime(String iso) {
      if (iso.length >= 19) return iso.substring(11, 19);
      return iso;
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      decoration: _cardDeco(cardBg, border, isDark, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '最近告警记录',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in _alertHistory.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: item.isResolved
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      computeAlertCn(item.code),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: ink),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${shortTime(item.started)}${item.isResolved ? ' · 已恢复' : ' · 持续中'}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: item.isResolved ? muted : const Color(0xFFD97706),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    ComputeRealtimeSnapshot rt,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final bucket = _activeBucket;
    final tokenSplit = splitComputeTokens(bucket.totalTokens);
    final bars = _activeBars;
    final loadPct = rt.avgMemUsedPct.clamp(0.0, 100.0);
    final observedDt =
        DateTime.tryParse(rt.observedAt)?.toLocal() ?? DateTime.now();
    final observedTimeText =
        '${observedDt.hour.toString().padLeft(2, '0')}:${observedDt.minute.toString().padLeft(2, '0')}:${observedDt.second.toString().padLeft(2, '0')}';

    return _BreathingGlowCard(
      controller: _pulseCtrl,
      backgroundColor: cardBg,
      baseBorderColor: border,
      glowColor: const Color(0xFFFF8A00),
      radius: 20,
      isDark: isDark,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top bar: green dot + title | 日/月/年 switcher
          Row(
            children: [
              _BreathingDot(
                controller: _pulseCtrl,
                color: const Color(0xFF10B981),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '集群算力总览',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      observedTimeText,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF059669),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF25252E)
                      : const Color(0xFFF3F3F7),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF32323D)
                        : const Color(0xFFE5E5EC),
                  ),
                ),
                child: Text(
                  _rangeFullLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFFD4D4DC)
                        : const Color(0xFF52525B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Middle row: big tabular number + interactive amber bar chart
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 360;
              final leftStat = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: bucket.totalTokens.toDouble()),
                    duration: const Duration(milliseconds: 550),
                    curve: Curves.easeOutCubic,
                    builder: (_, val, _) {
                      final sp = splitComputeTokens(val.round());
                      return Text(
                        sp.number,
                        style: TextStyle(
                          fontSize: narrow ? 32 : 36,
                          height: 1.05,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.0,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${tokenSplit.unit} · $_rangeFullLabel',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF10B981,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${rt.totalOutputTps.toStringAsFixed(1)} tok/s',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF059669),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '输入 ${formatComputeTokens(bucket.inputTokens)} · 输出 ${formatComputeTokens(bucket.outputTokens)}${bucket.coveragePct != null ? ' · 计价覆盖 ${bucket.coveragePct!.toStringAsFixed(0)}%' : ''}',
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: ink.withValues(alpha: 0.72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '参考等值 ¥${bucket.totalEstimatedCny > 0 && bucket.totalEstimatedCny < 0.1 ? bucket.totalEstimatedCny.toStringAsFixed(4) : bucket.totalEstimatedCny.toStringAsFixed(2)} · ${bucket.records} 次调用',
                    style: TextStyle(
                      fontSize: 11,
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              );

              final Widget rightChart = _range == _RangeMode.recent60m
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        bars.isEmpty
                            ? '等待近 60 分钟数据'
                            : '近 60 分钟 GPU 均载\n${bars.last.value.toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    )
                  : _InteractiveSparkBars(
                      bars: bars,
                      selectedIndex: _selectedBarIndex,
                      isDark: isDark,
                      onSelect: (idx) => setState(
                        () => _selectedBarIndex = _selectedBarIndex == idx
                            ? null
                            : idx,
                      ),
                    );

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    leftStat,
                    const SizedBox(height: 12),
                    SizedBox(height: 68, child: rightChart),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(flex: 5, child: leftStat),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 6,
                    child: SizedBox(height: 76, child: rightChart),
                  ),
                ],
              );
            },
          ),
          // Selected bar tooltip
          if (_selectedBarIndex != null &&
              _selectedBarIndex! < bars.length) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFF8A00).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.insights_rounded,
                    size: 14,
                    color: Color(0xFFEA580C),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${bars[_selectedBarIndex!].label} · GPU 均载 ${bars[_selectedBarIndex!].value.toStringAsFixed(1)}% · ${bars[_selectedBarIndex!].secondary}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: border),
          const SizedBox(height: 12),
          // 4-column metric strip (auto 2x2 on ultra-narrow screens)
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = [
                _HeroMetricItem(
                  value: '${rt.gateway.requestsTotal}',
                  label: '网关请求',
                  sub:
                      '活跃 ${rt.gateway.totalActive} · 排队 ${rt.gateway.totalWaiting}',
                  badgeText: rt.gateway.totalErrors == 0
                      ? '0 异常'
                      : '异常 ${rt.gateway.totalErrors}',
                  badgePositive: rt.gateway.totalErrors == 0,
                ),
                _HeroMetricItem(
                  value: '${rt.totalWatts.toStringAsFixed(0)}W',
                  label: '实时功耗',
                  sub: '${_costs.observedGpuKwh.toStringAsFixed(2)} kWh',
                  badgeText: '最高 ${rt.maxTempC.toStringAsFixed(0)}°C',
                  badgePositive: rt.maxTempC < 75,
                ),
                _HeroMetricItem(
                  value: '${rt.newApiLatencyMs.toStringAsFixed(1)}ms',
                  label: '网关探活',
                  sub: bucket.ttftP95Ms != null
                      ? '首字 ${(bucket.ttftP95Ms! / 1000).toStringAsFixed(1)}s'
                      : '服务正常',
                  badgeText: rt.newApiOk ? '在线' : '异常',
                  badgePositive: rt.newApiOk,
                ),
                _HeroMetricItem(
                  value: '${loadPct.toStringAsFixed(0)}%',
                  label: '内存负载',
                  sub:
                      'GPU ${rt.avgGpuPct.toStringAsFixed(0)}% · ${rt.onlineNodes}/${rt.totalNodes} 机',
                  progressFraction: loadPct / 100.0,
                ),
              ];

              if (constraints.maxWidth < 340) {
                return Wrap(
                  spacing: 10,
                  runSpacing: 12,
                  children: metrics
                      .map(
                        (m) => SizedBox(
                          width: (constraints.maxWidth - 10) / 2,
                          child: _buildHeroMetricTile(m, isDark),
                        ),
                      )
                      .toList(growable: false),
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: _buildHeroMetricTile(metrics[i], isDark)),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeroMetricTile(_HeroMetricItem item, bool isDark) {
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            item.value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: ink.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: 1),
        Text(
          item.sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: muted),
        ),
        const SizedBox(height: 5),
        if (item.progressFraction != null)
          _AmberProgressBar(
            width: double.infinity,
            fraction: item.progressFraction!,
            isDark: isDark,
          )
        else if (item.badgeText != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color:
                  (item.badgePositive
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444))
                      .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              item.badgeText!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: item.badgePositive
                    ? const Color(0xFF059669)
                    : const Color(0xFFDC2626),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTickerBar(
    BuildContext context,
    ComputeRealtimeSnapshot rt,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final activeNodes = rt.nodes.where((n) => !n.stale).toList()
      ..sort((a, b) => b.thermalScore.compareTo(a.thermalScore));
    final hottest = activeNodes.isNotEmpty ? activeNodes.first : null;
    final coolest = activeNodes.length > 1 ? activeNodes.last : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: _cardDeco(cardBg, border, isDark),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const Text('🔥', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF8A00).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '当前最热',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFEA580C),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    hottest == null
                        ? '暂无数据'
                        : '${hottest.id}号机 · ${hottest.thermalScore}分',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: border,
          ),
          Expanded(
            child: Row(
              children: [
                const Text('❄️', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '当前最闲',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    coolest == null
                        ? '暂无数据'
                        : '${coolest.id}号机 · ${coolest.tempC.toStringAsFixed(0)}°C',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopPoolsRow(
    BuildContext context,
    ComputeRealtimeSnapshot rt,
    bool isDark,
  ) {
    final pools = rt.pools.isNotEmpty
        ? rt.pools
        : const [
            ComputePoolSnapshot(poolId: 'flagship', nodeIds: [1, 2]),
            ComputePoolSnapshot(poolId: 'general', nodeIds: [3]),
            ComputePoolSnapshot(poolId: 'specialist', nodeIds: [4]),
          ];
    final sorted = List<ComputePoolSnapshot>.from(
      pools,
    )..sort((a, b) => rt.poolThermalScore(b).compareTo(rt.poolThermalScore(a)));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < sorted.length && i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _buildPoolPodiumCard(
              context,
              rank: i + 1,
              pool: sorted[i],
              rt: rt,
              isDark: isDark,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPoolPodiumCard(
    BuildContext context, {
    required int rank,
    required ComputePoolSnapshot pool,
    required ComputeRealtimeSnapshot rt,
    required bool isDark,
  }) {
    final isTop = rank == 1;
    final score = rt.poolThermalScore(pool);
    final poolNodes = rt.nodes
        .where((n) => pool.nodeIds.contains(n.id))
        .toList(growable: false);
    final anyStale = poolNodes.isEmpty || poolNodes.any((n) => n.stale);
    final avgTemp = poolNodes.isEmpty
        ? 0.0
        : poolNodes.fold(0.0, (s, n) => s + n.tempC) / poolNodes.length;
    final tps =
        pool.outputTps ?? (poolNodes.isEmpty ? 0.0 : poolNodes.first.outputTps);

    final bg = isTop
        ? (isDark ? const Color(0xFF231F16) : const Color(0xFFFFFDF5))
        : (isDark ? const Color(0xFF1A1A20) : Colors.white);
    final border = isTop
        ? (isDark ? const Color(0xFF6B5320) : const Color(0xFFF3D078))
        : (isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0));
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        HapticFeedback.lightImpact();
        if (poolNodes.isNotEmpty) {
          _openNodeDrilldown(context, poolNodes.first, pool: pool);
        }
      },
      child: isTop
          ? _BreathingGlowCard(
              controller: _pulseCtrl,
              backgroundColor: bg,
              baseBorderColor: border,
              glowColor: const Color(0xFFFF9F0A),
              radius: 18,
              isDark: isDark,
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              child: _buildPoolPodiumBody(
                rank: rank,
                isTop: isTop,
                pool: pool,
                score: score,
                anyStale: anyStale,
                avgTemp: avgTemp,
                tps: tps,
                poolNodes: poolNodes,
                ink: ink,
                muted: muted,
                isDark: isDark,
              ),
            )
          : AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              decoration: _cardDeco(bg, border, isDark, radius: 18),
              child: _buildPoolPodiumBody(
                rank: rank,
                isTop: isTop,
                pool: pool,
                score: score,
                anyStale: anyStale,
                avgTemp: avgTemp,
                tps: tps,
                poolNodes: poolNodes,
                ink: ink,
                muted: muted,
                isDark: isDark,
              ),
            ),
    );
  }

  Widget _buildPoolPodiumBody({
    required int rank,
    required bool isTop,
    required ComputePoolSnapshot pool,
    required int score,
    required bool anyStale,
    required double avgTemp,
    required double tps,
    required List<ComputeNodeSnapshot> poolNodes,
    required Color ink,
    required Color muted,
    required bool isDark,
  }) {
    return Column(
      children: [
        Row(
          children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isTop
                    ? const Color(0xFFFDE68A)
                    : (isDark
                          ? const Color(0xFF2A2A34)
                          : const Color(0xFFF1F1F5)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$rank',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: isTop ? const Color(0xFF92400E) : muted,
                ),
              ),
            ),
            const Spacer(),
            Icon(
              Icons.chevron_right_rounded,
              size: 15,
              color: muted.withValues(alpha: 0.7),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _ThermalRing(
          score: score,
          size: 54,
          strokeWidth: 5.5,
          isStale: anyStale,
          isDark: isDark,
        ),
        const SizedBox(height: 8),
        Text(
          computePoolNameCn(pool.poolId),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          anyStale
              ? '数据待同步'
              : '${tps.toStringAsFixed(1)} tps · ${avgTemp.toStringAsFixed(0)}°C',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            color: muted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 7),
        // 4-dot health strip (matching reference)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(4, (idx) {
            final dotColor = anyStale
                ? const Color(0xFF9CA3AF)
                : (score >= 85 && idx == 3)
                ? const Color(0xFFF59E0B)
                : const Color(0xFF10B981);
            return Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildRankedModelsSection(
    BuildContext context,
    bool isDark, {
    required int maxItems,
  }) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    if (_modelUsage.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: _cardDeco(cardBg, border, isDark),
        child: Text(
          '近 24 小时暂无模型调用记录',
          style: TextStyle(fontSize: 12.5, color: muted),
        ),
      );
    }

    final totalTokens = _modelUsage.fold<int>(
      1,
      (sum, item) => sum + item.totalTokens,
    );
    final maxTokens = _modelUsage.fold<int>(
      1,
      (m, item) => math.max(m, item.totalTokens),
    );
    final visible = _modelUsage.take(maxItems).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in visible)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openModelDetailModal(context, item, isDark),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: _cardDeco(cardBg, border, isDark, radius: 16),
              child: Row(
                children: [
                  _MiniRingBadge(
                    score: ((item.totalTokens / totalTokens) * 100)
                        .round()
                        .clamp(1, 100),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '调用 ${item.records} · 参考 ¥${item.estimatedCny.toStringAsFixed(2)}${item.ttftP95Ms != null ? ' · P95 ${(item.ttftP95Ms! / 1000).toStringAsFixed(1)}s' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        formatComputeTokens(item.totalTokens),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 5),
                      _AmberProgressBar(
                        width: 78,
                        fraction: item.totalTokens / maxTokens,
                        isDark: isDark,
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: muted.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildNodesCompactSection(
    BuildContext context,
    ComputeRealtimeSnapshot rt,
    bool isDark,
  ) {
    final cardBg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final node in rt.nodes)
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openNodeDrilldown(context, node),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: _cardDeco(cardBg, border, isDark, radius: 16),
              child: Row(
                children: [
                  _MiniRingBadge(
                    score: node.thermalScore,
                    isStale: node.stale,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${node.id}号算力节点',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    (node.stale
                                            ? const Color(0xFFEF4444)
                                            : const Color(0xFF10B981))
                                        .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                node.stale ? '离线/过期' : '在线',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: node.stale
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF059669),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          node.stale
                              ? '超过 6 秒未收到新采样'
                              : 'GPU ${node.gpuPct.toStringAsFixed(0)}% · 内存 ${node.memUsedPct.toStringAsFixed(0)}% · ${node.tempC.toStringAsFixed(0)}°C · ${node.watts.toStringAsFixed(0)}W',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        node.stale
                            ? '--'
                            : '${node.outputTps.toStringAsFixed(1)} tps',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 5),
                      _AmberProgressBar(
                        width: 64,
                        fraction: node.stale ? 0 : node.thermalScore / 100.0,
                        isDark: isDark,
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: muted.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDashedAlertCard(
    BuildContext context,
    ComputeRealtimeSnapshot rt,
    bool isDark,
  ) {
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);
    final ink = isDark ? const Color(0xFFE4E4E7) : const Color(0xFF3F3F46);
    final hasAlerts = rt.alerts.isNotEmpty;

    return CustomPaint(
      painter: _DashedBorderPainter(
        color: isDark ? const Color(0xFF32323D) : const Color(0xFFD4D4DC),
        radius: 16,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    (hasAlerts
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.12),
              ),
              child: Icon(
                hasAlerts
                    ? Icons.notifications_active_outlined
                    : Icons.verified_outlined,
                size: 18,
                color: hasAlerts
                    ? const Color(0xFFD97706)
                    : const Color(0xFF059669),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasAlerts ? '当前系统提醒（${rt.alerts.length} 项）' : '全部节点状态健康',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (hasAlerts)
                    for (final code in rt.alerts)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '· ${computeAlertCn(code)}',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      )
                  else
                    Text(
                      '4 台节点探活正常，无内存/温度/计量异常告警',
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFootnote(bool isDark) {
    final muted = isDark ? const Color(0xFF71717A) : const Color(0xFF9CA3AF);
    return Text(
      '热力 = 内存 45% · GPU 30% · 吞吐 15% · 温度 10% · 参考等值非实际账单 · 1+2号机吞吐已去重 · 带 > 可下钻',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 11, color: muted),
    );
  }

  Widget _buildLoadingSkeleton(bool isDark) {
    final bg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    return Container(
      height: 240,
      alignment: Alignment.center,
      decoration: _cardDeco(bg, border, isDark),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.6,
              color: Color(0xFFFF8A00),
            ),
          ),
          SizedBox(height: 10),
          Text('正在接入实时算力数据流…', style: TextStyle(fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _buildErrorCard(BuildContext context, bool isDark) {
    final bg = isDark ? const Color(0xFF1A1A20) : Colors.white;
    final border = isDark ? const Color(0xFF2B2B34) : const Color(0xFFECECF0);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: _cardDeco(bg, border, isDark),
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 32,
            color: Color(0xFFEF4444),
          ),
          const SizedBox(height: 8),
          Text(
            '算力监控连接失败：$_error',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF18181B),
            ),
            onPressed: () {
              setState(() {
                _loading = true;
                _error = null;
              });
              _loadInitial();
            },
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('重试连接'),
          ),
        ],
      ),
    );
  }

  void _openNodeDrilldown(
    BuildContext context,
    ComputeNodeSnapshot node, {
    ComputePoolSnapshot? pool,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final content = _NodeDrilldownSheet(
      node: node,
      pool: pool,
      service: _service,
    );
    if (isWide) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭',
        barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.42),
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 640,
                  maxHeight: 690,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: const Color(
                        0xFFFF8A00,
                      ).withValues(alpha: isDark ? 0.32 : 0.24),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(
                          0xFFFF8A00,
                        ).withValues(alpha: isDark ? 0.14 : 0.10),
                        blurRadius: 32,
                        spreadRadius: 2,
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 28,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(23),
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
        transitionBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(
            parent: anim,
            curve: Curves.easeOutBack,
            reverseCurve: Curves.easeInCubic,
          );
          return BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: 6 * anim.value,
              sigmaY: 6 * anim.value,
            ),
            child: FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.93, end: 1.0).animate(curved),
                child: child,
              ),
            ),
          );
        },
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF16161C) : const Color(0xFFF8F8FA),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: const Color(
                  0xFFFF8A00,
                ).withValues(alpha: isDark ? 0.35 : 0.25),
                width: 1.2,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFF8A00).withValues(alpha: 0.12),
                blurRadius: 24,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF3F3F4A)
                        : const Color(0xFFD4D4DC),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(child: content),
              ],
            ),
          ),
        ),
      );
    }
  }

  void _openModelDetailModal(
    BuildContext context,
    ComputeModelUsageItem item,
    bool isDark,
  ) {
    final bg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final surface = isDark ? const Color(0xFF23232D) : const Color(0xFFF7F7FA);
    final border = isDark ? const Color(0xFF2F2F3A) : const Color(0xFFEAEAF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final total = item.totalTokens;
    final inFrac = total > 0 ? (item.inputTokens / total).clamp(0.0, 1.0) : 0.5;
    final avgPerCall = item.records > 0 ? (total / item.records).round() : 0;
    final cnyText = item.estimatedCny > 0 && item.estimatedCny < 0.1
        ? '¥${item.estimatedCny.toStringAsFixed(4)}'
        : '¥${item.estimatedCny.toStringAsFixed(2)}';

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(
                      0xFFFF8A00,
                    ).withValues(alpha: isDark ? 0.34 : 0.25),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(
                        0xFFFF8A00,
                      ).withValues(alpha: isDark ? 0.16 : 0.12),
                      blurRadius: 30,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.20),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 顶部暖金渐变光晕 Banner
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  const Color(0xFF2D2216),
                                  const Color(0xFF1E1A24),
                                ]
                              : [
                                  const Color(0xFFFFF7ED),
                                  const Color(0xFFFFFBF5),
                                ],
                        ),
                        border: Border(bottom: BorderSide(color: border)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFFB020), Color(0xFFFF6B00)],
                              ),
                              borderRadius: BorderRadius.circular(11),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFFFF8A00,
                                  ).withValues(alpha: 0.32),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.modelName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: muted,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF2B2B35)
                                  : const Color(0xFFF0F0F5),
                              minimumSize: const Size(32, 32),
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 总量 Hero 块 + 输入输出双色比例条
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '近 24 小时总消耗',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: muted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          '输入 ${(inFrac * 100).toStringAsFixed(0)}% / 输出 ${((1 - inFrac) * 100).toStringAsFixed(0)}%',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: muted,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${formatComputeTokens(total)} tokens',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.5,
                                    color: ink,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: SizedBox(
                                    height: 7,
                                    child: Row(
                                      children: [
                                        Flexible(
                                          flex: (inFrac * 1000).round().clamp(
                                            1,
                                            999,
                                          ),
                                          child: Container(
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [
                                                  Color(0xFFFFB020),
                                                  Color(0xFFFF7A00),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Flexible(
                                          flex: ((1 - inFrac) * 1000)
                                              .round()
                                              .clamp(1, 999),
                                          child: Container(
                                            color: const Color(0xFF10B981),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFFF8A00),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              '输入 ${formatComputeTokens(item.inputTokens)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: ink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFF10B981),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              '输出 ${formatComputeTokens(item.outputTokens)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: ink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // 2x2 指标瓷砖
                          Row(
                            children: [
                              Expanded(
                                child: _modalStatTile(
                                  '24h 调用',
                                  '${item.records} 次',
                                  surface,
                                  border,
                                  ink,
                                  muted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _modalStatTile(
                                  'P95 首字延迟',
                                  item.ttftP95Ms != null
                                      ? '${(item.ttftP95Ms! / 1000).toStringAsFixed(2)}s'
                                      : '暂无样本',
                                  surface,
                                  border,
                                  ink,
                                  muted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _modalStatTile(
                                  '参考等值成本',
                                  cnyText,
                                  surface,
                                  border,
                                  ink,
                                  muted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _modalStatTile(
                                  '单次平均',
                                  '${formatComputeTokens(avgPerCall)} tok',
                                  surface,
                                  border,
                                  ink,
                                  muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 6 * anim.value,
            sigmaY: 6 * anim.value,
          ),
          child: FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Widget _modalStatTile(
    String label,
    String value,
    Color bg,
    Color border,
    Color ink,
    Color muted,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  void _openMethodologyModal(BuildContext context, bool isDark) {
    final bg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final surface = isDark ? const Color(0xFF23232D) : const Color(0xFFF7F7FA);
    final border = isDark ? const Color(0xFF2F2F3A) : const Color(0xFFEAEAF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    Widget weightPill(String label, String pct, Color color) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.10),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              '$label $pct',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
          ],
        ),
      );
    }

    Widget sectionCard({
      required IconData icon,
      required Color iconColor,
      required String title,
      required Widget child,
    }) {
      return Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: iconColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
    }

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460, maxHeight: 640),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(
                      0xFFFF8A00,
                    ).withValues(alpha: isDark ? 0.34 : 0.25),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(
                        0xFFFF8A00,
                      ).withValues(alpha: isDark ? 0.16 : 0.12),
                      blurRadius: 30,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.20),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 15, 14, 13),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  const Color(0xFF2D2216),
                                  const Color(0xFF1E1A24),
                                ]
                              : [
                                  const Color(0xFFFFF7ED),
                                  const Color(0xFFFFFBF5),
                                ],
                        ),
                        border: Border(bottom: BorderSide(color: border)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFFB020), Color(0xFFFF6B00)],
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.help_outline_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '算力指标与评分说明',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                Text(
                                  '所有数值均基于集群实时接口采样',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: muted,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF2B2B35)
                                  : const Color(0xFFF0F0F5),
                              minimumSize: const Size(32, 32),
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            sectionCard(
                              icon: Icons.local_fire_department_rounded,
                              iconColor: const Color(0xFFFF6B00),
                              title: '算力池 & 节点热力分（0 ~ 100）',
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      weightPill(
                                        '统一内存',
                                        '45%',
                                        const Color(0xFFFF8A00),
                                      ),
                                      weightPill(
                                        'GPU 利用率',
                                        '30%',
                                        const Color(0xFFEA580C),
                                      ),
                                      weightPill(
                                        '输出吞吐',
                                        '15%',
                                        const Color(0xFF10B981),
                                      ),
                                      weightPill(
                                        '芯片温度',
                                        '10%',
                                        const Color(0xFFEF4444),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '· 计算公式：内存占用%×0.45 + GPU%×0.30 + min(100, tps×1.2)×0.15 + clamp((温度-30)×2, 0, 100)×0.10。\n'
                                    '· 为什么空闲也有 36–44 分：机器常驻加载大模型权重与 1M 缓存，统一内存常驻占用 77%–95%；有并发推理时分数会升至 70–95+。\n'
                                    '· 旗舰池（1+2 号机）取两机热力分均值，联合推理吞吐仅计 1 号机避免重复累加。',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.5,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            sectionCard(
                              icon: Icons.donut_large_rounded,
                              iconColor: const Color(0xFF2563EB),
                              title: '左侧模型列表圆环分（1 ~ 100）',
                              child: Text(
                                '表示该模型近 24 小时 Token 消耗占全部模型总消耗的百分比（%）。有调用但占比不足 1% 时保底显示 1。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: muted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            sectionCard(
                              icon: Icons.payments_outlined,
                              iconColor: const Color(0xFF059669),
                              title: 'Token 口径与参考等值说明',
                              child: Text(
                                '· 「近60分 / 今日 / 本月」分别对应集群实时滚动 60 分钟、当日累计与当月累计 Token 产出。\n'
                                '· 「参考等值」按对标模型公开单价估算，仅作产值参考，不代表实际现金账单支出。',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 6 * anim.value,
            sigmaY: 6 * anim.value,
          ),
          child: FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  void _openCostMethodologyModal(BuildContext context, bool isDark) {
    final bg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final surface = isDark ? const Color(0xFF23232D) : const Color(0xFFF7F7FA);
    final border = isDark ? const Color(0xFF2F2F3A) : const Color(0xFFEAEAF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    Widget formulaRow(String title, String formula, Color dotColor) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formula,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450, maxHeight: 620),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(
                      0xFFD97706,
                    ).withValues(alpha: isDark ? 0.34 : 0.25),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(
                        0xFFD97706,
                      ).withValues(alpha: isDark ? 0.16 : 0.12),
                      blurRadius: 30,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.20),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 15, 14, 13),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  const Color(0xFF2D2216),
                                  const Color(0xFF1E1A24),
                                ]
                              : [
                                  const Color(0xFFFFF7ED),
                                  const Color(0xFFFFFBF5),
                                ],
                        ),
                        border: Border(bottom: BorderSide(color: border)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.payments_outlined,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '算力成本与净节省计算口径',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                Text(
                                  '按北京时间今日 / 本月 / 本年自动混合积分',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: muted,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF2B2B35)
                                  : const Color(0xFFF0F0F5),
                              minimumSize: const Size(32, 32),
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            formulaRow(
                              '电费支出',
                              '由四台 DGX 实时采样功率积分得到耗电量（${_costs.observedGpuKwh.toStringAsFixed(3)} kWh），再乘以工业电价实时计算。',
                              const Color(0xFF10B981),
                            ),
                            formulaRow(
                              '硬件折旧',
                              '四台设备按 3 年直线折旧实时分摊（单台 ¥42.88/天，四台合计 ¥171.52/天），按所选周期已过时间精确计提。',
                              const Color(0xFFFF8A00),
                            ),
                            formulaRow(
                              '整机成本',
                              '整机总成本 = 电费支出 + 硬件折旧 + 固定月费（如机房运维/带宽分摊）。',
                              const Color(0xFF6366F1),
                            ),
                            formulaRow(
                              '云端参考产值',
                              '将同一周期内集群实际产出的全部 Token，按云端对标模型公开 API 单价折算得出的等值产值。',
                              const Color(0xFF2563EB),
                            ),
                            formulaRow(
                              '实时净节省',
                              '净节省 = 云端参考产值 − 整机成本。负值代表当前业务调用量尚未覆盖每日固定折旧，随业务规模上升逐步转正。',
                              const Color(0xFF059669),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 6 * anim.value,
            sigmaY: 6 * anim.value,
          ),
          child: FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  BoxDecoration _cardDeco(
    Color bg,
    Color border,
    bool isDark, {
    double radius = 20,
  }) {
    return BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border),
      boxShadow: isDark
          ? null
          : const [
              BoxShadow(
                color: Color(0x08000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
    );
  }
}

class _HeroMetricItem {
  const _HeroMetricItem({
    required this.value,
    required this.label,
    required this.sub,
    this.badgeText,
    this.badgePositive = true,
    this.progressFraction,
  });

  final String value;
  final String label;
  final String sub;
  final String? badgeText;
  final bool badgePositive;
  final double? progressFraction;
}

class _BreathingDot extends StatelessWidget {
  const _BreathingDot({required this.controller, required this.color});

  final AnimationController controller;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, _) {
        final t = Curves.easeInOut.transform(controller.value);
        return SizedBox(
          width: 10,
          height: 10,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 6 + 4 * t,
                height: 6 + 4 * t,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.28 * (1 - t * 0.6)),
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 带柔和呼吸灯边框光晕的高级卡片容器。
class _BreathingGlowCard extends StatelessWidget {
  const _BreathingGlowCard({
    required this.controller,
    required this.backgroundColor,
    required this.baseBorderColor,
    required this.glowColor,
    required this.isDark,
    required this.child,
    this.radius = 20,
    this.padding = EdgeInsets.zero,
  });

  final AnimationController controller;
  final Color backgroundColor;
  final Color baseBorderColor;
  final Color glowColor;
  final bool isDark;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, inner) {
        final t = Curves.easeInOut.transform(controller.value);
        final borderColor = Color.lerp(
          baseBorderColor,
          glowColor.withValues(alpha: isDark ? 0.58 : 0.48),
          0.18 + 0.52 * t,
        )!;
        return Container(
          padding: padding,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor, width: 1.15),
            boxShadow: [
              BoxShadow(
                color: glowColor.withValues(
                  alpha: (isDark ? 0.08 : 0.06) + (isDark ? 0.10 : 0.08) * t,
                ),
                blurRadius: 14 + 10 * t,
                spreadRadius: 0.5 * t,
                offset: const Offset(0, 4),
              ),
              if (!isDark)
                const BoxShadow(
                  color: Color(0x07000000),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
            ],
          ),
          child: inner,
        );
      },
      child: child,
    );
  }
}

class _RangeSegmentedPill extends StatelessWidget {
  const _RangeSegmentedPill({
    required this.value,
    required this.isDark,
    required this.onChanged,
    this.expand = false,
  });

  final _RangeMode value;
  final bool isDark;
  final ValueChanged<_RangeMode> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final modes = _RangeMode.values;
    final activeIdx = modes.indexOf(value).clamp(0, modes.length - 1);
    final alignX = modes.length <= 1
        ? 0.0
        : -1.0 + (2.0 * activeIdx / (modes.length - 1));

    return Container(
      width: expand ? double.infinity : 264,
      height: 32,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF25252E) : const Color(0xFFF2F2F6),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDark ? const Color(0xFF32323D) : const Color(0xFFE5E5EC),
        ),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(alignX, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / modes.length,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFFF5F5F7)
                      : const Color(0xFF18181B),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.25 : 0.14,
                      ),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: modes
                .map((m) {
                  final active = value == m;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(m),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: active
                                ? (isDark
                                      ? const Color(0xFF18181B)
                                      : Colors.white)
                                : (isDark
                                      ? const Color(0xFF9CA3AF)
                                      : const Color(0xFF71717A)),
                          ),
                          child: Text(m.label, maxLines: 1),
                        ),
                      ),
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }
}

class _InteractiveSparkBars extends StatelessWidget {
  const _InteractiveSparkBars({
    required this.bars,
    required this.selectedIndex,
    required this.isDark,
    required this.onSelect,
  });

  final List<ComputeSparkBar> bars;
  final int? selectedIndex;
  final bool isDark;
  final ValueChanged<int> onSelect;

  double _barMetric(ComputeSparkBar b) {
    return b.value;
  }

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) {
      return Center(
        child: Text(
          '等待趋势数据',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA),
          ),
        ),
      );
    }
    final display = bars.length > 24 ? bars.sublist(bars.length - 24) : bars;
    final offset = bars.length - display.length;
    final metrics = display.map(_barMetric).toList(growable: false);
    final maxVal = metrics.fold<double>(1.0, math.max);
    final sparse = display.length < 12;

    Widget buildBarItem(int i) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelect(offset + i);
        },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: sparse ? 3.0 : 1.4),
          child: LayoutBuilder(
            builder: (_, c) {
              final b = display[i];
              final isSel = selectedIndex == offset + i;
              final isHot = b.isCurrent || isSel;
              final frac = (metrics[i] / maxVal).clamp(0.0, 1.0);
              final h = c.maxHeight * frac;
              return Align(
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  width: sparse ? 14 : null,
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3.5),
                    gradient: isHot
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFFFB020), Color(0xFFFF5E00)],
                          )
                        : LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: isDark
                                ? [
                                    const Color(0xFF6B471C),
                                    const Color(0xFF3E2912),
                                  ]
                                : [
                                    const Color(0xFFFED7AA),
                                    const Color(
                                      0xFFFB923C,
                                    ).withValues(alpha: 0.62),
                                  ],
                          ),
                    boxShadow: isHot
                        ? [
                            BoxShadow(
                              color: const Color(
                                0xFFFF6B00,
                              ).withValues(alpha: 0.42),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: sparse
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < display.length; i++)
          sparse ? buildBarItem(i) : Expanded(child: buildBarItem(i)),
      ],
    );
  }
}

class _ThermalRing extends StatelessWidget {
  const _ThermalRing({
    required this.score,
    required this.size,
    required this.strokeWidth,
    required this.isDark,
    this.isStale = false,
  });

  final int score;
  final double size;
  final double strokeWidth;
  final bool isDark;
  final bool isStale;

  @override
  Widget build(BuildContext context) {
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: isStale ? 0 : score / 100.0),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (_, progress, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _ThermalRingPainter(
              progress: progress,
              strokeWidth: strokeWidth,
              trackColor: isDark
                  ? const Color(0xFF2B2B35)
                  : const Color(0xFFEBEBF0),
            ),
            child: Center(
              child: Text(
                isStale ? '--' : '$score',
                style: TextStyle(
                  fontSize: size * 0.33,
                  fontWeight: FontWeight.w900,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MiniRingBadge extends StatelessWidget {
  const _MiniRingBadge({
    required this.score,
    required this.isDark,
    this.isStale = false,
  });

  final int score;
  final bool isDark;
  final bool isStale;

  @override
  Widget build(BuildContext context) {
    return _ThermalRing(
      score: score,
      size: 38,
      strokeWidth: 4,
      isStale: isStale,
      isDark: isDark,
    );
  }
}

class _ThermalRingPainter extends CustomPainter {
  _ThermalRingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.trackColor,
  });

  final double progress;
  final double strokeWidth;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0.001) return;
    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    final fgPaint = Paint()
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 1.5 * math.pi,
        colors: [Color(0xFFFBBF24), Color(0xFFFF8A00), Color(0xFFFF5E00)],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, fgPaint);
  }

  @override
  bool shouldRepaint(covariant _ThermalRingPainter old) =>
      old.progress != progress || old.trackColor != trackColor;
}

class _AmberProgressBar extends StatelessWidget {
  const _AmberProgressBar({
    required this.width,
    required this.fraction,
    required this.isDark,
  });

  final double width;
  final double fraction;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 6,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: isDark ? const Color(0xFF282832) : const Color(0xFFEFEFF4),
            ),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction.clamp(0.04, 1.0),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFFCD34D), Color(0xFFFF8A00)],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double dist = 0;
      while (dist < metric.length) {
        final next = math.min(dist + 6, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += 11;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) => old.color != color;
}

class _NodeDrilldownSheet extends StatefulWidget {
  const _NodeDrilldownSheet({
    required this.node,
    this.pool,
    required this.service,
  });

  final ComputeNodeSnapshot node;
  final ComputePoolSnapshot? pool;
  final ComputeMonitorService service;

  @override
  State<_NodeDrilldownSheet> createState() => _NodeDrilldownSheetState();
}

class _NodeDrilldownSheetState extends State<_NodeDrilldownSheet> {
  bool _loading = true;
  List<ComputeNodeMetricPoint> _points = const [];

  @override
  void initState() {
    super.initState();
    _loadMetrics();
  }

  Future<void> _loadMetrics() async {
    final pts = await widget.service
        .fetchNodeMetrics(widget.node.id, minutes: 15)
        .catchError((_) => const <ComputeNodeMetricPoint>[]);
    if (!mounted) return;
    setState(() {
      _points = pts;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF16161C) : const Color(0xFFF8F8FA);
    final cardBg = isDark ? const Color(0xFF1F1F27) : Colors.white;
    final border = isDark ? const Color(0xFF2D2D36) : const Color(0xFFECECF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);
    final n = widget.node;
    final title = widget.pool != null
        ? '${computePoolNameCn(widget.pool!.poolId)} · ${n.id}号节点详情'
        : '${n.id}号算力节点 · 15分钟实时趋势';

    return Material(
      color: bg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
            child: Row(
              children: [
                _MiniRingBadge(
                  score: n.thermalScore,
                  isStale: n.stale,
                  isDark: isDark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      Text(
                        n.stale
                            ? '节点采样已过期'
                            : 'GPU ${n.gpuPct.toStringAsFixed(1)}% · 温度 ${n.tempC.toStringAsFixed(1)}°C · ${n.watts.toStringAsFixed(1)}W',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: ink),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: border),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 15-min GPU sparkline card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '近 15 分钟 GPU 利用率曲线',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                            ),
                            Text(
                              '当前 ${n.gpuPct.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFEA580C),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 96,
                          child: _loading
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Color(0xFFFF8A00),
                                  ),
                                )
                              : _points.isEmpty
                              ? Center(
                                  child: Text(
                                    '暂无 15 分钟历史点位',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: muted,
                                    ),
                                  ),
                                )
                              : CustomPaint(
                                  size: Size.infinite,
                                  painter: _AreaTrendPainter(
                                    values: _points
                                        .map((p) => p.gpuPct)
                                        .toList(growable: false),
                                    lineColor: const Color(0xFFFF7A00),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 15-min Temperature sparkline card (matching screenshot #5)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '近 15 分钟温度实时曲线',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                            ),
                            Text(
                              '当前 ${n.tempC.toStringAsFixed(1)}°C${_points.isNotEmpty ? ' · 峰值 ${_points.map((p) => p.tempC).reduce(math.max).toStringAsFixed(1)}°C' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFEF4444),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 90,
                          child: _loading
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Color(0xFFEF4444),
                                  ),
                                )
                              : _points.isEmpty
                              ? Center(
                                  child: Text(
                                    '暂无 15 分钟温度点位',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: muted,
                                    ),
                                  ),
                                )
                              : CustomPaint(
                                  size: Size.infinite,
                                  painter: _AreaTrendPainter(
                                    values: _points
                                        .map((p) => p.tempC)
                                        .toList(growable: false),
                                    lineColor: const Color(0xFFEF4444),
                                    minScaleFloor: 20,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 6 hardware KPIs
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _statChip(
                        'GPU 利用率',
                        '${n.gpuPct.toStringAsFixed(1)}%',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                      _statChip(
                        '统一内存',
                        '${n.memUsedPct.toStringAsFixed(1)}%',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                      _statChip(
                        'CPU 负载',
                        '${n.cpuPct.toStringAsFixed(1)}%',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                      _statChip(
                        '芯片温度',
                        '${n.tempC.toStringAsFixed(1)}°C',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                      _statChip(
                        '实时功耗',
                        '${n.watts.toStringAsFixed(1)}W',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                      _statChip(
                        'KV 缓存',
                        '${n.kvCacheUsagePct.toStringAsFixed(1)}%',
                        cardBg,
                        border,
                        ink,
                        muted,
                      ),
                    ],
                  ),
                  if (n.probes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '服务探活状态',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: n.probes.entries
                          .map((e) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: e.value
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFEF4444),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    computeModelNameCn(e.key),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: ink,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          })
                          .toList(growable: false),
                    ),
                  ],
                  if (n.links.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '高速互联 / 网卡状态',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final link in n.links)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lan_outlined,
                              size: 15,
                              color: link.up
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                link.name,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                            ),
                            Text(
                              link.up
                                  ? '${(link.speedMbps / 1000).toStringAsFixed(0)} Gbps · UP'
                                  : 'DOWN',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: link.up
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statChip(
    String label,
    String value,
    Color bg,
    Color border,
    Color ink,
    Color muted,
  ) {
    return Container(
      width: 110,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: muted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _AreaTrendPainter extends CustomPainter {
  _AreaTrendPainter({
    required this.values,
    this.lineColor = const Color(0xFFFF7A00),
    this.minScaleFloor = 0,
  });

  final List<double> values;
  final Color lineColor;
  final double minScaleFloor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final rawMin = values.reduce(math.min);
    final rawMax = values.reduce(math.max);
    final baseMin = minScaleFloor > 0 ? math.min(minScaleFloor, rawMin) : 0.0;
    final span = math.max(10.0, rawMax - baseMin);
    final stepX = size.width / (values.length - 1);
    final linePath = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i * stepX;
      final norm = ((values[i] - baseMin) / span).clamp(0.0, 1.0);
      final y = size.height - norm * (size.height - 10) - 4;
      if (i == 0) {
        linePath.moveTo(x, y);
      } else {
        linePath.lineTo(x, y);
      }
    }
    final fillPath = Path.from(linePath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.28),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _AreaTrendPainter old) =>
      old.values != values || old.lineColor != lineColor;
}

/// 单产品算力下钻弹框：展示单产品趋势柱图 + 实际分流模型占比 + 入口模型占比。
class _ProductDetailModalContent extends StatefulWidget {
  const _ProductDetailModalContent({
    required this.service,
    required this.item,
    required this.sharePct,
    required this.period,
    required this.periodLabel,
    required this.isDark,
  });

  final ComputeMonitorService service;
  final ComputeApplicationUsageItem item;
  final double sharePct;
  final String period;
  final String periodLabel;
  final bool isDark;

  @override
  State<_ProductDetailModalContent> createState() =>
      _ProductDetailModalContentState();
}

class _ProductDetailModalContentState
    extends State<_ProductDetailModalContent> {
  bool _loading = true;
  List<ComputeTrendPoint> _trends = const [];
  List<ComputeRouteAttributionItem> _routeItems = const [];
  List<ComputeModelUsageItem> _entryModels = const [];
  int? _selectedTrendIdx;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = widget.item.application;
    final period = widget.period;
    final results = await Future.wait<Object>([
      widget.service
          .fetchTrends(period: period, application: app)
          .catchError((_) => const <ComputeTrendPoint>[]),
      widget.service
          .fetchUsageByRoute(period: period, application: app)
          .catchError((_) => const <ComputeRouteAttributionItem>[]),
      widget.service
          .fetchModelUsage(period: period, application: app)
          .catchError((_) => const <ComputeModelUsageItem>[]),
    ]);
    if (!mounted) return;
    setState(() {
      _trends = results[0] as List<ComputeTrendPoint>;
      _routeItems = results[1] as List<ComputeRouteAttributionItem>;
      _entryModels = results[2] as List<ComputeModelUsageItem>;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? const Color(0xFF1A1A22) : Colors.white;
    final surface = isDark ? const Color(0xFF23232D) : const Color(0xFFF7F7FA);
    final border = isDark ? const Color(0xFF2F2F3A) : const Color(0xFFEAEAF0);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF18181B);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF71717A);

    final item = widget.item;
    final total = item.totalTokens;
    final inFrac = total > 0 ? (item.inputTokens / total).clamp(0.0, 1.0) : 0.5;
    final cnyText = item.estimatedCny > 0 && item.estimatedCny < 0.1
        ? '¥${item.estimatedCny.toStringAsFixed(4)}'
        : '¥${item.estimatedCny.toStringAsFixed(2)}';

    final trendBars = List<ComputeSparkBar>.generate(_trends.length, (i) {
      final p = _trends[i];
      return ComputeSparkBar(
        label: p.shortLabel,
        value: p.totalTokens.toDouble(),
        peak: p.totalTokens.toDouble(),
        secondary: '${formatComputeTokens(p.totalTokens)} · ${p.records}次',
        isCurrent: i == _trends.length - 1,
      );
    });
    final activeTrend =
        (_selectedTrendIdx != null &&
            _selectedTrendIdx! >= 0 &&
            _selectedTrendIdx! < _trends.length)
        ? _trends[_selectedTrendIdx!]
        : null;

    final routeTotalTok = _routeItems.fold<int>(0, (s, e) => s + e.totalTokens);
    final entryTotalTok = _entryModels.fold<int>(
      0,
      (s, e) => s + e.totalTokens,
    );

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(
            0xFFFF8A00,
          ).withValues(alpha: isDark ? 0.34 : 0.25),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFFFF8A00,
            ).withValues(alpha: isDark ? 0.16 : 0.12),
            blurRadius: 30,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.20),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部暖金渐变 Banner
          Container(
            padding: const EdgeInsets.fromLTRB(18, 15, 14, 13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [const Color(0xFF2D2216), const Color(0xFF1E1A24)]
                    : [const Color(0xFFFFF7ED), const Color(0xFFFFFBF5)],
              ),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFB020), Color(0xFFFF6B00)],
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.widgets_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.periodLabel} · 占全部产品 ${widget.sharePct.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFEA580C),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, size: 20, color: muted),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
              ],
            ),
          ),
          // 弹框主体（可滚动）
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 核心 3 指标
                  Row(
                    children: [
                      Expanded(
                        child: _miniStatBox(
                          '总 Token',
                          formatComputeTokens(total),
                          surface,
                          border,
                          ink,
                          muted,
                          accent: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _miniStatBox(
                          '调用次数',
                          '${item.records}',
                          surface,
                          border,
                          ink,
                          muted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _miniStatBox(
                          '参考等值',
                          cnyText,
                          surface,
                          border,
                          ink,
                          muted,
                        ),
                      ),
                    ],
                  ),
                  if (total > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '输入 ${formatComputeTokens(item.inputTokens)} (${(inFrac * 100).round()}%)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '输出 ${formatComputeTokens(item.outputTokens)} (${((1 - inFrac) * 100).round()}%)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 6,
                        child: Row(
                          children: [
                            Expanded(
                              flex: math.max(1, (inFrac * 100).round()),
                              child: Container(color: const Color(0xFFFFB020)),
                            ),
                            Expanded(
                              flex: math.max(1, ((1 - inFrac) * 100).round()),
                              child: Container(color: const Color(0xFFEA580C)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),

                  // 1. 单产品消耗趋势
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '消耗趋势（${widget.periodLabel}）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                activeTrend != null
                                    ? '${activeTrend.shortLabel} · ${formatComputeTokens(activeTrend.totalTokens)} (${activeTrend.records}次)'
                                    : (_trends.isEmpty ? '暂无趋势分桶' : '点击柱条查看详情'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: activeTrend != null
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: activeTrend != null
                                      ? const Color(0xFFEA580C)
                                      : muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 76,
                          child: _loading
                              ? const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFFFF8A00),
                                    ),
                                  ),
                                )
                              : _InteractiveSparkBars(
                                  bars: trendBars,
                                  selectedIndex: _selectedTrendIdx,
                                  isDark: isDark,
                                  onSelect: (idx) =>
                                      setState(() => _selectedTrendIdx = idx),
                                ),
                        ),
                      ],
                    ),
                  ),

                  // 2. 实际分流模型占比（优先展示）
                  if (!_loading && _routeItems.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '实际分流模型占比',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '底层真实模型',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          for (final r in _routeItems.take(6))
                            _modelShareRow(
                              name: computeModelNameCn(
                                r.actualModel.isNotEmpty
                                    ? r.actualModel
                                    : r.modelName,
                              ),
                              sub: '调用 ${r.records} 次',
                              tokens: r.totalTokens,
                              totalTokens: routeTotalTok,
                              ink: ink,
                              muted: muted,
                              isDark: isDark,
                            ),
                        ],
                      ),
                    ),
                  ],

                  // 3. 入口模型占比
                  if (!_loading && _entryModels.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '入口模型占比',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '请求入口模型',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          for (final m in _entryModels.take(6))
                            _modelShareRow(
                              name: m.displayName,
                              sub: '调用 ${m.records} 次',
                              tokens: m.totalTokens,
                              totalTokens: entryTotalTok,
                              ink: ink,
                              muted: muted,
                              isDark: isDark,
                            ),
                        ],
                      ),
                    ),
                  ],

                  if (!_loading &&
                      _routeItems.isEmpty &&
                      _entryModels.isEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '当前周期暂无更细粒度的模型分布明细',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniStatBox(
    String label,
    String value,
    Color bg,
    Color border,
    Color ink,
    Color muted, {
    bool accent = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: muted)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: accent ? const Color(0xFFEA580C) : ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modelShareRow({
    required String name,
    required String sub,
    required int tokens,
    required int totalTokens,
    required Color ink,
    required Color muted,
    required bool isDark,
  }) {
    final frac = totalTokens > 0
        ? (tokens / totalTokens).clamp(0.03, 1.0)
        : 0.03;
    final pct = totalTokens > 0 ? (tokens * 100 / totalTokens) : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatComputeTokens(tokens)} · ${pct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 5.5,
                    color: isDark
                        ? const Color(0xFF2D2D38)
                        : const Color(0xFFEAEAF0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: frac,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFFFFC14D), Color(0xFFFF7A00)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                sub,
                style: TextStyle(
                  fontSize: 10.5,
                  color: muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
