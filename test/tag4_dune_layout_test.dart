import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/profile/tag4/tag4_dune_layout.dart';

void main() {
  List<DuneGrain> crowd(int count) => [
    for (var i = 0; i < count; i++)
      DuneGrain(
        id: 'p:$i',
        // 60~95 分之间铺开，中间多两头少。
        score: 60 + (i * 7 % 18) + (i * 11 % 19),
        grade: const ['优', '良', '中'][i % 3],
        groupId: i % 5,
      ),
  ];

  void expectTidy(DuneScene scene, int count) {
    expect(scene.slots, hasLength(count));
    final slots = scene.slots.values.toList();
    for (final slot in slots) {
      expect(slot.x, greaterThanOrEqualTo(-0.5));
      expect(slot.x + slot.size, lessThanOrEqualTo(scene.width + 0.5));
      expect(slot.y, greaterThanOrEqualTo(0));
      expect(slot.y + slot.size, lessThanOrEqualTo(scene.height));
    }
    for (var i = 0; i < slots.length; i++) {
      for (var j = i + 1; j < slots.length; j++) {
        final apart =
            (slots[i].x - slots[j].x).abs() >= slots[i].size - 0.01 ||
            (slots[i].y - slots[j].y).abs() >= slots[i].size - 0.01;
        expect(apart, isTrue, reason: '沙粒 $i 和 $j 重叠');
      }
    }
  }

  test('小丘上窄下宽，底层是满的', () {
    expect(duneHeapRows(0, 4), isEmpty);
    expect(duneHeapRows(10, 4), [1, 2, 3, 4]);
    expect(duneHeapRows(8, 4), [1, 3, 4]);
    expect(duneHeapRows(12, 4), [1, 3, 4, 4]);
    expect(duneHeapRows(3, 1), [1, 1, 1]);
    for (var count = 1; count < 80; count++) {
      expect(duneHeapRows(count, 5).fold<int>(0, (a, b) => a + b), count);
    }
  });

  for (final (name, width, sand) in const [
    ('手机', 300.0, 340.0),
    ('电脑', 720.0, 390.0),
  ]) {
    for (final count in const [1, 12, 96, 240]) {
      test('$name $count 人按综合分排布不重叠、不出界', () {
        expectTidy(
          buildScoreDune(
            crowd(count),
            width: width,
            sandHeight: sand,
            maxPitch: 34,
          ),
          count,
        );
      });
    }

    test('$name 按小组排布不重叠、不出界', () {
      final piles = [
        for (final (i, size) in const [40, 22, 11, 8, 7, 3, 1].indexed)
          DunePile(
            key: 'g:$i',
            title: '组$i',
            subtitle: '$size 人',
            grainIds: [for (var j = 0; j < size; j++) 'p:$i-$j'],
          ),
      ];
      final scene = buildPileDune(
        piles,
        width: width,
        sandHeight: sand,
        maxPitch: 34,
        minCellWidth: 96,
        minPitch: 19,
      );
      expectTidy(scene, 92);
      expect(scene.labels, hasLength(piles.length));
      expect(scene.slots.values.first.size, greaterThan(16));
    });
  }

  test('底宽刚好压到指定行数', () {
    expect(duneHeapBase(4, 4), 1);
    expect(duneHeapBase(4, 2), 3);
    expect(duneHeapBase(4, 1), isNull);
    expect(duneHeapBase(0, 1), 1);
  });

  for (final width in const [284.0, 337.0]) {
    for (final count in const [1, 4, 12, 60, 100, 250]) {
      test('手机紧凑版 $width 宽 $count 人不重叠、不出界、不超高', () {
        final score = buildCompactScoreDune(
          crowd(count),
          width: width,
          maxSand: 255,
          maxPitch: 34,
        );
        expectTidy(score, count);
        expect(score.height, lessThanOrEqualTo(308));

        final groups = buildCompactPileDune(
          [
            for (var g = 0; g < 5; g++)
              if ([
                    for (var i = g; i < count; i += 5) 'p:$i',
                  ]
                  case final ids when ids.isNotEmpty)
                DunePile(
                  key: 'g:$g',
                  title: '组$g',
                  subtitle: '${ids.length} 人',
                  grainIds: ids,
                ),
          ],
          width: width,
          maxHeight: 337,
          maxPitch: 34,
          minPitch: 15,
          minCellWidth: 64,
        );
        expectTidy(groups, count);
        if (count <= 100) expect(groups.height, lessThanOrEqualTo(337));
      });
    }
  }

  test('手机上人少时画布跟着变矮，不留大片空天', () {
    final scene = buildCompactPileDune(
      const [
        DunePile(
          key: 'g:1',
          title: '千机组',
          subtitle: '4 人',
          grainIds: ['a', 'b', 'c', 'd'],
        ),
      ],
      width: 337,
      maxHeight: 250,
      maxPitch: 62,
      minPitch: 15,
      minCellWidth: 64,
    );
    expectTidy(scene, 4);
    expect(scene.height, lessThan(200));
    expect(scene.slots['a']!.size, greaterThan(50));
  });

  test('没有分的人单独成堆，不当 0 分', () {
    final scene = buildScoreDune(
      [
        const DuneGrain(id: 'none'),
        const DuneGrain(id: 'low', score: 62),
        const DuneGrain(id: 'high', score: 91),
      ],
      width: 320,
      sandHeight: 300,
      maxPitch: 46,
    );
    expect(scene.slots['none']!.x, lessThan(scene.slots['low']!.x));
    expect(scene.slots['low']!.x, lessThan(scene.slots['high']!.x));
    expect(scene.ticks.first.text, '暂无分');
  });

  test('全员都没有分也能排', () {
    final scene = buildScoreDune(
      [for (var i = 0; i < 9; i++) DuneGrain(id: '$i')],
      width: 320,
      sandHeight: 300,
      maxPitch: 46,
    );
    expectTidy(scene, 9);
  });

  test('件数多时自动合并，保证沙粒看得清', () {
    expect(duneItemsPerGrain(0, maxGrains: 48), 1);
    expect(duneItemsPerGrain(48, maxGrains: 48), 1);
    expect(duneItemsPerGrain(49, maxGrains: 48), 2);
    expect(duneItemsPerGrain(400, maxGrains: 48), 10);
  });
}
