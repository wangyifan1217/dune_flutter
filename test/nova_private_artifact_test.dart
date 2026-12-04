import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/nova/nova_deliverable.dart';

void main() {
  for (final ext in ['pptx', 'docx', 'pdf', 'html']) {
    test('现有文件卡片识别私有$ext文件', () {
      final files = extractNovaMarkdownFileLinks(
        '[商业计划书.$ext](/ai/assistant/artifacts/42)',
      );
      expect(files.single.ext, ext);
      expect(
        novaShouldRenderLinkAsFileCard(files.single.name, files.single.url),
        isTrue,
      );
    });
  }
  test('识别会话私有文件链接', () {
    final files = extractNovaMarkdownFileLinks(
      '已生成\n\n[商业计划书.pptx](/ai/assistant/artifacts/42)',
    );
    expect(files.length, 1);
    expect(files.single.url, '/ai/assistant/artifacts/42');
    expect(files.single.ext, 'pptx');
    expect(
      novaShouldRenderLinkAsFileCard('商业计划书.pptx', files.single.url),
      isTrue,
    );
  });
  test('不把其他相对地址当作私有文件', () {
    expect(extractNovaMarkdownFileLinks('[文档.docx](/evil/42)'), isEmpty);
  });
}
