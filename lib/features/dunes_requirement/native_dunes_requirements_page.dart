import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'dunes_requirement_service.dart';

const _kCompactBreakpoint = 640.0;
const _kBrandPurpleSolid = Color(0xFF7B5CD8);

/// 沙丘需求池色彩令牌：统一兼容亮/暗色模式与品牌紫对比度。
class _ReqTheme {
  const _ReqTheme({
    required this.isDark,
    required this.brandSolid,
    required this.brand,
    required this.brandSoft,
    required this.brandBorder,
    required this.pageBg,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.teal,
    required this.tealSoft,
    required this.tealBorder,
  });

  final bool isDark;
  final Color brandSolid;
  final Color brand;
  final Color brandSoft;
  final Color brandBorder;
  final Color pageBg;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color borderStrong;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color teal;
  final Color tealSoft;
  final Color tealBorder;

  factory _ReqTheme.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final teal = isDark
        ? DunesColors.forBrightness(Brightness.dark, const Color(0xFF0F766E))
        : const Color(0xFF0F766E);
    return _ReqTheme(
      isDark: isDark,
      brandSolid: _kBrandPurpleSolid,
      brand: isDark
          ? DunesColors.forBrightness(Brightness.dark, DunesColors.brandPurple)
          : DunesColors.brandPurple,
      brandSoft: isDark ? const Color(0xFF2D2545) : const Color(0xFFF3EEFD),
      brandBorder: isDark ? const Color(0xFF53447A) : const Color(0xFFDCD1F7),
      pageBg: isDark ? const Color(0xFF151520) : const Color(0xFFF5F4F9),
      surface: isDark ? const Color(0xFF21202E) : Colors.white,
      surfaceSubtle: isDark ? const Color(0xFF2A293A) : const Color(0xFFF6F5FA),
      border: isDark
          ? Colors.white.withValues(alpha: 0.09)
          : const Color(0xFFE7E3F0),
      borderStrong: isDark
          ? Colors.white.withValues(alpha: 0.16)
          : const Color(0xFFD4CDE6),
      ink: isDark ? const Color(0xFFF3F1F9) : const Color(0xFF1E1B29),
      inkSecondary: isDark ? const Color(0xFFC9C3D8) : const Color(0xFF59546A),
      inkMuted: isDark ? const Color(0xFF938DA6) : const Color(0xFF888299),
      teal: teal,
      tealSoft: teal.withValues(alpha: isDark ? 0.16 : 0.07),
      tealBorder: teal.withValues(alpha: isDark ? 0.34 : 0.22),
    );
  }

  Color tone(Color color) => isDark
      ? DunesColors.forBrightness(Brightness.dark, color)
      : color;

  Color softBg(Color color) => tone(color).withValues(alpha: isDark ? 0.18 : 0.10);

  Color softBorder(Color color) =>
      tone(color).withValues(alpha: isDark ? 0.34 : 0.18);

  List<BoxShadow> get cardShadow => isDark
      ? const []
      : [
          BoxShadow(
            color: const Color(0xFF1E1B29).withValues(alpha: 0.035),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ];

  InputDecoration inputDecoration({
    String? labelText,
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    bool isDense = true,
    EdgeInsetsGeometry? contentPadding,
  }) {
    final radius = BorderRadius.circular(12);
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      isDense: isDense,
      filled: true,
      fillColor: surfaceSubtle,
      labelStyle: TextStyle(fontSize: 13, color: inkSecondary),
      hintStyle: TextStyle(fontSize: 13, color: inkMuted),
      contentPadding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: brand, width: 1.4),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: border.withValues(alpha: 0.5)),
      ),
    );
  }
}

void _showImagePreview(BuildContext context, AuthSession session, String url) {
  if (url.isEmpty) return;
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: () => Navigator.of(ctx).pop(),
            behavior: HitTestBehavior.opaque,
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4,
              child: Center(
                child: Image.network(
                  url,
                  headers: {'Authorization': 'Bearer ${session.token}'},
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, progress) {
                    if (progress == null) return child;
                    return const CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white70,
                    );
                  },
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          size: 36,
                          color: Colors.white60,
                        ),
                        SizedBox(height: 8),
                        Text(
                          '图片加载失败',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _initialAvatar(String name, _ReqTheme t, {double size = 22}) {
  final trimmed = name.trim();
  final char = trimmed.isEmpty ? '匿' : trimmed.characters.first;
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: t.brandSoft,
      shape: BoxShape.circle,
      border: Border.all(color: t.brandBorder, width: 0.6),
    ),
    child: Text(
      char,
      style: TextStyle(
        fontSize: size * 0.48,
        fontWeight: FontWeight.w700,
        color: t.brand,
        height: 1,
      ),
    ),
  );
}

Widget _reqBadge(
  _ReqTheme t,
  String text,
  Color color, {
  bool dot = false,
  IconData? icon,
  bool outlined = false,
}) {
  final resolved = t.tone(color);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: resolved.withValues(alpha: t.isDark ? 0.17 : 0.10),
      borderRadius: BorderRadius.circular(6),
      border: outlined
          ? Border.all(
              color: resolved.withValues(alpha: t.isDark ? 0.34 : 0.22),
              width: 0.7,
            )
          : null,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(color: resolved, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
        ] else if (icon != null) ...[
          Icon(icon, size: 11, color: resolved),
          const SizedBox(width: 3),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: resolved,
              height: 1.15,
            ),
          ),
        ),
      ],
    ),
  );
}

/// 工作台子版块：沙丘需求池（受权限控制台 `dunesRequirementAccess` 控制）。
class NativeDunesRequirementsPage extends StatefulWidget {
  const NativeDunesRequirementsPage({
    super.key,
    required this.session,
    this.embedded = true,
    this.service,
  });

  final AuthSession session;
  final bool embedded;
  final DunesRequirementService? service;

  @override
  State<NativeDunesRequirementsPage> createState() =>
      _NativeDunesRequirementsPageState();
}

