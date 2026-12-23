import 'dart:math' as math;

/// 沙丘排布：纯计算，不依赖 Flutter 组件，方便单测。
///
/// 一粒沙 = 一个人（公司 / 团队视角）或一件事（个人视角）。
/// 每种排法都把沙粒堆成上窄下宽的小丘，粒子大小按宽度和人数自动算，
/// 手机和桌面用同一套逻辑。

/// 沙丘的三种排法。
enum Tag4DuneArrange {
  score('按综合分'),
  grade('按档位'),
  group('按小组');

  const Tag4DuneArrange(this.label);

  final String label;
}

/// 参与排布的一粒沙。
class DuneGrain {
  const DuneGrain({
    required this.id,
    this.score,
    this.grade = '',
    this.groupId = 0,
  });

  final String id;

  /// 四维综合分；没有有效样本时为 null，单独成堆，不按 0 分处理。
  final int? score;
  final String grade;
  final int groupId;
}

/// 沙粒的位置：左上角坐标 + 边长（逻辑像素）。
class DuneSlot {
  const DuneSlot(this.x, this.y, this.size);

  final double x;
  final double y;
  final double size;

  double get centerX => x + size / 2;
  double get centerY => y + size / 2;
}

class DuneGround {
  const DuneGround(this.x, this.y, this.width);

  final double x;
  final double y;
  final double width;
}

/// 小丘下方的可点标签（组名、档位、月份）。
class DuneLabel {
  const DuneLabel({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.x,
    required this.y,
    required this.width,
  });

  final String key;
  final String title;
  final String subtitle;
  final double x;
  final double y;
  final double width;
}

class DuneTick {
  const DuneTick(this.x, this.y, this.text);

  final double x;
  final double y;
  final String text;
}

class DuneScene {
  const DuneScene({
    required this.width,
    required this.height,
    required this.slots,
    this.grounds = const [],
    this.labels = const [],
    this.ticks = const [],
  });

  final double width;
  final double height;
  final Map<String, DuneSlot> slots;
  final List<DuneGround> grounds;
  final List<DuneLabel> labels;
  final List<DuneTick> ticks;
}

/// 小丘 / 档位 / 月份的一堆。
class DunePile {
  const DunePile({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.grainIds,
  });

  final String key;
  final String title;
  final String subtitle;

  /// 从堆顶到堆底的顺序。
  final List<String> grainIds;
}

/// 顶部留给星空和月亮的空白。
const double kDuneSky = 44;

/// 标签区高度（两行小字）。
const double kDuneLabelHeight = 40;

/// 沙粒边长占格子的比例，剩下是缝隙。
const double kDuneGrainFill = 0.92;

/// 把 [count] 粒沙堆成底宽 [base] 的小丘，返回自上而下每行几粒。
List<int> duneHeapRows(int count, int base) {
  if (count <= 0) return const [];
  final width = math.max(1, base);
  final rows = <int>[];
  var total = 0;
  for (var k = 1; total < count; k++) {
    final row = math.min(k, width);
    rows.add(row);
    total += row;
  }
  // 多出来的从堆顶削掉，保证底层是满的。
  var extra = total - count;
  while (extra > 0) {
    if (rows.first <= extra) {
      extra -= rows.removeAt(0);
    } else {
      rows[0] -= extra;
      extra = 0;
    }
  }
  return rows;
}

/// 在给定宽高里，让最高的一堆（[tallest] 粒）放得下的最大格子。
({int base, double pitch}) fitDuneHeap({
  required double cellWidth,
  required double maxHeight,
  required int tallest,
  required double maxPitch,
}) {
  var best = (base: 1, pitch: 0.0);
  final limit = math.max(1, math.min(tallest, 24));
  for (var base = 1; base <= limit; base++) {
    final rows = math.max(1, duneHeapRows(tallest, base).length);
    final pitch = math.min(
      maxPitch,
      math.min(cellWidth / base, maxHeight / rows),
    );
    // 同样大小时取更宽的底，堆出来更像沙丘。
    if (pitch >= best.pitch - 0.01) best = (base: base, pitch: pitch);
  }
  return best;
}

