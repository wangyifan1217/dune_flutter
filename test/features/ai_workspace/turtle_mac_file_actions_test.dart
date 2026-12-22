import 'package:Kelivo/embedded/turtle_reply_text.dart';
import 'package:dunes_app/features/ai_workspace/turtle_mac_file_actions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleReply = '''
已为你生成交互式演示页面和报告。

---
**本次隔离任务生成的文件：**
- `bp_roadshow.html`（24.8 KB）· [下载到本地](dunes://turtle-mac-file/download?name=bp_roadshow.html&taskId=task_001) · [存入微盘](dunes://turtle-mac-file/drive?name=bp_roadshow.html&taskId=task_001)
- `reports/summary.pdf`（1.25 MB）· [下载到本地](dunes://turtle-mac-file/download?name=reports%2Fsummary.pdf&taskId=task_001) · [存入微盘](dunes://turtle-mac-file/drive?name=reports%2Fsummary.pdf&taskId=task_001)
''';

  test('parseTurtleMacFilesFromMessage extracts files, sizes, and HTML flag', () {
    final files = parseTurtleMacFilesFromMessage(sampleReply);
    expect(files.length, 2);

    expect(files[0].taskId, 'task_001');
    expect(files[0].name, 'bp_roadshow.html');
    expect(files[0].baseName, 'bp_roadshow.html');
    expect(files[0].sizeLabel, '24.8 KB');
    expect(files[0].isHtml, isTrue);
    expect(files[0].typeLabel, 'HTML 交互页面');

    expect(files[1].taskId, 'task_001');
    expect(files[1].name, 'reports/summary.pdf');
    expect(files[1].baseName, 'summary.pdf');
    expect(files[1].sizeLabel, '1.25 MB');
    expect(files[1].isHtml, isFalse);
    expect(files[1].typeLabel, 'PDF 文档');
  });

  test('turtleReplyText strips raw generated file bullet section cleanly', () {
    final clean = turtleReplyText(sampleReply);
    expect(clean, '已为你生成交互式演示页面和报告。');
    expect(clean.contains('本次隔离任务生成的文件'), isFalse);
    expect(clean.contains('dunes://'), isFalse);
  });
}
