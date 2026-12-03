import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_theme.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 › 运营 › 日清月结：横滑表格的外壳 + 整表缩放（2026-12-03）
//
//   · 左右还有没露出来的列时，边上出一条渐隐，提示可以横滑；
//   · 已经滑到最左还继续往右拉，就当成「右滑返回」交给 onEdgeBack。
//     表格会把横向手势吃掉，不这样做，在表格上右滑永远退不出去；
//   · 整表：全屏打开整张表，双指缩放、拖动看（Excel 里「手机可以展示整体图，
//     后面显示不全可以拉动可以缩放」）。
// ════════════════════════════════════════════════════════════════════════

/// 日清月结里能拖的设备：桌面上用鼠标拖也能滑（Flutter 默认鼠标拖不动列表）。
const Set<PointerDeviceKind> kLighthouseDragDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.mouse,
  PointerDeviceKind.trackpad,
  PointerDeviceKind.stylus,
  PointerDeviceKind.unknown,
};

class LighthouseHScroll extends StatefulWidget {
  const LighthouseHScroll({
    super.key,
    required this.child,
    this.onEdgeBack,
    this.fadeColor = Colors.white,
  });

  final Widget child;
  final VoidCallback? onEdgeBack;
  final Color fadeColor;

  @override
  State<LighthouseHScroll> createState() => _LighthouseHScrollState();
}

class _LighthouseHScrollState extends State<LighthouseHScroll> {
  final ScrollController _ctl = ScrollController();
  bool _moreLeft = false;
  bool _moreRight = false;

  /// 滑到最左以后继续往右拉了多少（逻辑像素）。
  double _pull = 0;

  @override
  void initState() {
    super.initState();
    _ctl.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted || !_ctl.hasClients || !_ctl.position.hasContentDimensions) return;
    final p = _ctl.position;
    final left = p.pixels > p.minScrollExtent + 1;
    final right = p.pixels < p.maxScrollExtent - 1;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || widget.onEdgeBack == null) return false;
    if (n is ScrollStartNotification) {
      _pull = 0;
    } else if (n is OverscrollNotification) {
      // 手指往右拉、内容已在最左：overscroll 为负。
      if (n.dragDetails != null && n.overscroll < 0) _pull += -n.overscroll;
    } else if (n is ScrollUpdateNotification) {
      if (n.dragDetails != null && (n.scrollDelta ?? 0) > 0) _pull = 0;
    } else if (n is ScrollEndNotification) {
      final v = n.dragDetails?.primaryVelocity ?? 0;
      final back = _pull > 72 || (_pull > 24 && v > 500);
      _pull = 0;
      if (back) widget.onEdgeBack!();
    }
    return false;
  }

  Widget _fade({required bool left}) => Positioned(
    top: 0,
    bottom: 0,
    left: left ? 0 : null,
    right: left ? null : 0,
    width: 18,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: [widget.fadeColor, widget.fadeColor.withAlpha(0)],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(dragDevices: kLighthouseDragDevices),
              child: SingleChildScrollView(
                controller: _ctl,
                scrollDirection: Axis.horizontal,
                // Clamping：到边以后才会发 OverscrollNotification，iOS 默认的回弹不发。
                physics: const ClampingScrollPhysics(),
                child: widget.child,
              ),
            ),
            if (_moreLeft) _fade(left: true),
            if (_moreRight) _fade(left: false),
          ],
        ),
      ),
    );
  }
}

/// 全屏整表：双指缩放、拖动。[table] 每次打开时现做，不能带横滑（整张铺开）。
Future<void> showLighthouseTableZoom({
  required BuildContext context,
  required String title,
  required Widget Function() table,
}) {
  return showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (ctx) {
      final ink = DunesColors.resolve(ctx, const Color(0xFF1F1B2D));
      final mute = DunesColors.resolve(ctx, const Color(0xFF6E6880));
      return Dialog.fullscreen(
        backgroundColor: DunesColors.resolve(ctx, const Color(0xFFF6F5FA), role: DunesColorRole.surface),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded, color: ink),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LhTypography.sans(context: ctx, size: 15, weight: FontWeight.w700, color: ink),
                      ),
                    ),
                    Text(
                      '双指缩放 · 拖动查看',
                      style: LhTypography.sans(context: ctx, size: 11.5, color: mute),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _ZoomBody(table: table),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ZoomBody extends StatefulWidget {
  const _ZoomBody({required this.table});

  final Widget Function() table;

  @override
  State<_ZoomBody> createState() => _ZoomBodyState();
}

class _ZoomBodyState extends State<_ZoomBody> {
  final TransformationController _ctl = TransformationController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: InteractiveViewer(
            transformationController: _ctl,
            constrained: false,
            minScale: 0.35,
            maxScale: 3,
            boundaryMargin: const EdgeInsets.all(80),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: widget.table(),
            ),
          ),
        ),
        Positioned(
          right: 14,
          bottom: 14,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: '还原',
            onPressed: () => _ctl.value = Matrix4.identity(),
            child: const Icon(Icons.fit_screen_rounded),
          ),
        ),
      ],
    );
  }
}
