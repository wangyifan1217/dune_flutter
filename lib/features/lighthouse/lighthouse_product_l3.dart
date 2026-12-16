import 'package:flutter/material.dart';
import 'package:dunes_app/core/theme/dunes_theme.dart';
import 'lighthouse_supply_name.dart';

// 灯塔 · 产品三级分类（category_l3_name）
//
// 灯塔产品深浅不一：多数产品二级就是叶子，少数（如「会员套餐点播 › 出行金」）
// 才有三级。后端只在二级下存在真正的三级时下发：
//   · 一级账本产品行 `children`：该二级下的三级行（含兜底「未细分」）；
//   · 二级详情 `productL3`：同一批三级，作为「三级」子维；
//   · 供给 / 渠道 / 人效二级页「产品」子维、三级交叉页产品列表里的二级产品行
//     同样带 `children`；供给 / 渠道二级页里的三级还能点进 `product_drill`
//     的三级交叉节点（key 与三级详情同格式）。
// 三级详情复用二级详情整页（供给 / 渠道 / 项目 / 人效），key 形如
// 「出行金::运营商 › 会员套餐点播」—— 与 lighthouse-go product_l3.go 同口径。

/// 三级详情 key 里一级与二级之间的分隔符（与后端 productL3KeySep 一致）。
const String lighthouseProductL3Sep = ' › ';

/// 二级下没挂三级那部分数据的展示名（与后端 ProductL3Unassigned 一致）。
const String lighthouseProductL3Unassigned = '未细分';

/// 二级详情里「三级」子维的 key。
const String lighthouseProductL3SubTab = 'productL3';

/// 一级账本产品行下发的三级行；没有三级时返回空列表。
List<Map<String, dynamic>> lighthouseProductL3Children(
  Map<String, dynamic> row,
) {
  final raw = row['children'];
  if (raw is! List) return const <Map<String, dynamic>>[];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .where((e) => (e['name']?.toString().trim() ?? '').isNotEmpty)
      .toList();
}

/// 「真正的」三级个数：不含兜底「未细分」。
int lighthouseProductL3RealCount(List<Map<String, dynamic>> children) {
  return children
      .where((c) => c['name']?.toString() != lighthouseProductL3Unassigned)
      .length;
}

/// 折叠条上的预览名：前 [max] 个真正的三级，用「、」连起来。
String lighthouseProductL3Preview(
  List<Map<String, dynamic>> children, {
  int max = 3,
}) {
  final names = <String>[
    for (final c in children)
      if (c['name']?.toString() != lighthouseProductL3Unassigned)
        c['name']?.toString() ?? '',
  ].where((n) => n.isNotEmpty).toList();
  if (names.isEmpty) return '';
  final head = names.take(max).join('、');
  return names.length > max ? '$head 等' : head;
}

/// 组三级详情 key。
String lighthouseProductL3DetailKey({
  required String l3,
  required String l1,
  required String l2,
}) {
  return '${l3.trim()}::${l1.trim()}$lighthouseProductL3Sep${l2.trim()}';
}

/// 拆三级详情 key；普通二级 key（name::一级）返回 null。
({String l3, String l1, String l2})? lighthouseParseProductL3Key(String key) {
  final idx = key.indexOf('::');
  if (idx <= 0) return null;
  final l3 = key.substring(0, idx).trim();
  final group = key.substring(idx + 2);
  final sep = group.indexOf(lighthouseProductL3Sep);
  if (l3.isEmpty || sep < 0) return null;
  final l1 = group.substring(0, sep).trim();
  final l2 = group.substring(sep + lighthouseProductL3Sep.length).trim();
  if (l2.isEmpty) return null;
  return (l3: l3, l1: l1, l2: l2);
}

/// 一级账本查找：名称 / 分类命中，或任一三级名称命中。
bool lighthouseLedgerRowMatchesSearch(Map<String, dynamic> row, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final name = (row['name']?.toString() ?? '').toLowerCase();
  final group = (row['group']?.toString() ?? '').toLowerCase();
  if (name.contains(q) || group.contains(q)) return true;
  // 2026-12-16 · 供给显示成「广东中石油」：搜这个名字也要找得到。
  final shown = lighthouseSupplyDisplayName(
    row['name']?.toString() ?? '',
    row['group']?.toString() ?? '',
  ).toLowerCase();
  if (shown.contains(q)) return true;
  return lighthouseProductL3ChildMatchesSearch(row, q);
}

/// 查找词是否命中了这一行的某个三级（用于自动展开三级）。
bool lighthouseProductL3ChildMatchesSearch(
  Map<String, dynamic> row,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return false;
  for (final c in lighthouseProductL3Children(row)) {
    if ((c['name']?.toString() ?? '').toLowerCase().contains(q)) return true;
  }
  return false;
}

