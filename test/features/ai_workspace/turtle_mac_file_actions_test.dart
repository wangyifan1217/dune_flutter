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

  test('parseTurtleMacFilesFromMessage extracts bp-file links and strips line', () {
    const bpReply = '''
已完成专业版 BP 渲染，可直接下载或预览：

[沙丘A轮融资BP.pptx](dunes://bp-file/download?fileId=abc123&name=%E6%B2%99%E4%B8%98A%E8%BD%AE%E8%9E%8D%E8%B5%84BP.pptx&size=248.5+KB)
''';
    final files = parseTurtleMacFilesFromMessage(bpReply);
    expect(files.length, 1);
    expect(files.first.isBpStudio, isTrue);
    expect(files.first.taskId, 'abc123');
    expect(files.first.baseName, '沙丘A轮融资BP.pptx');
    expect(files.first.sizeLabel, '248.5 KB');

    final clean = turtleReplyText(bpReply);
    expect(clean.contains('dunes://'), isFalse);
    expect(clean.contains('沙丘A轮融资BP.pptx'), isFalse);
  });

  test('parseTurtleMacFilesFromMessage extracts doc-file versioned links and jobs', () {
    const docReply = '''
已按你的意见更新第 3 页数据（v2）：

[经营看板.html](dunes://doc-file/download?fileId=doc_999&name=%E7%BB%8F%E8%90%A5%E7%9C%8B%E6%9D%BF.html&size=18.4+KB&v=2)
[后台生成中_pptx](dunes://doc-file/job?jobId=job_888&format=pptx&v=3)
''';
    final files = parseTurtleMacFilesFromMessage(docReply);
    expect(files.length, 2);

    expect(files[0].isDocRender, isTrue);
    expect(files[0].isBpStudio, isFalse);
    expect(files[0].isServerRendered, isTrue);
    expect(files[0].serverApiPrefix, '/qianji/docrender');
    expect(files[0].taskId, 'doc_999');
    expect(files[0].baseName, '经营看板.html');
    expect(files[0].sizeLabel, '18.4 KB');
    expect(files[0].version, 2);

    expect(files[1].isDocRender, isTrue);
    expect(files[1].isPendingJob, isTrue);
    expect(files[1].pendingJobId, 'job_888');
    expect(files[1].version, 3);

    final clean = turtleReplyText(docReply);
    expect(clean.contains('dunes://'), isFalse);
    expect(clean.contains('经营看板.html'), isFalse);
  });
}
