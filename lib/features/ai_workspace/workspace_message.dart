import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// A presentation-only message for the PC AI workspace. Conversation state,
/// authorization and delivery remain the responsibility of the caller.
class WorkspaceMessage extends StatelessWidget {
  const WorkspaceMessage({
    super.key,
    required this.isUser,
    required this.text,
    this.author = '小饕',
    this.timeLabel,
    this.progress,
    this.isStreaming = false,
    this.onRetry,
  });

  final bool isUser;
  final String text;
  final String author;
  final String? timeLabel;
  final String? progress;
  final bool isStreaming;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasProgress = progress?.trim().isNotEmpty ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: isUser
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('我', style: Theme.of(context).textTheme.labelLarge),
                    if (timeLabel != null && timeLabel!.isNotEmpty)
                      Text(
                        timeLabel!,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        child: SelectableText(text),
                      ),
                    ),
                    IconButton(
                      tooltip: '复制',
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: text)),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(author, style: Theme.of(context).textTheme.labelLarge),
                    if (timeLabel != null && timeLabel!.isNotEmpty)
                      Text(
                        timeLabel!,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    if (hasProgress) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer.withValues(
                            alpha: .38,
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            if (isStreaming)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else
                              const Icon(Icons.lightbulb_outline, size: 18),
                            const SizedBox(width: 10),
                            Expanded(child: Text(progress!)),
                          ],
                        ),
                      ),
                    ],
                    if (text.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SelectionArea(
                        child: MarkdownBody(data: text, selectable: false),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '复制',
                            icon: const Icon(Icons.copy_outlined, size: 18),
                            onPressed: () =>
                                Clipboard.setData(ClipboardData(text: text)),
                          ),
                          if (onRetry != null)
                            IconButton(
                              tooltip: '重新生成',
                              icon: const Icon(Icons.refresh, size: 18),
                              onPressed: onRetry,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