class _NativeDunesRequirementsPageState
    extends State<NativeDunesRequirementsPage> {
  late final DunesRequirementService _svc =
      widget.service ?? DunesRequirementService(widget.session);
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<int> _votingIds = <int>{};

  String _status = 'all';
  String _module = 'all';
  String _sort = 'latest';
  bool _loading = true;
  String? _error;
  List<DunesRequirementItem> _items = const [];
  Map<String, int> _stats = const {};

  bool get _hasActiveFilters =>
      _status != 'all' || _module != 'all' || _searchCtrl.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _svc.fetchList(
        status: _status,
        module: _module,
        q: _searchCtrl.text.trim(),
        sort: _sort,
      );
      if (!mounted) return;
      setState(() {
        _items = res.items;
        _stats = res.stats;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _status = 'all';
      _module = 'all';
    });
    _load();
  }

  Future<void> _toggleVote(DunesRequirementItem item) async {
    if (_votingIds.contains(item.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _votingIds.add(item.id));
    try {
      await _svc.toggleVote(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '操作失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _votingIds.remove(item.id));
    }
  }

  Future<void> _openCreateModal(bool compact) async {
    HapticFeedback.selectionClick();
    final created = compact
        ? await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: Colors.transparent,
            builder: (_) => _CreateRequirementDialog(
              session: widget.session,
              service: _svc,
              asSheet: true,
            ),
          )
        : await showDialog<bool>(
            context: context,
            builder: (_) => _CreateRequirementDialog(
              session: widget.session,
              service: _svc,
              asSheet: false,
            ),
          );
    if (created == true) {
      await _load();
    }
  }

  Future<void> _openDetail(DunesRequirementItem item, bool compact) async {
    final changed = compact
        ? await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: Colors.transparent,
            builder: (_) => _RequirementDetailDialog(
              session: widget.session,
              service: _svc,
              reqId: item.id,
              asSheet: true,
            ),
          )
        : await showDialog<bool>(
            context: context,
            builder: (_) => _RequirementDetailDialog(
              session: widget.session,
              service: _svc,
              reqId: item.id,
              asSheet: false,
            ),
          );
    if (changed == true) {
      await _load();
    }
  }

  Future<void> _openModulePicker(_ReqTheme t) async {
    HapticFeedback.selectionClick();
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.68,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                  child: Row(
                    children: [
                      Text(
                        '筛选所属模块',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: t.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.border),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    children: [
                      _moduleSheetItem(ctx, t, 'all', '全部模块'),
                      for (final m in kDunesReqModuleOptions)
                        _moduleSheetItem(ctx, t, m.value, m.label),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected != null && selected != _module) {
      setState(() => _module = selected);
      _load();
    }
  }

  Widget _moduleSheetItem(
    BuildContext ctx,
    _ReqTheme t,
    String value,
    String label,
  ) {
    final active = _module == value;
    return InkWell(
      onTap: () => Navigator.of(ctx).pop(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? t.brand : t.ink,
                ),
              ),
            ),
            if (active)
              Icon(Icons.check_rounded, size: 19, color: t.brand),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _ReqTheme.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < _kCompactBreakpoint;
        return ColoredBox(
          color: t.pageBg,
          child: Stack(
            children: [
              Column(
                children: [
                  _buildHeader(t, compact),
                  Expanded(
                    child: Stack(
                      children: [
                        _buildListArea(t, compact, bottomInset),
                        if (_loading && _items.isNotEmpty)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: LinearProgressIndicator(
                              minHeight: 2,
                              color: t.brand,
                              backgroundColor: Colors.transparent,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (compact)
                Positioned(
                  right: 16,
                  bottom: 16 + bottomInset,
                  child: _buildMobileFab(t),
                ),
            ],
          ),
        );
      },
    );

    if (widget.embedded) return content;
    return Scaffold(
      backgroundColor: t.pageBg,
      appBar: AppBar(
        title: const Text(
          '沙丘需求池',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.8),
          child: Container(height: 0.8, color: t.border),
        ),
      ),
      body: content,
    );
  }

  Widget _buildMobileFab(_ReqTheme t) {
    return Material(
      color: t.brandSolid,
      elevation: 0,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: () => _openCreateModal(true),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: t.brandSolid.withValues(alpha: t.isDark ? 0.42 : 0.32),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_rounded, size: 20, color: Colors.white),
              SizedBox(width: 5),
              Text(
                '提需求',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField(_ReqTheme t, {required bool compact}) {
    final radius = BorderRadius.circular(12);
    return SizedBox(
      height: compact ? 40 : 38,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _searchCtrl,
        builder: (_, value, _) {
          final hasText = value.text.isNotEmpty;
          return TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            style: TextStyle(fontSize: compact ? 13.5 : 13, color: t.ink),
            decoration: InputDecoration(
              hintText: compact ? '搜索需求标题、描述或提报人' : '搜索沙丘需求标题、描述或提报人...',
              hintStyle: TextStyle(
                fontSize: compact ? 13 : 12.5,
                color: t.inkMuted,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: t.inkMuted,
              ),
              suffixIcon: hasText
                  ? IconButton(
                      tooltip: '清空',
                      icon: Icon(
                        Icons.cancel_rounded,
                        size: 17,
                        color: t.inkMuted,
                      ),
                      onPressed: () {
                        _searchCtrl.clear();
                        _load();
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: t.surfaceSubtle,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 9,
              ),
              border: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: t.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: t.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: t.brand, width: 1.3),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSortToggle(_ReqTheme t, {required bool compact}) {
    Widget seg(String value, String label, IconData icon) {
      final selected = _sort == value;
      return InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () {
          if (_sort == value) return;
          HapticFeedback.selectionClick();
          setState(() => _sort = value);
          _load();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 10,
            vertical: compact ? 6 : 5,
          ),
          decoration: BoxDecoration(
            color: selected ? t.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected && !t.isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13.5,
                color: selected ? t.brand : t.inkMuted,
              ),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? t.brand : t.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.surfaceSubtle,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg('latest', '最新', Icons.schedule_rounded),
          seg('votes', '呼声', Icons.local_fire_department_rounded),
        ],
      ),
    );
  }

  Widget _buildHeader(_ReqTheme t, bool compact) {
    final moduleLabel = _module == 'all'
        ? '全部模块'
        : dunesReqModuleLabel(_module);
    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? 14 : 16,
        compact ? 12 : 12,
        compact ? 14 : 16,
        compact ? 10 : 11,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border, width: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            _buildSearchField(t, compact: true),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => _openModulePicker(t),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      decoration: BoxDecoration(
                        color: _module == 'all'
                            ? t.surfaceSubtle
                            : t.brandSoft,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: _module == 'all' ? t.border : t.brandBorder,
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.grid_view_rounded,
                            size: 14.5,
                            color: _module == 'all' ? t.inkMuted : t.brand,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              moduleLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _module == 'all'
                                    ? FontWeight.w500
                                    : FontWeight.w700,
                                color: _module == 'all' ? t.ink : t.brand,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 17,
                            color: _module == 'all' ? t.inkMuted : t.brand,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _buildSortToggle(t, compact: true),
              ],
            ),
          ] else
            Row(
              children: [
                Expanded(child: _buildSearchField(t, compact: false)),
                const SizedBox(width: 10),
                DropdownButtonHideUnderline(
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: t.surfaceSubtle,
                      border: Border.all(color: t.border),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: DropdownButton<String>(
                      value: _module,
                      dropdownColor: t.surface,
                      borderRadius: BorderRadius.circular(12),
                      style: TextStyle(fontSize: 12.5, color: t.ink),
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: t.inkMuted,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('全部模块'),
                        ),
                        ...kDunesReqModuleOptions.map(
                          (m) => DropdownMenuItem(
                            value: m.value,
                            child: Text(m.label),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _module = v);
                        _load();
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _buildSortToggle(t, compact: false),
                const SizedBox(width: 10),
                SizedBox(
                  height: 38,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: t.brandSolid,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: () => _openCreateModal(false),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text(
                      '提需求',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _statusChip(t, 'all', '全部', _stats['all'] ?? 0),
                for (final st in kDunesReqStatusOptions) ...[
                  const SizedBox(width: 7),
                  _statusChip(t, st.value, st.label, _stats[st.value] ?? 0),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(_ReqTheme t, String value, String label, int count) {
    final selected = _status == value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          if (_status == value) return;
          HapticFeedback.selectionClick();
          setState(() => _status = value);
          _load();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? t.brandSolid : t.surfaceSubtle,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? t.brandSolid : t.border,
              width: 0.8,
            ),
            boxShadow: selected && !t.isDark
                ? [
                    BoxShadow(
                      color: t.brandSolid.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : t.inkSecondary,
                  height: 1.15,
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : t.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : t.inkMuted,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListArea(_ReqTheme t, bool compact, double bottomInset) {
    if (_loading && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: t.brand,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '正在加载需求池...',
              style: TextStyle(fontSize: 12.5, color: t.inkMuted),
            ),
          ],
        ),
      );
    }

    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: t.softBg(const Color(0xFFDC2626)),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cloud_off_rounded,
                  size: 26,
                  color: t.tone(const Color(0xFFDC2626)),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '加载失败',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: t.inkSecondary),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.brand,
                  side: BorderSide(color: t.brandBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return RefreshIndicator(
        color: t.brand,
        onRefresh: _load,
        child: LayoutBuilder(
          builder: (_, box) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: SizedBox(
              height: box.maxHeight,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: t.brandSoft,
                          shape: BoxShape.circle,
                          border: Border.all(color: t.brandBorder),
                        ),
                        child: Icon(
                          _hasActiveFilters
                              ? Icons.filter_list_off_rounded
                              : Icons.lightbulb_outline_rounded,
                          size: 28,
                          color: t.brand,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _hasActiveFilters ? '没有符合筛选条件的需求' : '还没有沙丘需求',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _hasActiveFilters
                            ? '试试切换状态、模块或清空搜索关键词'
                            : '可在 Turtle 对话中直接提报，或点击下方按钮新建',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.45,
                          color: t.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_hasActiveFilters)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: t.brand,
                            side: BorderSide(color: t.brandBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: _resetFilters,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('重置筛选'),
                        )
                      else
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: t.brandSolid,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: () => _openCreateModal(compact),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('立即提需求'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: t.brand,
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          compact ? 12 : 16,
          compact ? 12 : 16,
          compact ? 12 : 16,
          compact ? 92 + bottomInset : 20,
        ),
        itemCount: _items.length,
        separatorBuilder: (_, _) => SizedBox(height: compact ? 10 : 12),
        itemBuilder: (_, i) => _buildCard(_items[i], t, compact),
      ),
    );
  }

  Widget _buildCard(DunesRequirementItem item, _ReqTheme t, bool compact) {
    final statusColor = dunesReqStatusColor(item.status);
    final typeColor = dunesReqTypeColor(item.reqType);
    final priColor = dunesReqPriorityColor(item.priority);
    final isVoting = _votingIds.contains(item.id);
    final creatorLine = item.creatorDepartment.isNotEmpty
        ? '${item.creatorName} · ${item.creatorDepartment}'
        : item.creatorName;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(compact ? 16 : 14),
        border: Border.all(color: t.border, width: 0.9),
        boxShadow: t.cardShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(compact ? 16 : 14),
        child: InkWell(
          borderRadius: BorderRadius.circular(compact ? 16 : 14),
          onTap: () => _openDetail(item, compact),
          child: Padding(
            padding: EdgeInsets.all(compact ? 14 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 顶部标签区 + 编号（Wrap 避免移动端横向溢出）
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          _reqBadge(
                            t,
                            dunesReqStatusLabel(item.status),
                            statusColor,
                            dot: true,
                          ),
                          _reqBadge(t, dunesReqTypeLabel(item.reqType), typeColor),
                          _reqBadge(
                            t,
                            dunesReqModuleLabel(item.module),
                            const Color(0xFF475569),
                          ),
                          _reqBadge(
                            t,
                            '${dunesReqPriorityLabel(item.priority)}优',
                            priColor,
                            icon: Icons.flag_rounded,
                          ),
                          if (item.source == 'turtle')
                            _reqBadge(
                              t,
                              'Turtle',
                              DunesColors.brandPurple,
                              icon: Icons.auto_awesome_rounded,
                            ),
                          if (item.aiTriage != null &&
                              item.aiTriage!.platformsLabel.isNotEmpty)
                            _reqBadge(
                              t,
                              item.aiTriage!.platformsLabel,
                              const Color(0xFF0F766E),
                            ),
                          if (item.aiTriage != null &&
                              item.aiTriage!.complexityLabel.isNotEmpty)
                            _reqBadge(
                              t,
                              item.aiTriage!.complexityLabel,
                              item.aiTriage!.complexityColor,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: t.surfaceSubtle,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '#${item.id}',
                        style: DunesTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: t.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: compact ? 15.5 : 15,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    height: 1.38,
                    letterSpacing: -0.1,
                  ),
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.48,
                      color: t.inkSecondary,
                    ),
                  ),
                ],
                if (item.images.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: compact ? 64 : 58,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: item.images.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final resolved = item.images[idx].resolveUrl(
                          widget.session,
                        );
                        final size = compact ? 64.0 : 58.0;
                        return GestureDetector(
                          onTap: () =>
                              _showImagePreview(context, widget.session, resolved),
                          child: Container(
                            width: size,
                            height: size,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: t.border, width: 0.7),
                              color: t.surfaceSubtle,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.network(
                              resolved,
                              fit: BoxFit.cover,
                              headers: {
                                'Authorization': 'Bearer ${widget.session.token}',
                              },
                              errorBuilder: (_, _, _) => Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                  color: t.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                if (item.officialReply.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: t.brandSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.brandBorder, width: 0.6),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(width: 3, color: t.brandSolid),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: RichText(
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                text: TextSpan(
                                  style: TextStyle(
                                    fontSize: 12.2,
                                    height: 1.45,
                                    color: t.inkSecondary,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: '官方回复  ',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: t.brand,
                                      ),
                                    ),
                                    TextSpan(text: item.officialReply),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Divider(height: 1, color: t.border),
                const SizedBox(height: 10),
                // 底部信息与互动区（Flexible/Expanded 避免长部门名溢出）
                Row(
                  children: [
                    _initialAvatar(item.creatorName, t, size: compact ? 24 : 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: compact
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  creatorLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: t.inkSecondary,
                                    height: 1.2,
                                  ),
                                ),
                                if (item.createdAt.isNotEmpty) ...[
                                  const SizedBox(height: 1),
                                  Text(
                                    item.createdAt,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: t.inkMuted,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ],
                            )
                          : Text(
                              '$creatorLine · ${item.createdAt}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.8,
                                color: t.inkMuted,
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: t.surfaceSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 13.5,
                            color: t.inkMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${item.commentCount}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: t.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: isVoting ? null : () => _toggleVote(item),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          constraints: const BoxConstraints(minHeight: 32),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: item.hasVoted ? t.brandSolid : t.brandSoft,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: item.hasVoted
                                  ? t.brandSolid
                                  : t.brandBorder,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isVoting)
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: item.hasVoted
                                        ? Colors.white
                                        : t.brand,
                                  ),
                                )
                              else
                                Icon(
                                  item.hasVoted
                                      ? Icons.thumb_up_rounded
                                      : Icons.thumb_up_outlined,
                                  size: 13.5,
                                  color: item.hasVoted
                                      ? Colors.white
                                      : t.brand,
                                ),
                              const SizedBox(width: 4.5),
                              Text(
                                '+${item.voteCount}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: item.hasVoted
                                      ? Colors.white
                                      : t.brand,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateRequirementDialog extends StatefulWidget {
  const _CreateRequirementDialog({
    required this.session,
    required this.service,
    required this.asSheet,
  });

  final AuthSession session;
  final DunesRequirementService service;
  final bool asSheet;

  @override
  State<_CreateRequirementDialog> createState() =>
      _CreateRequirementDialogState();
}

class _CreateRequirementDialogState extends State<_CreateRequirementDialog> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _expectCtrl = TextEditingController();

  String _reqType = 'feature';
  String _module = 'workbench';
  String _priority = 'mid';
  bool _uploading = false;
  bool _submitting = false;
  final List<({DunesReqImage image, Uint8List bytes})> _images = [];

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _expectCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    if (_uploading || _images.length >= 9) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      for (final f in picked.files) {
        if (_images.length >= 9) break;
        final bytes = f.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        final uploaded = await widget.service.uploadImage(
          bytes: bytes,
          filename: f.name,
        );
        if (!mounted) return;
        setState(() => _images.add((image: uploaded, bytes: bytes)));
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '上传图片失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showDunesToast(context, '请填写需求标题', kind: DunesToastKind.error);
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.service.createRequirement(
        title: title,
        reqType: _reqType,
        module: _module,
        description: _descCtrl.text.trim(),
        expectedEffect: _expectCtrl.text.trim(),
        priority: _priority,
        source: 'manual',
        images: _images.map((e) => e.image).toList(growable: false),
      );
      if (!mounted) return;
      showDunesToast(context, '已提交至沙丘需求池');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '提交失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _fieldLabel(_ReqTheme t, String text, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: t.inkSecondary,
          ),
          children: [
            TextSpan(text: text),
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: Color(0xFFDC2626)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(_ReqTheme t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(t, '需求标题', required: true),
        TextField(
          controller: _titleCtrl,
          style: TextStyle(fontSize: 14, color: t.ink),
          decoration: t.inputDecoration(hintText: '一句话概括想要的新功能或优化点'),
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '需求类型'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final opt in kDunesReqTypeOptions)
              _selectPill(
                t,
                label: opt.label,
                color: opt.color ?? DunesColors.brandPurple,
                selected: _reqType == opt.value,
                onTap: () => setState(() => _reqType = opt.value),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '所属模块'),
        DropdownButtonFormField<String>(
          initialValue: _module,
          isExpanded: true,
          dropdownColor: t.surface,
          borderRadius: BorderRadius.circular(12),
          style: TextStyle(fontSize: 13.5, color: t.ink),
          decoration: t.inputDecoration(),
          items: kDunesReqModuleOptions
              .map(
                (e) => DropdownMenuItem(value: e.value, child: Text(e.label)),
              )
              .toList(),
          onChanged: (v) => setState(() => _module = v ?? 'other'),
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '优先级'),
        Row(
          children: [
            for (var i = 0; i < kDunesReqPriorityOptions.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _selectPill(
                  t,
                  label: kDunesReqPriorityOptions[i].label,
                  color:
                      kDunesReqPriorityOptions[i].color ??
                      const Color(0xFF6B7280),
                  selected: _priority == kDunesReqPriorityOptions[i].value,
                  centered: true,
                  onTap: () => setState(
                    () => _priority = kDunesReqPriorityOptions[i].value,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '背景与痛点'),
        TextField(
          controller: _descCtrl,
          minLines: 3,
          maxLines: 5,
          style: TextStyle(fontSize: 13.5, color: t.ink, height: 1.45),
          decoration: t.inputDecoration(hintText: '现在卡在哪、复现步骤或使用场景'),
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '期望效果'),
        TextField(
          controller: _expectCtrl,
          minLines: 2,
          maxLines: 4,
          style: TextStyle(fontSize: 13.5, color: t.ink, height: 1.45),
          decoration: t.inputDecoration(hintText: '希望改成什么样'),
        ),
        const SizedBox(height: 16),
        _fieldLabel(t, '截图附件（${_images.length}/9）'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < _images.length; i++)
              SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: t.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.memory(_images[i].bytes, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: GestureDetector(
                        onTap: () => setState(() => _images.removeAt(i)),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.2),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_images.length < 9)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _uploading ? null : _pickImages,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: t.brandSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.brandBorder, width: 1),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_uploading)
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: t.brand,
                          ),
                        )
                      else
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 22,
                          color: t.brand,
                        ),
                      const SizedBox(height: 3),
                      Text(
                        _uploading ? '上传中' : '添加截图',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: t.brand,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _selectPill(
    _ReqTheme t, {
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
    bool centered = false,
  }) {
    final resolved = t.tone(color);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          alignment: centered ? Alignment.center : null,
          decoration: BoxDecoration(
            color: selected ? t.softBg(color) : t.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? resolved : t.border,
              width: selected ? 1.2 : 0.9,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? resolved : t.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(_ReqTheme t) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        widget.asSheet ? 14 : 16,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border, width: 0.8)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 42,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.inkSecondary,
                  side: BorderSide(color: t.borderStrong),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(false),
                child: const Text(
                  '取消',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 42,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: t.brandSolid,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _submitting || _uploading ? null : _submit,
                child: Text(
                  _submitting ? '提交中...' : '提交入池',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _ReqTheme.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final height = MediaQuery.sizeOf(context).height;

    final inner = Column(
      mainAxisSize: widget.asSheet ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (widget.asSheet) ...[
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: t.borderStrong,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(18, widget.asSheet ? 10 : 16, 10, 10),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: t.brandSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.lightbulb_outline_rounded,
                  size: 17,
                  color: t.brand,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '提交沙丘需求',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
              ),
              IconButton(
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(false),
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: t.inkSecondary,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: t.border),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            physics: const BouncingScrollPhysics(),
            child: _buildBody(t),
          ),
        ),
        _buildFooter(t),
      ],
    );

    if (widget.asSheet) {
      return Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: Container(
          constraints: BoxConstraints(maxHeight: height * 0.90),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(top: false, child: inner),
        ),
      );
    }

    return Dialog(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 540, maxHeight: height * 0.88),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: inner,
        ),
      ),
    );
  }
}

class _RequirementDetailDialog extends StatefulWidget {
  const _RequirementDetailDialog({
    required this.session,
    required this.service,
    required this.reqId,
    required this.asSheet,
  });

  final AuthSession session;
  final DunesRequirementService service;
  final int reqId;
  final bool asSheet;

  @override
  State<_RequirementDetailDialog> createState() =>
      _RequirementDetailDialogState();
}

class _RequirementDetailDialogState extends State<_RequirementDetailDialog> {
  final _replyCtrl = TextEditingController();
  final _commentCtrl = TextEditingController();

  DunesRequirementDetailResult? _detail;
  bool _loading = true;
  bool _saving = false;
  bool _triaging = false;
  bool _dispatching = false;
  bool _sendingComment = false;
  bool _dirty = false;
  String _status = 'pending';
  String _priority = 'mid';
  String _targetRepo = 'both';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await widget.service.fetchDetail(widget.reqId);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _status = d.requirement.status;
        _priority = d.requirement.priority;
        _replyCtrl.text = d.requirement.officialReply;
        final plats = d.requirement.aiTriage?.platforms ?? const <String>[];
        if (plats.isNotEmpty) {
          final hasBackend = plats.contains('backend');
          final hasClient = plats.contains('app') || plats.contains('pc');
          if (hasBackend && !hasClient) {
            _targetRepo = 'backend';
          } else if (hasClient && !hasBackend) {
            _targetRepo = 'frontend';
          } else {
            _targetRepo = 'both';
          }
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '加载详情失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
      Navigator.of(context).pop(_dirty);
    }
  }

  String _moduleRepoHint(String module) {
    return switch (module) {
      'approval' =>
        '客户端 `lib/features/xflow/` & `lib/features/b1_*/`；后端 `flow-go/internal/app/xflow*`',
      'im' =>
        '客户端 `lib/features/chat/` & `lib/features/conversation/`；后端 `im-go/cmd/im-svc/`',
      'meeting' =>
        '客户端 `lib/features/meeting/`；后端 `flow-go/internal/app/meeting*`',
      'kb' => '客户端 `lib/features/kb/`；后端 `kb-go/`',
      'drive' =>
        '客户端 `lib/features/drive/` & `lib/features/docs/`；后端 `drive-go/cmd/drive-go/`',
      'tag4' =>
        '客户端 `lib/features/reconciliation/` & `lib/features/qianji/`；后端 `flow-go/internal/app/reconciliation*`',
      'turtle' =>
        '客户端 `lib/features/ai_workspace/` & `packages/kelivo/`；后端 `im-go/cmd/im-svc/turtle*` & `dunes-mcp-go/`',
      'workbench' =>
        '客户端 `lib/features/workbench/` & `lib/features/hr_performance/`；后端 `flow-go/internal/app/`',
      _ => '客户端 `/Users/wang/duneapp`；后端 `/Users/wang/dunego`',
    };
  }

  String _buildAiDevPrompt(DunesRequirementDetailResult detail) {
    final r = detail.requirement;
    final buf = StringBuffer()
      ..writeln('# 沙丘需求开发工单 #${r.id}：${r.title}')
      ..writeln()
      ..writeln(
        '- **需求类型**：${dunesReqTypeLabel(r.reqType)}｜**归属模块**：${dunesReqModuleLabel(r.module)}｜**优先级**：${dunesReqPriorityLabel(r.priority)}｜**状态**：${dunesReqStatusLabel(_status)}',
      )
      ..writeln(
        '- **提报人**：${r.creatorName}${r.creatorDepartment.isEmpty ? '' : '（${r.creatorDepartment}）'}｜**附议数**：${r.voteCount}',
      )
      ..writeln('- **参考代码位置**：${_moduleRepoHint(r.module)}')
      ..writeln()
      ..writeln('## 需求描述 / 痛点背景')
      ..writeln(r.description.trim().isEmpty ? '（未填写）' : r.description.trim());

    if (r.expectedEffect.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 预期效果')
        ..writeln(r.expectedEffect.trim());
    }
    final triage = r.aiTriage;
    if (triage != null) {
      buf
        ..writeln()
        ..writeln('## AI 分诊建议')
        ..writeln(
          '- **涉及端**：${triage.platformsLabel.isEmpty ? '待定' : triage.platformsLabel}｜**预估复杂度**：${triage.complexityLabel.isEmpty ? '待定' : triage.complexityLabel}',
        );
      if (triage.summary.isNotEmpty) {
        buf.writeln('- **落地建议**：${triage.summary}');
      }
      if (triage.acceptanceCriteria.isNotEmpty) {
        buf.writeln('- **建议验收标准**：');
        for (final ac in triage.acceptanceCriteria) {
          buf.writeln('  - $ac');
        }
      }
    }
    final reply = _replyCtrl.text.trim().isNotEmpty
        ? _replyCtrl.text.trim()
        : r.officialReply.trim();
    if (reply.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 产品拍板 / 官方说明')
        ..writeln(reply);
    }
    if (detail.comments.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 补充讨论与附议场景（${detail.comments.length} 条）');
      for (final c in detail.comments) {
        buf.writeln('- **${c.userName}**（${c.createdAt}）：${c.content.trim()}');
      }
    }
    final imageUrls = <String>[
      for (final img in r.images)
        if (img.resolveUrl(widget.session).isNotEmpty)
          img.resolveUrl(widget.session),
      for (final c in detail.comments)
        for (final img in c.images)
          if (img.resolveUrl(widget.session).isNotEmpty)
            img.resolveUrl(widget.session),
    ];
    if (imageUrls.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 附图链接');
      for (final u in imageUrls) {
        buf.writeln('- $u');
      }
    }
    buf
      ..writeln()
      ..writeln('## 开发执行要求')
      ..writeln('1. 先检查对应模块现有实现与权限/边界逻辑，不破坏现有功能；')
      ..writeln('2. 完成前后端（如涉及）最小必要改动；')
      ..writeln('3. 补齐并运行相关单测与静态检查（`go test` / `dart analyze`），输出改动清单与部署提醒。');
    return buf.toString();
  }

  Future<void> _copyAiDevPrompt() async {
    final d = _detail;
    if (d == null) return;
    await Clipboard.setData(ClipboardData(text: _buildAiDevPrompt(d)));
    if (!mounted) return;
    showDunesToast(context, '已复制 AI 开发提示词，可直接粘贴给开发助手执行');
  }

  Future<void> _runAiTriage() async {
    if (_triaging) return;
    setState(() => _triaging = true);
    try {
      await widget.service.triage(widget.reqId);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, 'AI 分诊打标已更新');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          'AI 分诊失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _triaging = false);
    }
  }

  Future<void> _dispatchToAiDev() async {
    if (_dispatching) return;
    final t = _ReqTheme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          '派发给 AI 自动研发',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.ink),
        ),
        content: Text(
          '将创建一条 AI 研发工单（目标仓库：${_targetRepo == 'backend' ? '仅后端' : _targetRepo == 'frontend' ? '仅客户端' : '前后端全栈'}）。\n'
          'Runner 会在独立特性分支 feat/req-${widget.reqId} 上修改代码并跑检查，不会直接改动 main 分支，完成后会通过 IM 通知你审阅合并。',
          style: TextStyle(fontSize: 13.5, height: 1.5, color: t.inkSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('取消', style: TextStyle(color: t.inkSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: t.brandSolid,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认派发'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _dispatching = true);
    try {
      await widget.service.dispatchDev(widget.reqId, targetRepo: _targetRepo);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, '已派发 AI 研发任务，等待 Runner 拉取执行');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '派发失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _dispatching = false);
    }
  }

  Future<void> _cancelAiDev() async {
    if (_dispatching) return;
    setState(() => _dispatching = true);
    try {
      await widget.service.cancelDev(widget.reqId);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, '已取消 AI 研发任务');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '取消失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _dispatching = false);
    }
  }

  Future<void> _saveAdminChanges() async {
    setState(() => _saving = true);
    try {
      await widget.service.updateRequirement(
        widget.reqId,
        status: _status,
        priority: _priority,
        officialReply: _replyCtrl.text.trim(),
      );
      _dirty = true;
      await _load();
      if (!mounted) return;
      showDunesToast(context, '已保存状态与回复');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '保存失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty || _sendingComment) return;
    setState(() => _sendingComment = true);
    try {
      await widget.service.addComment(widget.reqId, content: text);
      _commentCtrl.clear();
      _dirty = true;
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '发送失败：${e.toString().replaceFirst('Exception: ', '')}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _sendingComment = false);
    }
  }

  Widget _sectionCard(_ReqTheme t, {required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border, width: 0.9),
      ),
      child: child,
    );
  }

  Widget _buildAiTriageSection(_ReqTheme t, DunesRequirementItem r) {
    final triage = r.aiTriage;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: t.brandSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.brandBorder, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: t.brand),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI 自动分诊',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.brand,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _triaging ? null : _runAiTriage,
                style: TextButton.styleFrom(
                  foregroundColor: t.brand,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: _triaging
                    ? SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: t.brand,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 14),
                label: Text(
                  _triaging
                      ? '分诊中...'
                      : (triage == null ? '立即 AI 分诊' : '重新分诊'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (triage == null)
            Text(
              '尚未生成分诊结果，点击右上角「立即 AI 分诊」可自动评估涉及端、复杂度与验收标准。',
              style: TextStyle(fontSize: 12.2, color: t.inkSecondary, height: 1.45),
            )
          else ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (triage.platformsLabel.isNotEmpty)
                  _reqBadge(
                    t,
                    '端别：${triage.platformsLabel}',
                    const Color(0xFF0F766E),
                    outlined: true,
                  ),
                if (triage.complexityLabel.isNotEmpty)
                  _reqBadge(
                    t,
                    '复杂度：${triage.complexityLabel}',
                    triage.complexityColor,
                    outlined: true,
                  ),
                if (triage.suggestedModule.isNotEmpty)
                  _reqBadge(
                    t,
                    '建议模块：${dunesReqModuleLabel(triage.suggestedModule)}',
                    const Color(0xFF475569),
                    outlined: true,
                  ),
              ],
            ),
            if (triage.summary.isNotEmpty) ...[
              const SizedBox(height: 9),
              Text(
                triage.summary,
                style: TextStyle(fontSize: 12.8, height: 1.5, color: t.ink),
              ),
            ],
            if (triage.acceptanceCriteria.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final ac in triage.acceptanceCriteria)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '• ',
                        style: TextStyle(fontSize: 12.2, color: t.brand),
                      ),
                      Expanded(
                        child: Text(
                          ac,
                          style: TextStyle(
                            fontSize: 12.2,
                            color: t.inkSecondary,
                            height: 1.42,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildAiDevDispatchSection(
    _ReqTheme t,
    DunesRequirementDetailResult d,
    bool compact,
  ) {
    final latest = d.devJobs.isNotEmpty ? d.devJobs.first : null;
    final hasActive = latest != null && latest.isActive;
    final canRetry =
        latest != null &&
        (latest.status == 'failed' || latest.status == 'cancelled');
    final runner = d.runnerStatus;

    final repoDropdown = DropdownButtonFormField<String>(
      initialValue: _targetRepo,
      isExpanded: true,
      dropdownColor: t.surface,
      borderRadius: BorderRadius.circular(12),
      style: TextStyle(fontSize: 13, color: t.ink),
      decoration: t.inputDecoration(labelText: '目标仓库'),
      items: const [
        DropdownMenuItem(value: 'both', child: Text('前后端全栈')),
        DropdownMenuItem(value: 'backend', child: Text('仅后端 (dunego)')),
        DropdownMenuItem(value: 'frontend', child: Text('仅客户端 (duneapp)')),
      ],
      onChanged: hasActive
          ? null
          : (v) => setState(() => _targetRepo = v ?? 'both'),
    );

    final actionBtn = hasActive
        ? SizedBox(
            height: 40,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: t.teal,
                side: BorderSide(color: t.tealBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: _dispatching ? null : _cancelAiDev,
              child: const Text('取消派发'),
            ),
          )
        : SizedBox(
            height: 40,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: _dispatching ? null : _dispatchToAiDev,
              icon: Icon(
                canRetry ? Icons.refresh_rounded : Icons.play_arrow_rounded,
                size: 17,
              ),
              label: Text(
                _dispatching
                    ? '派发中...'
                    : (canRetry ? '重试派发' : '派发 AI 研发'),
              ),
            ),
          );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: t.tealSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.tealBorder, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.rocket_launch_outlined, size: 15.5, color: t.teal),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  compact ? 'AI 自动研发派发' : 'AI 自动研发派发（独立分支 + PR 审阅）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.teal,
                  ),
                ),
              ),
              if (latest != null) ...[
                const SizedBox(width: 8),
                _reqBadge(t, latest.statusLabel, latest.statusColor, dot: true),
              ],
            ],
          ),
          if (runner != null && runner.hint.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: runner.online
                        ? const Color(0xFF059669)
                        : const Color(0xFFD97706),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    runner.hint,
                    style: TextStyle(
                      fontSize: 11.8,
                      color: t.tone(
                        runner.online
                            ? const Color(0xFF059669)
                            : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (compact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                repoDropdown,
                const SizedBox(height: 8),
                actionBtn,
              ],
            )
          else
            Row(
              children: [
                Expanded(child: repoDropdown),
                const SizedBox(width: 10),
                actionBtn,
              ],
            ),
          if (latest != null) ...[
            const SizedBox(height: 10),
            Text(
              '工单 #${latest.id} · ${latest.targetRepoLabel} · 分支 ${latest.branchName} · 派发人 ${latest.createdByName} (${latest.createdAt})',
              style: TextStyle(fontSize: 11.8, color: t.inkSecondary, height: 1.4),
            ),
            if (latest.prUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: latest.prUrl));
                  if (mounted) showDunesToast(context, '已复制 PR / 分支对比链接');
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 16,
                        color: t.tone(const Color(0xFF2563EB)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          latest.prUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: t.tone(const Color(0xFF2563EB)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.copy_rounded, size: 14, color: t.inkMuted),
                    ],
                  ),
                ),
              ),
            ],
            if (latest.summary.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                latest.summary,
                style: TextStyle(
                  fontSize: 12.2,
                  color: t.inkSecondary,
                  height: 1.48,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildDetailScrollContent(
    _ReqTheme t,
    DunesRequirementDetailResult d,
    bool compact,
  ) {
    final r = d.requirement;
    final creatorLine = r.creatorDepartment.isNotEmpty
        ? '${r.creatorName} · ${r.creatorDepartment}'
        : r.creatorName;
    final hasMainText =
        r.description.isNotEmpty ||
        r.expectedEffect.isNotEmpty ||
        r.images.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _reqBadge(
              t,
              dunesReqStatusLabel(r.status),
              dunesReqStatusColor(r.status),
              dot: true,
            ),
            _reqBadge(
              t,
              dunesReqTypeLabel(r.reqType),
              dunesReqTypeColor(r.reqType),
            ),
            _reqBadge(
              t,
              dunesReqModuleLabel(r.module),
              const Color(0xFF475569),
            ),
            _reqBadge(
              t,
              '${dunesReqPriorityLabel(r.priority)}优',
              dunesReqPriorityColor(r.priority),
              icon: Icons.flag_rounded,
            ),
            if (r.source == 'turtle')
              _reqBadge(
                t,
                'Turtle 提报',
                DunesColors.brandPurple,
                icon: Icons.auto_awesome_rounded,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _initialAvatar(r.creatorName, t, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$creatorLine · ${r.createdAt}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: t.inkMuted, height: 1.35),
              ),
            ),
          ],
        ),
        if (hasMainText) ...[
          const SizedBox(height: 14),
          _sectionCard(
            t,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (r.description.isNotEmpty) ...[
                  Text(
                    '背景与痛点',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: t.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    r.description,
                    style: TextStyle(fontSize: 13.5, height: 1.55, color: t.ink),
                  ),
                ],
                if (r.expectedEffect.isNotEmpty) ...[
                  if (r.description.isNotEmpty) const SizedBox(height: 12),
                  Text(
                    '期望效果',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: t.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    r.expectedEffect,
                    style: TextStyle(fontSize: 13.5, height: 1.55, color: t.ink),
                  ),
                ],
                if (r.images.isNotEmpty) ...[
                  if (r.description.isNotEmpty || r.expectedEffect.isNotEmpty)
                    const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: r.images.map((img) {
                      final url = img.resolveUrl(widget.session);
                      return GestureDetector(
                        onTap: () =>
                            _showImagePreview(context, widget.session, url),
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: t.border),
                            color: t.surfaceSubtle,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.network(
                            url,
                            fit: BoxFit.cover,
                            headers: {
                              'Authorization': 'Bearer ${widget.session.token}',
                            },
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                size: 22,
                                color: t.inkMuted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _buildAiTriageSection(t, r),
        const SizedBox(height: 12),
        _buildAiDevDispatchSection(t, d, compact),
        const SizedBox(height: 12),
        _sectionCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '处理状态与官方回复',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _status,
                      isExpanded: true,
                      dropdownColor: t.surface,
                      borderRadius: BorderRadius.circular(12),
                      style: TextStyle(fontSize: 13, color: t.ink),
                      decoration: t.inputDecoration(labelText: '状态'),
                      items: kDunesReqStatusOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.value,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _status = v ?? _status),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _priority,
                      isExpanded: true,
                      dropdownColor: t.surface,
                      borderRadius: BorderRadius.circular(12),
                      style: TextStyle(fontSize: 13, color: t.ink),
                      decoration: t.inputDecoration(labelText: '优先级'),
                      items: kDunesReqPriorityOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.value,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setState(() => _priority = v ?? _priority),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _replyCtrl,
                minLines: 2,
                maxLines: 4,
                style: TextStyle(fontSize: 13.5, color: t.ink, height: 1.45),
                decoration: t.inputDecoration(
                  labelText: '官方回复 / 排期说明',
                  hintText: '补充处理计划、版本排期或说明',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: t.brand,
                      side: BorderSide(color: t.brandBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _copyAiDevPrompt,
                    icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: const Text('复制 AI 开发提示词'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: t.brandSolid,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    onPressed: _saving ? null : _saveAdminChanges,
                    child: Text(_saving ? '保存中...' : '保存处理结果'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              '补充说明与讨论',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: t.border),
              ),
              child: Text(
                '${d.comments.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: t.inkMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (d.comments.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.border, width: 0.8),
            ),
            child: Text(
              '暂无评论，欢迎在下方补充使用场景或跟进备注',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: t.inkMuted),
            ),
          )
        else
          for (final c in d.comments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.border, width: 0.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _initialAvatar(c.userName, t, size: 22),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            c.userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          c.createdAt,
                          style: TextStyle(fontSize: 11, color: t.inkMuted),
                        ),
                      ],
                    ),
                    if (c.content.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        c.content,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.48,
                          color: t.inkSecondary,
                        ),
                      ),
                    ],
                    if (c.images.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: c.images.map((img) {
                          final url = img.resolveUrl(widget.session);
                          return GestureDetector(
                            onTap: () => _showImagePreview(
                              context,
                              widget.session,
                              url,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                url,
                                width: 68,
                                height: 68,
                                fit: BoxFit.cover,
                                headers: {
                                  'Authorization':
                                      'Bearer ${widget.session.token}',
                                },
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildCommentComposer(_ReqTheme t) {
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, widget.asSheet ? 12 : 14),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border, width: 0.8)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _commentCtrl,
              textInputAction: TextInputAction.send,
              style: TextStyle(fontSize: 13.5, color: t.ink),
              decoration: t.inputDecoration(
                hintText: '补充使用场景或跟进备注...',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              onSubmitted: (_) => _sendComment(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 40,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: t.brandSolid,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _sendingComment ? null : _sendComment,
              child: _sendingComment
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      '发送',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _ReqTheme.of(context);
    final d = _detail;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final height = MediaQuery.sizeOf(context).height;
    final compact = widget.asSheet;

    final inner = Column(
      children: [
        if (compact) ...[
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: t.borderStrong,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
        Container(
          color: t.surface,
          padding: EdgeInsets.fromLTRB(16, compact ? 10 : 14, 8, 10),
          child: Row(
            children: [
              if (d != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: t.surfaceSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '#${d.requirement.id}',
                    style: DunesTypography.mono(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: t.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  d == null ? '需求详情' : d.requirement.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    height: 1.3,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(_dirty),
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: t.inkSecondary,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: t.border),
        Expanded(
          child: ColoredBox(
            color: t.pageBg,
            child: _loading || d == null
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: t.brand,
                    ),
                  )
                : SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
                    child: _buildDetailScrollContent(t, d, compact),
                  ),
          ),
        ),
        if (!_loading && d != null) _buildCommentComposer(t),
      ],
    );

    if (compact) {
      return Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: Container(
          height: height * 0.92,
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(top: false, child: inner),
        ),
      );
    }

    return Dialog(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 620, maxHeight: height * 0.88),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: inner,
        ),
      ),
    );
  }
}
