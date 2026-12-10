/// A host-initiated request to open a new (or active) Turtle chat with context.
final class HostAskRequest {
  const HostAskRequest({
    required this.requestId,
    required this.title,
    required this.contextText,
    this.prompt,
    this.autoSend = false,
    this.imagePaths = const <String>[],
    this.filePaths = const <String>[],
    this.sourceType,
    this.sourceId,
  });

  final String requestId;
  final String title;
  final String contextText;
  final String? prompt;
  final bool autoSend;
  final List<String> imagePaths;
  final List<String> filePaths;
  final String? sourceType;
  final String? sourceId;

  String buildComposerText() {
    final ctx = contextText.trim();
    final p = (prompt ?? '').trim();
    if (ctx.isEmpty) return p;
    if (p.isEmpty) return '$ctx\n\n';
    return '$ctx\n\n$p';
  }
}
