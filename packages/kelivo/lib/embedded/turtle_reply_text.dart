// Preserve the label of old internal links, including while streaming.
final _internalScheme = RegExp(r'dunes:', caseSensitive: false);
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
  return text
      .replaceAllMapped(_internalMarkdown, (m) => m[1]!)
      .replaceAll(_internalAddress, '');
}
