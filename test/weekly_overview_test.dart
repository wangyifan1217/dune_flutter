import 'package:dunes_app/features/weekly_report/weekly_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const text =
      '交付仍待验收\n• 科技：测试已通过。联调已完成。\n• 经营：预计应收3.7万元\n\n渠道签约完成\n• 业务：已签署合同';
  test('IM preview contains only the main conclusions', () {
    expect(weeklyOverviewPreview(text), '交付仍待验收\n渠道签约完成');
    expect(weeklyOverviewPreview('原概览。第二句。'), '原概览。第二句。');
  });
  testWidgets('only headings are numbered and related details stay together', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 240,
              child: WeeklyOverview(
                text: text,
                legacy: (_) => const Text('旧版'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('01'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);
    expect(find.text('03'), findsNothing);
    expect(find.text('科技：测试已通过。联调已完成。', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
