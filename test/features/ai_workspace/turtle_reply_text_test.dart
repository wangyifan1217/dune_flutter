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
}
