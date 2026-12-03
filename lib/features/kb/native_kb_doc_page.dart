import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../meeting/meeting_minutes_markdown.dart';
import 'kb_document_preview_modal.dart';
import 'native_kb_models.dart';
import 'native_kb_service.dart';

class NativeKbDocPage extends StatefulWidget {
  const NativeKbDocPage({
    super.key,
    required this.session,
    required this.docId,
    this.navigation,
    this.initialDoc,
    this.onBack,
  });

  final AuthSession session;
  final DunesNavigationController? navigation;
  final String docId;
  final NativeKbDocument? initialDoc;

  /// 从会话卡片打开时用 Navigator.pop；知识库内仍走 navigation.popTo('K1')。
  final VoidCallback? onBack;

  @override
  State<NativeKbDocPage> createState() => _NativeKbDocPageState();
}

class _NativeKbDocPageState extends State<NativeKbDocPage> {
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
    _load();
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyMarkdown() async {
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

  Future<void> _load() async {
    if (widget.docId.isEmpty) {
      setState(() {
        _loading = false;
        _error = '文档 ID 无效';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final preview = await _service.loadDocumentPreview(
        docId: widget.docId,
        initialDoc: widget.initialDoc,
      );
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

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _error != null
                  ? _buildError()
                  : _buildBody(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final doc = _doc;
    final ext = (doc?.fileExtension ?? '').trim();
    final style = kbFileTypeStyle(context, ext);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final hasMd = (_markdown ?? '').trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 8, 10, 10),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              DunesColors.borderSoft,
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回',
            onPressed: () {
              if (widget.onBack != null) {
                widget.onBack!();
                return;
              }
              final nav = widget.navigation;
              if (nav != null) {
                nav.popTo('K1');
                return;
              }
              Navigator.of(context).maybePop();
            },
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: style.bg,
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(style.icon, size: 17, color: style.fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc?.title ?? '知识库文档预览',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    context: context,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      ext.isEmpty ? '知识库文档' : ext.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: style.fg,
                      ),
                    ),
                    if (doc != null && doc.statusLabel.isNotEmpty) ...[
                      Text(' · ', style: TextStyle(fontSize: 10.5, color: muted)),
                      Text(
                        doc.statusLabel,
                        style: TextStyle(fontSize: 10.5, color: muted),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (hasMd)
            TextButton.icon(
              onPressed: _copyMarkdown,
              icon: Icon(
                _copied ? Icons.check_rounded : Icons.copy_rounded,
                size: 15,
                color: _copied ? const Color(0xFF059669) : muted,
              ),
              label: Text(
                _copied ? '已复制' : '复制',
                style: TextStyle(
                  fontSize: 12,
                  color: _copied ? const Color(0xFF059669) : muted,
                ),
              ),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
            ),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: Icon(Icons.refresh_rounded, size: 19, color: muted),
            tooltip: '刷新',
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final doc = _doc!;
    final md = _markdown?.trim() ?? '';
    if (md.isNotEmpty) {
      // 渲染 Markdown（勿用 NovaMarkdownBody.documentPreview，那会退化成纯文本）。
      return SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  decoration: BoxDecoration(
                    color: ImVisualTokens.cardSurface(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                      width: 0.8,
                    ),
                  ),
                  child: MeetingMinutesMarkdown(markdown: md),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final style = kbFileTypeStyle(context, doc.fileExtension);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: style.bg,
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Icon(style.icon, size: 28, color: style.fg),
            ),
            const SizedBox(height: 12),
            Text(
              doc.title.isNotEmpty ? doc.title : _fileName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '暂无法在线预览此文档内容',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
