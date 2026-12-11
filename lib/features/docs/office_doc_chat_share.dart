import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'office_docs_service.dart';

/// 会话内「在线表格/文档/演示」卡片的 payload 约定：`payload.officeDoc`。
class OfficeDocChatShare {
  const OfficeDocChatShare({
    required this.itemId,
    required this.name,
    this.mimeType = '',
    this.sizeBytes = 0,
  });

  final int itemId;
  final String name;
  final String mimeType;
  final int sizeBytes;

  String get displayName => name.trim().isEmpty ? '在线文档' : name.trim();
  String get category => officeCategoryOf(displayName);
  String get kindLabel => officeKindLabelOf(displayName);
  String get extLabel {
    final ext = officeExtensionOf(displayName);
    return ext.isEmpty ? 'DOC' : ext.toUpperCase();
  }

  String get bodyText => '[$kindLabel] $displayName';

  Map<String, dynamic> toMessagePayload() {
    return <String, dynamic>{
      'officeDoc': <String, dynamic>{
        'itemId': itemId,
        'name': displayName,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
      },
    };
  }

  factory OfficeDocChatShare.fromItem(OfficeDocItem item) {
    return OfficeDocChatShare(
      itemId: item.id,
      name: item.name,
      mimeType: item.mimeType,
      sizeBytes: item.sizeBytes,
    );
  }

  static OfficeDocChatShare? fromPayload(Map<String, dynamic>? payload) {
    if (payload == null) return null;
    final raw = payload['officeDoc'];
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemId = (map['itemId'] as num?)?.toInt() ?? 0;
    final name = '${map['name'] ?? ''}'.trim();
    if (itemId <= 0) return null;
    return OfficeDocChatShare(
      itemId: itemId,
      name: name.isEmpty ? '在线文档' : name,
      mimeType: '${map['mimeType'] ?? ''}'.trim(),
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

Color officeAccentColor(String fileName) {
  switch (officeCategoryOf(fileName)) {
    case 'sheet':
      return const Color(0xFF16A34A); // Excel 绿
    case 'slide':
      return const Color(0xFFEA580C); // PPT 橙
    default:
      return const Color(0xFF2563EB); // Word 蓝
  }
}

IconData officeCategoryIcon(String fileName) {
  switch (officeCategoryOf(fileName)) {
    case 'sheet':
      return Icons.table_chart_outlined;
    case 'slide':
      return Icons.slideshow_outlined;
    default:
      return Icons.description_outlined;
  }
}

/// IM 会话内展示的「在线表格 / 文档 / 演示」协作卡片。
class ChatOfficeDocCard extends StatelessWidget {
  const ChatOfficeDocCard({
    super.key,
    required this.share,
    required this.onTap,
    this.onLongPressStart,
    this.onSecondaryTapDown,
  });

  final OfficeDocChatShare share;
  final VoidCallback onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureTapDownCallback? onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final textPrimary = DunesColors.resolve(context, DunesColors.text);
    final textSecondary = DunesColors.resolve(context, DunesColors.text2);
    final accent = officeAccentColor(share.displayName);

    return GestureDetector(
      onTap: onTap,
      onLongPressStart: onLongPressStart,
      onSecondaryTapDown: onSecondaryTapDown,
      child: Container(
        constraints: const BoxConstraints(minWidth: 215, maxWidth: 280),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    officeCategoryIcon(share.displayName),
                    color: accent,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        share.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                          color: textPrimary,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${share.extLabel} · 多人实时协同编辑',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12,
                          color: textSecondary,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(height: 1, color: border),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.sync_rounded, size: 13, color: accent),
                const SizedBox(width: 4),
                Text(
                  share.kindLabel,
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    color: textSecondary,
                    context: context,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
