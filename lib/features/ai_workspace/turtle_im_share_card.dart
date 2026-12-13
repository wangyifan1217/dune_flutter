import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_bridge.dart';

const String kTurtleImCardType = 'turtle_reply_card';

/// 判断 IM 消息 payload 是否为 Turtle 回复卡片。
bool isTurtleImCardPayload(Map<String, dynamic>? payload) {
  if (payload == null) return false;
  return payload['type'] == kTurtleImCardType ||
      payload['turtleCard'] is Map;
}

Map<String, dynamic> buildTurtleImCardPayload({
  required String content,
  String assistantName = 'Turtle',
  String sourceTag = '',
  String title = '',
}) {
  final cleanTitle = title.trim().isNotEmpty
      ? title.trim()
      : _deriveTitle(content);
  return <String, dynamic>{
    'type': kTurtleImCardType,
    'turtleCard': <String, dynamic>{
      'title': cleanTitle,
      'assistantName': assistantName.trim().isEmpty
          ? 'Turtle'
          : assistantName.trim(),
      if (sourceTag.trim().isNotEmpty) 'sourceTag': sourceTag.trim(),
      'content': content.trim(),
    },
  };
}

String _deriveTitle(String markdown) {
  for (final raw in markdown.split('\n')) {
    final line = raw
        .trim()
        .replaceFirst(RegExp(r'^#{1,6}\s*'), '')
        .replaceAll('**', '')
        .trim();
    if (line.isNotEmpty) {
      return line.length > 28 ? '${line.substring(0, 28)}…' : line;
    }
  }
  return 'Turtle 分析结论';
}

/// 从 Turtle 轻副驾驶 / 工作台选择沙丘会话并转发为 Turtle 样式卡片（正文作为旧版兜底文本）。
Future<bool> forwardTurtleReplyToIm(
  BuildContext context, {
  required AuthSession session,
  required String content,
  String assistantName = 'Turtle',
  String sourceTag = '',
  String title = '',
}) async {
  final trimmed = content.trim();
  if (trimmed.isEmpty) return false;
  try {
    final service = ConversationService(session: session);
    final convId = await showConversationPickerSheet(
      context: context,
      service: service,
      title: '转发 Turtle 回答至',
    );
    if (convId == null || convId <= 0 || !context.mounted) return false;
    final payload = buildTurtleImCardPayload(
      content: trimmed,
      assistantName: assistantName,
      sourceTag: sourceTag,
      title: title,
    );
    await service.sendText(convId, trimmed, payload: payload);
    if (context.mounted) {
      showDunesToast(context, '已转发 Turtle 卡片到 IM');
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showDunesToast(context, '转发失败，请稍后重试');
    }
    return false;
  }
}

/// IM 会话里渲染的 Turtle 样式卡片：支持 Markdown 摘要预览、点击展开详情、一键复制与内部 `dunes://` 跳转。
class TurtleImShareCard extends StatelessWidget {
  const TurtleImShareCard({
    super.key,
    required this.markdown,
    this.payload,
    this.mine = false,
  });

  final String markdown;
  final Map<String, dynamic>? payload;
  final bool mine;

