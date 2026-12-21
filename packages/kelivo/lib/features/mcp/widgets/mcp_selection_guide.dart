import 'package:flutter/material.dart';

import '../../../core/providers/mcp_provider.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';

bool _isZhLocale(BuildContext context) {
  final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh';
  return code.toLowerCase().startsWith('zh');
}

/// Resolves plain-language purpose and recommended scenarios for an MCP server.
({String? description, String? recommendedFor}) mcpGuidanceFor(
  BuildContext context,
  McpProvider mcp,
  McpServerConfig server,
) {
  final isZh = _isZhLocale(context);
  var description = mcp.descriptionFor(server.id);
  var recommendedFor = mcp.recommendedFor(server.id);
  if (server.id == 'kelivo_fetch' || server.name == '@kelivo/fetch') {
    description ??= isZh
        ? '读取你在对话中提供的公开网页链接并提炼正文'
        : 'Reads public web pages you share in the conversation';
    recommendedFor ??= isZh
        ? '总结网页文章、查看公开文档或链接内容'
        : 'Summarizing articles or public docs';
  }
  return (description: description, recommendedFor: recommendedFor);
}

/// Formats an MCP server's description and recommended scenario into a compact,
/// user-friendly subtitle, returning null when no guidance metadata is present.
String? mcpGuidanceSubtitle(
  BuildContext context,
  McpProvider mcp,
  McpServerConfig server,
) {
  final guidance = mcpGuidanceFor(context, mcp, server);
  final desc = guidance.description?.trim() ?? '';
  final rec = guidance.recommendedFor?.trim() ?? '';
  if (desc.isEmpty && rec.isEmpty) return null;
  final recPrefix = _isZhLocale(context) ? '适用：' : 'Best for: ';
  if (desc.isNotEmpty && rec.isNotEmpty) return '$desc\n$recPrefix$rec';
  return desc.isNotEmpty ? desc : '$recPrefix$rec';
}

/// Friendly guidance shown in MCP selection UIs when no MCP servers are
/// currently selected, explaining MCP in plain language and inviting users to
/// enable only the capabilities they need.
class McpAllOffGuideCard extends StatelessWidget {
  const McpAllOffGuideCard({super.key, this.compact = false});

  static const Key cardKey = ValueKey<String>('mcp-all-off-guide-card');

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isZh = _isZhLocale(context);
    final title = isZh ? '当前未开启扩展能力（MCP）' : 'No extensions enabled yet';
    final body = isZh
        ? 'MCP 是帮 AI 连接沙丘业务系统的「扩展插件」。全部关闭时仍可正常聊天；需要查资料、看数据或办业务时，参考下方用途按需打开开关即可，随时可关。'
        : 'MCP extensions connect AI to workspace tools and data. Chat works normally with none selected—enable only what you need below.';

    return Container(
      key: cardKey,
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cs.primary.withValues(alpha: 0.22),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Lucide.BadgeInfo,
              size: compact ? 15 : 16,
              color: cs.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: AppFontWeights.semibold,
                    color: cs.onSurface,
                    decoration: TextDecoration.none,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: compact ? 11.5 : 12,
                    color: cs.onSurface.withValues(alpha: 0.72),
                    decoration: TextDecoration.none,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
