import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../meeting/meeting_minutes_markdown.dart';
import 'native_kb_models.dart';
import 'native_kb_service.dart';

/// 文件扩展名对应的语义图标与配色，供知识库首页、文档详情与弹框共用。
({IconData icon, Color fg, Color bg}) kbFileTypeStyle(
  BuildContext context,
  String ext,
) {
  final e = ext.trim().toLowerCase().replaceFirst('.', '');
  final dark = ImVisualTokens.isDark(context);
  Color tint(Color c) => c.withValues(alpha: dark ? 0.22 : 0.11);
  return switch (e) {
    'pdf' => (
      icon: Icons.picture_as_pdf_rounded,
      fg: const Color(0xFFDC2626),
      bg: tint(const Color(0xFFDC2626)),
    ),
    'doc' || 'docx' => (
      icon: Icons.article_rounded,
      fg: const Color(0xFF2563EB),
      bg: tint(const Color(0xFF2563EB)),
    ),
    'xls' || 'xlsx' || 'csv' => (
      icon: Icons.table_chart_rounded,
      fg: const Color(0xFF059669),
      bg: tint(const Color(0xFF059669)),
    ),
    'ppt' || 'pptx' => (
      icon: Icons.slideshow_rounded,
      fg: const Color(0xFFEA580C),
      bg: tint(const Color(0xFFEA580C)),
    ),
    'md' || 'markdown' || 'txt' => (
      icon: Icons.text_snippet_rounded,
      fg: ImVisualTokens.accent(context),
      bg: ImVisualTokens.accentSoftSurface(context),
    ),
    'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' => (
      icon: Icons.image_outlined,
      fg: const Color(0xFF0891B2),
      bg: tint(const Color(0xFF0891B2)),
    ),
    'mp3' || 'wav' || 'm4a' || 'aac' || 'ogg' => (
      icon: Icons.graphic_eq_rounded,
      fg: const Color(0xFFD97706),
      bg: tint(const Color(0xFFD97706)),
    ),
    _ => (
      icon: Icons.description_outlined,
      fg: ImVisualTokens.accent(context),
      bg: ImVisualTokens.accentSoftSurface(context),
    ),
  };
}

/// 饕对话中点击「相关知识库文档」名片时弹出文档预览弹框（PC 端居中卡片，移动端圆角底抽屉）。
Future<void> showKbDocumentPreviewModal(
  BuildContext context, {
  required AuthSession session,
  required String docId,
  required String title,
  String recordedBy = '',
  VoidCallback? onQuote,
  VoidCallback? onOpenFullPage,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 680;
  if (wide) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 740,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.84,
          ),
          child: _KbDocumentPreviewSheet(
            session: session,
            docId: docId,
            title: title,
            recordedBy: recordedBy,
            isDialog: true,
            onQuote: onQuote,
            onOpenFullPage: onOpenFullPage,
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.86,
      child: _KbDocumentPreviewSheet(
        session: session,
        docId: docId,
        title: title,
        recordedBy: recordedBy,
        isDialog: false,
        onQuote: onQuote,
        onOpenFullPage: onOpenFullPage,
      ),
    ),
  );
}

class _KbDocumentPreviewSheet extends StatefulWidget {
  const _KbDocumentPreviewSheet({
    required this.session,
    required this.docId,
    required this.title,
    required this.recordedBy,
    required this.isDialog,
    this.onQuote,
    this.onOpenFullPage,
  });

  final AuthSession session;
  final String docId;
  final String title;
  final String recordedBy;
  final bool isDialog;
  final VoidCallback? onQuote;
  final VoidCallback? onOpenFullPage;

  @override
  State<_KbDocumentPreviewSheet> createState() =>
      _KbDocumentPreviewSheetState();
}