void _placeHeap(
  Map<String, DuneSlot> out,
  List<String> ids, {
  required double centerX,
  required double groundY,
  required int base,
  required double pitch,
}) {
  final rows = duneHeapRows(ids.length, base);
  final size = pitch * kDuneGrainFill;
  final gap = (pitch - size) / 2;
  var index = 0;
  for (var r = 0; r < rows.length; r++) {
    final count = rows[r];
    final left = centerX - count * pitch / 2;
    final top = groundY - (rows.length - r) * pitch;
    for (var c = 0; c < count; c++) {
      out[ids[index++]] = DuneSlot(
        left + c * pitch + gap,
        top + gap,
        size,
      );
    }
  }
}

/// 综合分从高到低；同分按 id 稳定排序，没有分的排最后。
int compareDuneScore(DuneGrain a, DuneGrain b) {
  final left = a.score ?? -1;
  final right = b.score ?? -1;
  return right != left ? right.compareTo(left) : a.id.compareTo(b.id);
}

/// 按综合分：横轴是分数，越靠右越高，每个分数段堆一列。
/// 分段宽度在 2 / 5 / 10 分里挑，取沙粒能画得最大的那种。
/// 个别特别低的分数并进最左一段（标「以下」），免得把整座丘挤小。
DuneScene buildScoreDune(
  List<DuneGrain> grains, {
  required double width,
  required double sandHeight,
  required double maxPitch,
}) {
  final scored = grains.where((g) => g.score != null).toList()
    ..sort(compareDuneScore);
  final unscored = grains.where((g) => g.score == null).toList();
  final groundY = kDuneSky + sandHeight;
  final slots = <String, DuneSlot>{};
  final ticks = <DuneTick>[];

  if (grains.isNotEmpty) {
    final hasPending = unscored.isNotEmpty;
    ({
      int step,
      int from,
      int bins,
      int base,
      double pitch,
      double cell,
      Map<int, List<String>> piles,
    })?
    best;
    for (final step in const [2, 5, 10]) {
      final lowest = scored.isEmpty
          ? 0
          : scored[((scored.length - 1) * 0.96).floor()].score!;
      final highest = scored.isEmpty ? 0 : scored.first.score!;
      final from = lowest ~/ step * step;
      final bins = scored.isEmpty ? 0 : (highest - from) ~/ step + 1;
      final columns = bins + (hasPending ? 1 : 0);
      final cell = width / math.max(1, columns);
      final piles = <int, List<String>>{};
      for (final grain in scored) {
        final bin = math.max(0, (grain.score! - from) ~/ step);
        piles.putIfAbsent(bin, () => []).add(grain.id);
      }
      final tallest = [
        unscored.length,
        for (final pile in piles.values) pile.length,
      ].reduce(math.max);
      final fit = fitDuneHeap(
        cellWidth: cell * 0.96,
        maxHeight: sandHeight,
        tallest: tallest,
        maxPitch: maxPitch,
      );
      // 粗分段要明显更大才换，否则保留更细的分数。
      if (best == null || fit.pitch > best.pitch * 1.15) {
        best = (
          step: step,
          from: from,
          bins: bins,
          base: fit.base,
          pitch: fit.pitch,
          cell: cell,
          piles: piles,
        );
      }
    }
    final plan = best!;
    // 分数集中时列会很疏，收紧到沙粒宽度再居中，保持一座丘的样子。
    final merged = scored.isNotEmpty && scored.last.score! < plan.from;
    final columns = plan.bins + (hasPending ? 1 : 0);
    final cell = math.min(plan.cell, plan.base * plan.pitch * 1.04);
    final left = (width - columns * cell) / 2;
    final scoreLeft = left + (hasPending ? cell : 0);
    if (hasPending) {
      _placeHeap(
        slots,
        [for (final grain in unscored) grain.id],
        centerX: left + cell / 2,
        groundY: groundY,
        base: plan.base,
        pitch: plan.pitch,
      );
      ticks.add(DuneTick(left + cell / 2, groundY + 8, '暂无分'));
    }
    plan.piles.forEach((bin, ids) {
      _placeHeap(
        slots,
        ids,
        centerX: scoreLeft + (bin + 0.5) * cell,
        groundY: groundY,
        base: plan.base,
        pitch: plan.pitch,
      );
    });
    var lastTick = hasPending ? left + cell / 2 : double.negativeInfinity;
    for (var bin = 0; bin < plan.bins; bin++) {
      final value = plan.from + bin * plan.step;
      final x = scoreLeft + (bin + 0.5) * cell;
      final tail = merged && bin == 0;
      final round = tail || value % 10 == 0 || plan.bins <= 6;
      if (!round || x - lastTick < 52) continue;
      ticks.add(
        DuneTick(
          x,
          groundY + 8,
          tail ? '${value + plan.step} 分以下' : '$value 分',
        ),
      );
      lastTick = x;
    }
  }

  return DuneScene(
    width: width,
    height: groundY + 34,
    slots: slots,
    grounds: [DuneGround(0, groundY, width)],
    ticks: ticks,
  );
}

