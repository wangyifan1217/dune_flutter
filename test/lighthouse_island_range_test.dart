import 'package:dunes_app/features/lighthouse/lighthouse_hero_metric.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('周期岛短日期：同月省掉后一个月份，跨月去前导零，按年不写', () {
    expect(lighthouseIslandShortRange('12.22'), '12.22');
    expect(lighthouseIslandShortRange('12.01–12.22'), '12.01–22');
    expect(lighthouseIslandShortRange('11.01–11.30'), '11.01–30');
    expect(lighthouseIslandShortRange('10.01–12.22'), '10.1–12.22');
    expect(lighthouseIslandShortRange('12.29–01.04'), '12.29–1.4');
    expect(lighthouseIslandShortRange('2026.01.01–2026.12.31'), '');
    // 「区间」已经是短写法，原样返回。
    expect(lighthouseIslandShortRange('10.01–14'), '10.01–14');
    expect(lighthouseIslandShortRange('9.28–10.3'), '9.28–10.3');
  });
}
