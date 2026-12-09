import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/profile/tag4/tag4_models.dart';
import 'package:dunes_app/features/profile/tag4/tag4_visualizations.dart';

void main() {
  Tag4RewardPenaltyRecord record(
    RewardPenaltyValueType type, {
    double amount = 3,
    String sourceValue = '',
  }) => Tag4RewardPenaltyRecord(
    id: 'test',
    date: '2026/12',
    title: '记录',
    kind: RewardPenaltyKind.penalty,
    amount: amount,
    category: '测试',
    refCode: 'test',
    detail: '原因',
    issuer: 'HR',
    valueType: type,
    sourceValue: sourceValue,
  );

  test('points and textual measures remain separate from cash', () {
    final points = record(RewardPenaltyValueType.points);
    expect(points.isMonetary, false);
    expect(points.displayValue(masked: false), '-3 分');
    final text = record(RewardPenaltyValueType.text, sourceValue: '岗位职级下调一级');
    expect(text.isMonetary, false);
    expect(text.displayValue(masked: false), '岗位职级下调一级');
    expect(text.displayValue(masked: true), '****');
    final cash = record(RewardPenaltyValueType.money, amount: 123.45);
    expect(cash.isMonetary, true);
    expect(cash.displayValue(masked: false), contains('123.45'));
    expect(cash.displayValue(masked: false), isNot(contains('分')));
  });

  testWidgets('missing radar data never displays a default numeric score', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Tag4RadarChart(
            dimensions: [
              Tag4DimensionScore(
                name: '任务交付力',
                score: 0,
                hasData: false,
                hint: '',
                color: Colors.purple,
              ),
              Tag4DimensionScore(
                name: '协同响应力',
                score: 0,
                hasData: false,
                hint: '',
                color: Colors.blue,
              ),
              Tag4DimensionScore(
                name: '知识沉淀力',
                score: 0,
                hasData: false,
                hint: '',
                color: Colors.green,
              ),
              Tag4DimensionScore(
                name: 'AI 提效力',
                score: 0,
                hasData: false,
                hint: '',
                color: Colors.orange,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无数据'), findsOneWidget);
    expect(find.text('0.0'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
