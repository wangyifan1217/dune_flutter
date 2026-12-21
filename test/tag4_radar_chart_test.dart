import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/features/profile/tag4/tag4_models.dart';
import '../lib/features/profile/tag4/tag4_visualizations.dart';

void main() {
  testWidgets('雷达图两侧标签避开满分顶点并可点击', (tester) async {
    final dimensions = [
      for (final name in ['任务交付力', '协同响应力', '知识沉淀力', 'AI 提效力'])
        Tag4DimensionScore(
          name: name,
          score: 100,
          hasData: true,
          hint: '',
          color: Colors.deepPurple,
        ),
    ];

    for (final (chartSize, availableWidth) in [
      (196.0, 390.0),
      (164.0, 244.0),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: availableWidth,
                child: Tag4RadarChart(dimensions: dimensions, size: chartSize),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final radar = tester.getRect(
        find.descendant(
          of: find.byType(Tag4RadarChart),
          matching: find.byWidgetPredicate(
            (widget) => widget is CustomPaint && widget.painter != null,
          ),
        ),
      );
      final leftLabel = find
          .ancestor(
            of: find.text('AI 提效'),
            matching: find.byType(GestureDetector),
          )
          .first;
      final rightLabel = find
          .ancestor(
            of: find.text('协同响应'),
            matching: find.byType(GestureDetector),
          )
          .first;

      // 留出满分顶点与选中光晕占用的空间。
      final extent = (chartSize * 0.37 + 9) * (radar.width / chartSize);
      expect(
        tester.getRect(leftLabel).right,
        lessThan(radar.center.dx - extent),
      );
      expect(
        tester.getRect(rightLabel).left,
        greaterThan(radar.center.dx + extent),
      );

      await tester.tap(rightLabel);
      await tester.pumpAndSettle();
      expect(find.text('协同响应力 100 分'), findsOneWidget);
    }
  });
}