class _KbDocumentPreviewSheetState extends State<_KbDocumentPreviewSheet> {
  late final NativeKbService _service;
  NativeKbDocument? _doc;
  String? _markdown;
  String _fileName = '';
  bool _loading = true;
  String? _error;
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    _service = NativeKbService(session: widget.session);
    unawaited(_load());
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.docId.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = '文档 ID 无效，暂无法加载预览';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final preview = await _service.loadDocumentPreview(docId: widget.docId);
      if (!mounted) return;
      setState(() {
        _doc = preview.doc;
        _markdown = preview.markdown;
        _fileName = preview.fileName;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _copyContent() async {
    final text = (_markdown ?? '').trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final surface = ImVisualTokens.cardSurface(context);
    final bg = ImVisualTokens.groupedBackground(context);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final ink = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final doc = _doc;
    final displayTitle = (doc != null && doc.title.trim().isNotEmpty)
        ? doc.title.trim()
        : (widget.title.trim().isNotEmpty ? widget.title.trim() : _fileName);
    final ext = (doc?.fileExtension ?? '').trim();
    final style = kbFileTypeStyle(context, ext);
    final md = (_markdown ?? '').trim();

    return Material(
      color: surface,
      borderRadius: widget.isDialog
          ? BorderRadius.circular(20)
          : const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      elevation: widget.isDialog ? 16 : 0,
      shadowColor: accent.withValues(alpha: 0.18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.isDialog)
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          // 顶部信息栏
          Container(
            padding: EdgeInsets.fromLTRB(
              18,
              widget.isDialog ? 16 : 10,
              12,
              14,
            ),
            decoration: BoxDecoration(
              color: surface,
              border: Border(bottom: BorderSide(color: border, width: 0.8)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: style.bg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(style.icon, size: 20, color: style.fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle.isEmpty ? '知识库文档预览' : displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _MetaTag(
                            label: ext.isEmpty ? '知识库文档' : ext.toUpperCase(),
                            fg: style.fg,
                            bg: style.bg,
                          ),
                          if (doc != null && doc.statusLabel.isNotEmpty)
                            _MetaTag(
                              label: doc.statusLabel,
                              fg: const Color(0xFF059669),
                              bg: const Color(0xFF059669).withValues(alpha: 0.1),
                            ),
                          if (widget.recordedBy.trim().isNotEmpty)
                            _MetaTag(
                              label: '登记人：${widget.recordedBy.trim()}',
                              fg: muted,
                              bg: bg,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: '刷新预览',
                  onPressed: _loading ? null : _load,
                  icon: Icon(Icons.refresh_rounded, size: 18, color: muted),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, size: 19, color: muted),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          // 正文预览区
          Expanded(
            child: ColoredBox(
              color: bg.withValues(alpha: 0.45),
              child: _loading
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: accent,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '正在加载知识库文档内容…',
                            style: TextStyle(fontSize: 12.5, color: muted),
                          ),
                        ],
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 36,
                              color: muted.withValues(alpha: 0.7),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: ink),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded, size: 15),
                              label: const Text('重新加载'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : md.isNotEmpty
                  ? SelectionArea(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                        children: [
                          Container(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: border, width: 0.7),
                            ),
                            child: MeetingMinutesMarkdown(markdown: md),
                          ),
                        ],
                      ),
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: style.bg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.center,
                              child: Icon(style.icon, size: 26, color: style.fg),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '该文件暂不支持直接在线预览正文',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '你可以直接点击下方「引用追问」针对此文档发问，或前往知识库查看原文件。',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          // 底部操作栏
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              widget.isDialog ? 12 : 16 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: border, width: 0.8)),
            ),
            child: Row(
              children: [
                if (md.isNotEmpty)
                  TextButton.icon(
                    onPressed: _copyContent,
                    icon: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 15,
                      color: _copied ? const Color(0xFF059669) : muted,
                    ),
                    label: Text(
                      _copied ? '已复制正文' : '复制正文',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: _copied ? const Color(0xFF059669) : ink,
                      ),
                    ),
                  ),
                const Spacer(),
                if (widget.onOpenFullPage != null) ...[
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onOpenFullPage!();
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                    label: const Text(
                      '打开知识库',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.onQuote != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onQuote!();
                    },
                    icon: const Icon(Icons.format_quote_rounded, size: 15),
                    label: const Text(
                      '引用追问',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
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

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.label, required this.fg, required this.bg});

  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.15,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