/// 把三级行整理成账本可直接渲染的行：带上 isChild / parent / 一级 group。
List<Map<String, dynamic>> lighthouseProductL3LedgerRows(
  Map<String, dynamic> parent,
) {
  final parentName = parent['name']?.toString() ?? '';
  final parentGroup = parent['group']?.toString() ?? '';
  final out = <Map<String, dynamic>>[];
  for (final c in lighthouseProductL3Children(parent)) {
    c['isChild'] = true;
    if ((c['parent']?.toString() ?? '').isEmpty) c['parent'] = parentName;
    if ((c['group']?.toString() ?? '').isEmpty) c['group'] = parentGroup;
    out.add(c);
  }
  return out;
}

/// 细分子卡底：业务线色薄薄铺一层，和一级白卡分开。
Color lighthouseProductL3ChildFill(Color groupColor, {BuildContext? context}) =>
    _productL3Blend(
      groupColor,
      22,
      const Color(0xFFF7F3FC),
      context,
      DunesColorRole.surface,
    );

/// 鼠标经过细分子卡时再加一层业务色，给出克制但清楚的定位反馈。
Color lighthouseProductL3ChildHoverFill(
  Color groupColor, {
  BuildContext? context,
}) => _productL3Blend(
  groupColor,
  38,
  const Color(0xFFF7F3FC),
  context,
  DunesColorRole.surface,
);

/// 细分子卡描边：比一级 hairline 更饱和，扫一眼能认出是挂下来的。
Color lighthouseProductL3ChildBorder(
  Color groupColor, {
  BuildContext? context,
}) => _productL3Blend(
  groupColor,
  110,
  const Color(0xFFD9D0F0),
  context,
  DunesColorRole.border,
);

/// 悬停描边比静止态更清楚，但不做高饱和整圈描边。
Color lighthouseProductL3ChildHoverBorder(
  Color groupColor, {
  BuildContext? context,
}) => _productL3Blend(
  groupColor,
  150,
  const Color(0xFFD9D0F0),
  context,
  DunesColorRole.border,
);

Color _productL3Blend(
  Color groupColor,
  int alpha,
  Color base,
  BuildContext? context,
  DunesColorRole role,
) {
  // 先适配底色再叠业务色，保留细分层级及悬停反馈，避免合成色漏过主题。
  final themedBase = context == null
      ? base
      : DunesColors.resolve(context, base, role: role);
  final tint = context != null && role == DunesColorRole.border
      ? DunesColors.resolve(context, groupColor)
      : groupColor;
  return Color.alphaBlend(tint.withAlpha(alpha), themedBase);
}

/// 细分子卡左侧色轨宽度。
const double lighthouseProductL3ChildRailWidth = 3.5;

/// 只重建鼠标所在的细分控件，避免经过一张子卡时重建整页账本。
class LhProductL3HoverRegion extends StatefulWidget {
  const LhProductL3HoverRegion({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.basic,
  });

  final Widget Function(bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<LhProductL3HoverRegion> createState() => _LhProductL3HoverRegionState();
}

class _LhProductL3HoverRegionState extends State<LhProductL3HoverRegion> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: widget.builder(_hovered),
    );
  }
}

/// 名字前的实心「↳」章：白箭头压在业务线色上，不再用淡线标。
class LhProductL3BranchMark extends StatelessWidget {
  const LhProductL3BranchMark({super.key, required this.color, this.size = 18});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.28;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(
                color,
                DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
                0.2,
              )!,
              color,
              Color.lerp(
                color,
                DunesColors.resolve(
                  context,
                  const Color(0xFF1F2421),
                  role: DunesColorRole.surface,
                ),
                0.16,
              )!,
            ],
            stops: const [0, 0.52, 1],
          ),
          boxShadow: [
            BoxShadow(
              color: color.withAlpha(88),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _LhProductL3HatchPainter()),
              Center(
                child: Icon(
                  Icons.subdirectory_arrow_right_rounded,
                  size: size * 0.78,
                  color: DunesColors.resolve(context, Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 子卡左侧一条业务色轨，和名字前的章是同一套花色。
class LhProductL3ChildShell extends StatelessWidget {
  const LhProductL3ChildShell({
    super.key,
    required this.active,
    required this.color,
    required this.child,
  });

  final bool active;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    // 账本卡片里外层是 Column，高度不封顶。Row + stretch 会把色轨约束成
    // h=Infinity，直接把整页打穿。用 Stack 跟着内容长，色轨贴左侧拉满。
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: lighthouseProductL3ChildRailWidth,
          ),
          child: child,
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: SizedBox(
            width: lighthouseProductL3ChildRailWidth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(
                      color,
                      DunesColors.resolve(
                        context,
                        Colors.white,
                        role: DunesColorRole.surface,
                      ),
                      0.18,
                    )!,
                    color,
                    Color.lerp(
                      color,
                      DunesColors.resolve(
                        context,
                        const Color(0xFF1F2421),
                        role: DunesColorRole.surface,
                      ),
                      0.12,
                    )!,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LhProductL3HatchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF).withAlpha(46)
      ..strokeWidth = 2.1
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(-2, size.height * 0.58),
      Offset(size.width * 0.72, -2),
      paint,
    );
    canvas.drawLine(
      Offset(-2, size.height * 0.92),
      Offset(size.width, size.height * 0.08),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