  Map<String, dynamic> get _meta {
    final raw = payload?['turtleCard'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const <String, dynamic>{};
  }

  String get _assistantName =>
      ('${_meta['assistantName'] ?? 'Turtle'}').trim().isEmpty
          ? 'Turtle'
          : '${_meta['assistantName']}'.trim();

  String get _sourceTag => '${_meta['sourceTag'] ?? ''}'.trim();

  String get _content {
    final c = '${_meta['content'] ?? ''}'.trim();
    return c.isNotEmpty ? c : markdown.trim();
  }

  String get _title {
    final t = '${_meta['title'] ?? ''}'.trim();
    return t.isNotEmpty ? t : _deriveTitle(_content);
  }

  void _openDetail(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF171522) : Colors.white;
    final ink = isDark ? const Color(0xFFF4F2FA) : const Color(0xFF1A1726);
    final muted = isDark ? const Color(0xFFACA5BF) : const Color(0xFF6A647D);
    final border = isDark ? const Color(0xFF2D2740) : const Color(0xFFE9E4F5);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        expand: false,
        builder: (sheetCtx, scrollController) => Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: border, width: 0.8),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.28 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        size: 16,
                        color: DunesColors.brandPurple,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                          Text(
                            _sourceTag.isNotEmpty
                                ? '来自 Turtle · $_assistantName · $_sourceTag'
                                : '来自 Turtle · $_assistantName',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '复制全文',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _content));
                        showDunesToast(sheetCtx, '已复制全文');
                      },
                      icon: Icon(Icons.copy_rounded, size: 18, color: muted),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                      icon: Icon(Icons.close_rounded, size: 20, color: muted),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 0.7, color: border),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  child: SelectionArea(
                    child: MarkdownBody(
                      data: _content,
                      softLineBreak: true,
                      styleSheet: _buildStyleSheet(
                        isDark: isDark,
                        ink: ink,
                        muted: muted,
                        border: border,
                      ),
                      onTapLink: (_, href, _) {
                        final raw = (href ?? '').trim();
                        final uri = Uri.tryParse(raw);
                        if (uri == null) return;
                        if (uri.scheme.toLowerCase() == 'dunes') {
                          Navigator.of(sheetCtx).pop();
                          TurtleBridge.instance.openDunesUri(uri);
                          return;
                        }
                        unawaited(
                          launchUrl(uri, mode: LaunchMode.externalApplication),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  MarkdownStyleSheet _buildStyleSheet({
    required bool isDark,
    required Color ink,
    required Color muted,
    required Color border,
  }) {
    final codeBg = isDark ? const Color(0xFF282436) : const Color(0xFFF3F0FA);
    final headBg = isDark ? const Color(0xFF2A2538) : const Color(0xFFF5F2FB);
    return MarkdownStyleSheet(
      p: TextStyle(fontSize: 13.5, height: 1.56, color: ink),
      pPadding: const EdgeInsets.only(bottom: 6),
      h1: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
      h2: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: isDark ? const Color(0xFFC4B5FD) : DunesColors.brandPurple,
      ),
      h3: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: ink),
      strong: TextStyle(fontWeight: FontWeight.w700, color: ink),
      listBullet: TextStyle(fontSize: 13.5, height: 1.55, color: muted),
      code: TextStyle(
        fontSize: 12,
        color: isDark ? const Color(0xFFD9C9FF) : const Color(0xFF5B3FA8),
        backgroundColor: codeBg,
      ),
      codeblockDecoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: 0.7),
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableHead: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      tableBody: TextStyle(
        fontSize: 12,
        color: ink,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
      tableBorder: TableBorder.all(
        color: border,
        width: 0.7,
        borderRadius: BorderRadius.circular(6),
      ),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      tableCellsDecoration: BoxDecoration(color: headBg.withValues(alpha: 0.4)),
      a: TextStyle(
        color: isDark ? const Color(0xFFB9A1FF) : DunesColors.brandPurple,
        decoration: TextDecoration.underline,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1D1A2B) : Colors.white;
    final headerBg = isDark
        ? const Color(0xFF28223D)
        : const Color(0xFFF5F1FD);
    final border = isDark
        ? DunesColors.brandPurple.withValues(alpha: 0.35)
        : const Color(0xFFE4DCF7);
    final ink = isDark ? const Color(0xFFF4F2FA) : const Color(0xFF1A1726);
    final muted = isDark ? const Color(0xFFACA5BF) : const Color(0xFF6A647D);

    final previewText = _content.length > 360
        ? '${_content.substring(0, 360)}…'
        : _content;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openDetail(context),
          child: Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border, width: 0.9),
              boxShadow: isDark
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: DunesColors.brandPurple.withValues(alpha: 0.06),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  color: headerBg,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: DunesColors.brandPurple,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _sourceTag.isNotEmpty
                              ? 'Turtle · $_assistantName · $_sourceTag'
                              : 'Turtle · $_assistantName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? const Color(0xFFD6C8FF)
                                : DunesColors.brandPurple,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 168),
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: MarkdownBody(
                          data: previewText,
                          softLineBreak: true,
                          styleSheet: _buildStyleSheet(
                            isDark: isDark,
                            ink: ink,
                            muted: muted,
                            border: border,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, thickness: 0.6, color: border),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        '查看完整回答',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFC4B5FD)
                              : DunesColors.brandPurple,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 15,
                        color: isDark
                            ? const Color(0xFFC4B5FD)
                            : DunesColors.brandPurple,
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _content));
                          showDunesToast(context, '已复制回答');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
