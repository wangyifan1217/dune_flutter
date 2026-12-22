// Preserve the label of old internal links, including while streaming.
final _internalScheme = RegExp(r'dunes:', caseSensitive: false);
final _turtleMacFileSection = RegExp(
  r'(?:\r?\n\s*---\s*\r?\n|\r?\n\r?\n|^)\*\*本次隔离任务生成的文件：\*\*\s*(?:\r?\n-\s+[^\r\n]*dunes://turtle-mac-file/[^\r\n]*)+',
  caseSensitive: false,
);
final _internalMarkdown = RegExp(
  r'!?\[([^\]\n]*)\]\(\s*<?dunes:[^)\n]*(?:\)|$)',
  caseSensitive: false,
  multiLine: true,
);
final _internalAddress = RegExp(
  r'<?dunes:/+[a-z0-9_./?=&%+#~-]*>?',
  caseSensitive: false,
);

String turtleReplyText(String text) {
  if (!_internalScheme.hasMatch(text)) return text;
  final withoutMacFiles = text.replaceAll(_turtleMacFileSection, '').trimRight();
  return withoutMacFiles
      .replaceAllMapped(_internalMarkdown, (m) => m[1]!)
      .replaceAll(_internalAddress, '');
}
