import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/hr_performance/hr_performance_service.dart';
import 'package:dunes_app/features/profile/tag4/tag4_lighthouse.dart';

void main() {
  test('只将 2026 年 11 月的绩效切到 10 月', () {
    expect(tag4PerformanceMonth('2026-11'), '2026-10');
    for (final month in ['2025-11', '2026-10', '2026-12', '2027-01']) {
      expect(tag4PerformanceMonth(month), month);
    }
  });
  test('金额、人数和环比的写法', () {
    expect(tag4CompactMoney(663000), '66.3 万');
    expect(tag4CompactMoney(1300000), '130 万');
    expect(tag4CompactMoney(256000000), '2.56 亿');
    expect(tag4CompactMoney(-35000), '-3.5 万');
    expect(tag4CompactMoney(980), '980');
    expect(tag4CompactCount(1234567), '123 万');
    expect(tag4CompactCount(7788), '7,788');
    expect(tag4MomText(11.84), '+11.8%');
    expect(tag4MomText(-8.3), '−8.3%');
    expect(tag4MomText(0.01), '持平');
    expect(tag4MomText(null), '');
  });

  test('解析灯塔数据：缺上月是 null，不是 0；没有项目的行不要', () {
    final person = Tag4Lighthouse.parse({
      'userId': 7,
      'score': null,
      'skipLabel': '试用期',
      'revenue': {'value': 1000, 'momPct': null},
      'profit': {'value': -20, 'momPct': -3.5},
      'users': null,
      'tasks': [
        {
          'name': '话费充值',
          'province': '湖南',
          'weightPct': 100,
          'score': 88.2,
          'revenue': {'value': 1000, 'momPct': null},
          'profit': {'value': -20, 'momPct': -3.5},
          'users': null,
        },
      ],
    })!;
    expect(person.score, isNull);
    expect(person.skipLabel, '试用期');
    expect(person.revenue.momPct, isNull);
    expect(person.profit.momPct, -3.5);
    expect(person.users, isNull);
    expect(Tag4Lighthouse.parse({'userId': 7, 'tasks': const []}), isNull);
  });

  HrPerformanceRecord record(String stage, {bool draft = false}) =>
      HrPerformanceRecord.fromJson({
        'id': 1,
        'userId': 7,
        'stage': stage,
        'draftVisible': draft,
        'snapshot': {
          'total': 91.5,
          'grade': '良',
          'coefficient': 1,
          'lines': [
            {'name': '营收目标', 'weight': 40, 'score': 96},
          ],
        },
      });

  test('结果确认前不带分数，主管能看的草稿除外', () {
    final hidden = Tag4Performance.fromRecord(record('final'));
    expect((hidden.grade, hidden.total, hidden.coefficient), ('', null, null));
    expect(hidden.lines.single.score, isNull);
    expect(hidden.step, 5);

    final draft = Tag4Performance.fromRecord(record('final', draft: true));
    expect((draft.grade, draft.total, draft.released), ('良', 91.5, false));

    final done = Tag4Performance.fromRecord(record('archived'));
    expect((done.grade, done.released, done.step), ('良', true, 7));
    expect(Tag4Performance.fromRecord(record('exempt')).step, isNull);
  });
}
