import 'package:Kelivo/embedded/turtle_reply_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Turtle 内部链接转文字，保留普通网页链接和标点', () {
    expect(
      turtleReplyText(
        '[知识库](dunes://workbench/kb)、[会议](DUNES://meeting/3)。[来源](https://example.org)',
      ),
      '知识库、会议。[来源](https://example.org)',
    );
    expect(turtleReplyText('<dunes://screen/B1>下一项'), '下一项');
    expect(turtleReplyText('[任务](dunes://workbench/ta'), '任务');
    expect(turtleReplyText('dunes://kb/7?from=im，正文'), '，正文');
  });

  test('Turtle 回复去除重复话术和段落，保留代码块与不同章节下的相同说明', () {
    expect(
      turtleReplyText('本周已完成需求评审并确认开发排期，预计周五联调。本周已完成需求评审并确认开发排期，预计周五联调。'),
      '本周已完成需求评审并确认开发排期，预计周五联调。',
    );
    expect(
      turtleReplyText(
        '## 核心结论\n本周资金净流入一百二十万元，整体经营状况非常稳健且无明显逾期风险。\n\n'
        '## 核心结论\n本周资金净流入一百二十万元，整体经营状况非常稳健且无明显逾期风险。',
      ),
      '## 核心结论\n本周资金净流入一百二十万元，整体经营状况非常稳健且无明显逾期风险。',
    );
    const distinctSections =
        '### 项目 A\n当前阶段暂未发现明显阻塞风险，整体开发进度完全符合预期计划。\n\n'
        '### 项目 B\n当前阶段暂未发现明显阻塞风险，整体开发进度完全符合预期计划。';
    expect(turtleReplyText(distinctSections), distinctSections);

    const codeBlock =
        '说明文本用于触发去重逻辑检查，这里保持正常长度。\n\n'
        '```text\n'
        '完全相同的一行代码重复出现也必须原样保留\n'
        '完全相同的一行代码重复出现也必须原样保留\n'
        '```';
    expect(turtleReplyText(codeBlock), codeBlock);

    const nonAdjacentSameSection =
        '## 结论\n'
        '本周已完成核心需求评审并确认开发排期，整体进展顺利无明显风险。\n\n'
        '接下来补充下周计划与资源安排，确保所有交付节点按期推进。\n\n'
        '本周已完成核心需求评审并确认开发排期，整体进展顺利无明显风险。';
    expect(
      turtleReplyText(nonAdjacentSameSection),
      '## 结论\n'
      '本周已完成核心需求评审并确认开发排期，整体进展顺利无明显风险。\n\n'
      '接下来补充下周计划与资源安排，确保所有交付节点按期推进。',
    );
  });
}