/// 若干小丘排成网格（按小组），或一行排开（按档位、按月份）。
DuneScene buildPileDune(
  List<DunePile> piles, {
  required double width,
  required double sandHeight,
  required double maxPitch,
  required double minCellWidth,
  required double minPitch,
  bool singleRow = false,
}) {
  if (piles.isEmpty) {
    return DuneScene(
      width: width,
      height: kDuneSky + sandHeight + 34,
      slots: const {},
      grounds: [DuneGround(0, kDuneSky + sandHeight, width)],
    );
  }
  final columns = singleRow
      ? piles.length
      : math.min(piles.length, math.max(1, width ~/ minCellWidth));
  final rowCount = (piles.length / columns).ceil();
  final tallest = piles.map((p) => p.grainIds.length).reduce(math.max);
  final cell = width / columns;
  final inner = cell * 0.92;
  final heightPerRow = rowCount == 1
      ? sandHeight
      : math.max(
          96.0,
          (sandHeight - (rowCount - 1) * (kDuneLabelHeight + 18)) / rowCount,
        );
  var fit = fitDuneHeap(
    cellWidth: inner,
    maxHeight: heightPerRow,
    tallest: tallest,
    maxPitch: maxPitch,
  );
  if (fit.pitch < minPitch) {
    // 人太多时宁可把画布拉高，也不让沙粒小到看不清、点不中。
    final pitch = math.min(minPitch, inner);
    fit = (base: math.max(1, inner ~/ pitch), pitch: pitch);
  }

  final slots = <String, DuneSlot>{};
  final grounds = <DuneGround>[];
  final labels = <DuneLabel>[];
  var y = kDuneSky;
  for (var row = 0; row < rowCount; row++) {
    final items = piles.sublist(
      row * columns,
      math.min(piles.length, (row + 1) * columns),
    );
    final highest = items
        .map((p) => duneHeapRows(p.grainIds.length, fit.base).length)
        .reduce(math.max);
    final groundY =
        y +
        (rowCount == 1
            ? math.max(sandHeight, highest * fit.pitch)
            : highest * fit.pitch);
    // 最后一行没排满时居中。
    final left = (width - items.length * cell) / 2;
    for (var i = 0; i < items.length; i++) {
      final pile = items[i];
      final centerX = left + (i + 0.5) * cell;
      _placeHeap(
        slots,
        pile.grainIds,
        centerX: centerX,
        groundY: groundY,
        base: fit.base,
        pitch: fit.pitch,
      );
      grounds.add(DuneGround(centerX - inner / 2, groundY, inner));
      labels.add(
        DuneLabel(
          key: pile.key,
          title: pile.title,
          subtitle: pile.subtitle,
          x: centerX - cell / 2,
          y: groundY + 5,
          width: cell,
        ),
      );
    }
    y = groundY + kDuneLabelHeight + 18;
  }
  return DuneScene(
    width: width,
    height: y - 10,
    slots: slots,
    grounds: grounds,
    labels: labels,
  );
}

/// 个人视角：一粒沙代表几件事。件数多时自动合并，避免沙粒过小。
int duneItemsPerGrain(int busiestMonth, {required int maxGrains}) {
  for (final unit in const [1, 2, 5, 10, 20, 50, 100]) {
    if (busiestMonth / unit <= maxGrains) return unit;
  }
  return math.max(1, (busiestMonth / maxGrains).ceil());
}
