import 'package:dunes_app/features/meeting/meeting_direction_summary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'only reads explicit direction summary and supports markdown bullets',
    () {
      final result = parseMeetingDirectionSummary('''
## 会议主题
市场向：这段属于原文，不应被提取

## 方向汇总
- **市场向**：继续渠道合作
- 科技向：完成接口测试
- 经营向：核对回款
## 下一步
不应进入经营向
''');
      expect(result, {'市场向': '继续渠道合作', '科技向': '完成接口测试', '经营向': '核对回款'});
    },
  );

  test('old minutes have no generated direction section', () {
    expect(parseMeetingDirectionSummary('会议讨论市场和技术方案。'), isEmpty);
  });

  test('a following bracketed section is not included in the last direction', () {
    expect(parseMeetingDirectionSummary('''
【方向汇总】
市场向：推进渠道合作
【后续安排】
请下周同步进展
'''), {'市场向': '推进渠道合作'});
  });
}
