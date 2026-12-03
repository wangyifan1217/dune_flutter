import 'package:dunes_app/features/lighthouse/lighthouse_monthly_settle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('月结矩阵解析：分区、行、月份格子、情况说明', () {
    final m = MonthlySettleMatrix.fromJson({
      'side': 'receivable',
      'months': ['2026-10', '2026-11'],
      'unpaidYuan': 1330000,
      'overdueYuan': 570000,
      'overdueRows': 1,
      'pendingMonth': '2026-11',
      'viewAll': true,
      'canEditOwner': true,
      'mineRows': 0,
      'sections': [
        {
          'title': '中石油',
          'termLabel': 'M+2',
          'unpaidYuan': 1330000,
          'overdueYuan': 570000,
          'idleRows': ['安徽'],
          'rows': [
            {
              'key': '中石油|广东',
              'name': '广东省',
              'project': '中石油',
              'unpaidYuan': 1330000,
              'overdueYuan': 570000,
              'bizOwner': '何佳伟',
              'opsOwner': '匡乐',
              'canNote': true,
              'note': {'body': '9月返利对方走流程', 'authorName': '匡乐'},
              'cells': [
                {'month': '2026-10', 'state': 'overdue', 'amountYuan': 570000, 'unpaidYuan': 570000, 'overdueDays': 3},
                {'month': '2026-11', 'state': 'unreconciled', 'amountYuan': 100},
              ],
            },
          ],
        },
      ],
    });
    expect(m.sections.single.idleRows, ['安徽']);
    final row = m.sections.single.rows.single;
    expect(row.ops, '匡乐');
    expect(row.note?.body, '9月返利对方走流程');
    expect(row.cells.first.state, 'overdue');
    expect(row.cells.first.overdueDays, 3);
    expect(m.pendingMonth, '2026-11');
  });

  test('更早未回：有就解析，没有就是 0', () {
    final r = MonthlySettleRow.fromJson({'key': 'DICT|甘肃', 'name': '甘肃', 'earlierUnpaidYuan': 2000000, 'cells': []});
    expect(r.earlierUnpaid, 2000000);
    expect(MonthlySettleRow.fromJson({'key': 'a|b', 'cells': []}).earlierUnpaid, 0);
  });

  test('空情况说明不算备注', () {
    expect(MonthlySettleNote.fromJson({'body': '  '}), isNull);
    expect(MonthlySettleNote.fromJson(null), isNull);
  });

  test('金额折万、月份标签', () {
    expect(monthlySettleWan(0), '0');
    expect(monthlySettleWan(570000), '57.0');
    expect(monthlySettleWan(2260000), '226');
    expect(monthlySettleWan(1200), '0.12');
    expect(monthlySettleMonthLabel('2026-06'), '6月');
    expect(monthlySettleMonthLabel('bad'), 'bad');
  });
}
