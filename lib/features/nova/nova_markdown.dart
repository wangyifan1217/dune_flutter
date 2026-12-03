import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/dunes_theme.dart';
import '../shell/dunes_toast.dart';
import 'nova_deliverable.dart';
import 'nova_media.dart';

/// 云枢 AI 回复富文本渲染（对齐 WebView `renderNovaBodyHtml`）。
class NovaMarkdownBody extends StatelessWidget {
  const NovaMarkdownBody({
    super.key,
    required this.text,
    this.streaming = false,
    this.mediaResolver,
    this.documentPreview = false,
    this.manageSelection = true,
    this.onContinueEditFile,
  });

  final String text;
  final bool streaming;
  final NovaMediaResolver? mediaResolver;

  /// 全文档预览（知识库 / Nova 附件 MD）：弱化链接样式，避免满屏下划线。
  final bool documentPreview;

  /// 会话气泡外层已经包了 SelectionArea 时关掉，避免两层选区抢节选复制。
  final bool manageSelection;

  /// 点击交付物卡片上的「继续修改」时回调，预填输入框引用该文件。
  final ValueChanged<NovaDeliverableItem>? onContinueEditFile;

  static TextStyle _documentPreviewStyle(BuildContext context) => TextStyle(
    fontFamily: 'Noto Sans SC',
    fontSize: 13,
    color: DunesColors.resolve(context, DunesColors.text),
    height: 1.65,
    decoration: TextDecoration.none,
  );

  @override
  Widget build(BuildContext context) {
    final prep = prepareNovaAssistantBody(text);
    var raw = prep.raw;
    if (raw.isEmpty && prep.toolRaw.isNotEmpty) {
      raw = stripNovaToolCallLeak(prep.toolRaw);
    }
    if (raw.isEmpty) {
      return streaming
          ? Text(
              '…',
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            )
          : const SizedBox.shrink();
    }

    // 全文档预览：纯文本 + 中文字体，避免 Geist 缺字黄线、链接下划线。
    if (documentPreview) {
      return SelectableText(raw, style: _documentPreviewStyle(context));
    }

    final shownNames = <String>{};
    final shownUrls = <String>{};
    final widgets = <Widget>[];
    final plannedExtraFiles = collectNovaExtraFiles(
      prep.raw,
      const {},
      const {},
      toolRaw: prep.toolRaw,
    );
    final displayText = plannedExtraFiles.isEmpty
        ? raw
        : stripRedundantNovaDownloadLinks(raw, plannedExtraFiles);

    if (displayText.contains('```')) {
      for (final part in splitNovaMarkdownFences(displayText)) {
        if (part.isCode) {
          widgets.add(
            NovaCodeBlock(
              language: part.lang,
              code: part.body,
              partial: streaming && part.open,
            ),
          );
        } else {
          widgets.addAll(
            _renderInlineSegment(context, part.body, shownNames, shownUrls),
          );
        }
      }
    } else if (displayText.isNotEmpty) {
      widgets.addAll(
        _renderInlineSegment(context, displayText, shownNames, shownUrls),
      );
    }

    for (final f in plannedExtraFiles) {
      if (shownNames.contains(f.name)) continue;
      if (f.url.isNotEmpty && shownUrls.contains(f.url)) continue;
      widgets.add(_deliverableCard(context, f, shownNames, shownUrls));
    }

    if (widgets.isEmpty) {
      return streaming
          ? Text(
              '…',
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            )
          : const SizedBox.shrink();
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
    if (!manageSelection) return body;
    return SelectionArea(child: body);
  }

  List<Widget> _renderInlineSegment(
    BuildContext context,
    String body,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    var raw = body.replaceAll(RegExp(r'\]\s*\n+\s*\('), '](');
    raw = normalizeNovaMarkdownLayout(raw);
    if (raw.trim().isEmpty) return const [];

    var file = tryParseHermesFileJson(raw) ?? tryParseMarkdownFileLink(raw);
    var rest = '';
    if (file == null) {
      final block = RegExp(
        r'\{[\s\S]*"(?:download_url|chat_link|display_filename)"[\s\S]*\}',
      ).firstMatch(raw);
      if (block != null) {
        file = tryParseHermesFileJson(block.group(0)!);
        rest = raw.replaceFirst(block.group(0)!, '').trim();
      }
    }
    if (file != null && file.url.isNotEmpty) {
      final widgets = <Widget>[];
      if (rest.isNotEmpty)
        widgets.addAll(
          _renderInlineSegment(context, rest, shownNames, shownUrls),
        );
      widgets.add(
        _deliverableCard(context, file.copyWithExt(), shownNames, shownUrls),
      );
      return widgets;
    }

    final linkRe = RegExp(
      r'\[([^\]]+)\]\((https?:[^)\s]+)\)',
      caseSensitive: false,
    );
    if (linkRe.hasMatch(raw)) {
      final widgets = <Widget>[];
      var last = 0;
      for (final m in linkRe.allMatches(raw)) {
        if (m.start > last) {
          widgets.addAll(
            _renderPlainOrBlock(
              context,
              raw.substring(last, m.start),
              shownNames,
              shownUrls,
            ),
          );
        }
        widgets.add(
          _markdownLinkCard(
            context,
            m.group(1)!,
            m.group(2)!,
            shownNames,
            shownUrls,
          ),
        );
        last = m.end;
      }
      if (last < raw.length) {
        widgets.addAll(
          _renderPlainOrBlock(
            context,
            raw.substring(last),
            shownNames,
            shownUrls,
          ),
        );
      }
      return widgets;
    }

    final bareRe = RegExp(
      r'\((https?:\/\/[^)\s]+\.(?:jpe?g|png|gif|webp|svg)(?:\?[^)\s]*)?)\)',
      caseSensitive: false,
    );
    if (bareRe.hasMatch(raw)) {
      final widgets = <Widget>[];
      var last = 0;
      for (final m in bareRe.allMatches(raw)) {
        if (m.start > last) {
          widgets.addAll(
            _renderPlainOrBlock(
              context,
              raw.substring(last, m.start),
              shownNames,
              shownUrls,
            ),
          );
        }
        final u = m.group(1)!;
        var nm = '图片';
        try {
          nm = Uri.decodeComponent(u.split('/').last.split('?').first);
        } catch (_) {}
        widgets.add(
          _imageCard(
            context,
            NovaDeliverableItem(url: u, name: nm, ext: novaFileExt(u)),
            shownNames,
            shownUrls,
          ),
        );
        last = m.end;
      }
      if (last < raw.length) {
        widgets.addAll(
          _renderPlainOrBlock(
            context,
            raw.substring(last),
            shownNames,
            shownUrls,
          ),
        );
      }
      return widgets;
    }

    final withFiles = _renderTextWithGeneratedFiles(
      context,
      raw,
      shownNames,
      shownUrls,
    );
    if (withFiles.isNotEmpty) return withFiles;

    return _renderPlainOrBlock(context, raw, shownNames, shownUrls);
  }

  List<Widget> _renderTextWithGeneratedFiles(
    BuildContext context,
    String raw,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    if (raw.trim().isEmpty || extractNovaMarkdownFileLinks(raw).isNotEmpty)
      return const [];
    final re = novaGeneratedFilePathRe();
    if (!re.hasMatch(raw)) return const [];

    final widgets = <Widget>[];
    var last = 0;
    for (final m in re.allMatches(raw)) {
      if (m.start > last) {
        widgets.add(
          _NovaMarkdownInline(
            text: raw.substring(last, m.start),
            documentPreview: documentPreview,
          ),
        );
      }
      final path = m.group(1)!;
      final name = path.split('/').last;
      widgets.add(
        _fileCard(
          context,
          NovaDeliverableItem(
            agentPath: path,
            path: path,
            name: name,
            ext: novaFileExt(name),
          ),
          shownNames,
          shownUrls,
        ),
      );
      last = m.end;
    }
    if (last < raw.length) {
      widgets.add(
        _NovaMarkdownInline(
          text: raw.substring(last),
          documentPreview: documentPreview,
        ),
      );
    }
    return widgets;
  }

  List<Widget> _renderPlainOrBlock(
    BuildContext context,
    String raw,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    if (RegExp(r'^\s*#{1,3}\s', multiLine: true).hasMatch(raw) ||
        RegExp(r'^\s*(?:[-*•]|\d+[.)])\s', multiLine: true).hasMatch(raw) ||
        _containsMarkdownTable(raw)) {
      return [
        _NovaMarkdownBlock(
          text: raw,
          documentPreview: documentPreview,
          onImage: (item) => _imageCard(context, item, shownNames, shownUrls),
        ),
      ];
    }
    return [
      _NovaMarkdownInline(
        text: raw,
        documentPreview: documentPreview,
        onImage: (item) => _imageCard(context, item, shownNames, shownUrls),
        onFileLink: (label, url) =>
            _markdownLinkCard(context, label, url, shownNames, shownUrls),
      ),
    ];
  }

  Widget _markdownLinkCard(
    BuildContext context,
    String label,
    String url,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    final item = NovaDeliverableItem(
      url: url,
      name: label,
      ext: novaFileExt(label).isNotEmpty
          ? novaFileExt(label)
          : novaFileExt(url.split('?').first),
    );
    if (novaIsImageFile(item))
      return _imageCard(context, item, shownNames, shownUrls);
    if (novaShouldRenderLinkAsFileCard(label, url)) {
      return _fileCard(context, item, shownNames, shownUrls);
    }
    return _NovaMarkdownInline(
      text: '[$label]($url)',
      linkOnly: true,
      documentPreview: documentPreview,
    );
  }

  Widget _deliverableCard(
    BuildContext context,
    NovaDeliverableItem file,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    if (novaIsImageFile(file))
      return _imageCard(context, file, shownNames, shownUrls);
    return _fileCard(context, file, shownNames, shownUrls);
  }

  Widget _imageCard(
    BuildContext context,
    NovaDeliverableItem file,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    shownNames.add(file.name);
    if (file.url.isNotEmpty) shownUrls.add(file.url);
    if (mediaResolver == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          file.name,
          style: DunesTypography.sans(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text2),
            context: context,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: NovaC4ImageCard(
        resolver: mediaResolver!,
        url: file.url,
        fileName: sanitizeNovaDeliverableName(file.name),
        agentPath: file.effectiveAgentPath,
        agentPathCandidates: file.agentPathCandidates,
      ),
    );
  }

  Widget _fileCard(
    BuildContext context,
    NovaDeliverableItem file,
    Set<String> shownNames,
    Set<String> shownUrls,
  ) {
    shownNames.add(file.name);
    if (file.url.isNotEmpty) shownUrls.add(file.url);
    if (mediaResolver == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          file.name,
          style: DunesTypography.sans(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text2),
            context: context,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: NovaC4DeliverableFileCard(
        resolver: mediaResolver!,
        file: file,
        onContinueEdit: onContinueEditFile != null
            ? () => onContinueEditFile!(file)
            : null,
      ),
    );
  }
}

/// 代码块（对齐 WebView `.nova-code-block`，含复制按钮）。
class NovaCodeBlock extends StatelessWidget {
  const NovaCodeBlock({
    super.key,
    required this.language,
    required this.code,
    this.partial = false,
  });

  final String language;
  final String code;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final lang = language.trim().isEmpty ? 'text' : language.trim();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFF1E1E2E),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: partial
              ? DunesColors.resolve(
                  context,
                  const Color(0x592F5D62),
                  role: DunesColorRole.border,
                )
              : DunesColors.resolve(
                  context,
                  const Color(0x1F0F172A),
                  role: DunesColorRole.border,
                ),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                Color(0x0AFFFFFF),
                role: DunesColorRole.surface,
              ),
              border: Border(
                bottom: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    Color(0x14FFFFFF),
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            ),
            child: Row(
              children: [
                Text(
                  lang.toUpperCase(),
                  style: DunesTypography.mono(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(
                      context,
                      const Color(0x8CFFFFFF),
                    ),
                    letterSpacing: 0.04 * 11,
                    context: context,
                  ),
                ),
                const Spacer(),
                Material(
                  color: DunesColors.resolve(
                    context,
                    const Color(0x0FFFFFFF),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      if (context.mounted) {
                        showDunesToast(
                          context,
                          '已复制',
                          duration: const Duration(milliseconds: 1200),
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: DunesColors.resolveNullable(
                              context,
                              Color(0xD9FFFFFF),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '复制',
                            style: DunesTypography.sans(
                              fontSize: 11,
                              color: DunesColors.resolve(
                                context,
                                const Color(0xD9FFFFFF),
                              ),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Text(
              code + (partial ? '▍' : ''),
              style: DunesTypography.mono(
                fontSize: 12,
                color: DunesColors.resolve(context, const Color(0xFFE8EEED)),
                height: 1.5,
                context: context,
              ),
            ),
          ),
          if (partial)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '代码生成中…',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, const Color(0x8CFFFFFF)),
                  context: context,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NovaMarkdownBlock extends StatelessWidget {
  const _NovaMarkdownBlock({
    required this.text,
    required this.onImage,
    this.documentPreview = false,
  });

  final String text;
  final Widget Function(NovaDeliverableItem item) onImage;
  final bool documentPreview;

  @override
  Widget build(BuildContext context) {
    final normalized = normalizeNovaMarkdownLayout(text);
    final lines = normalized.split('\n');
    final children = <Widget>[];
    var listItems = <Widget>[];

    void flushList() {
      if (listItems.isEmpty) return;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 0, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: listItems,
          ),
        ),
      );
      listItems = [];
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        flushList();
        continue;
      }
      if (_isMarkdownTableLine(trimmed) &&
          i + 1 < lines.length &&
          _isMarkdownTableSeparator(lines[i + 1].trim())) {
        flushList();
        final tableRows = <List<String>>[_splitMarkdownTableRow(trimmed)];
        i++;
        while (i + 1 < lines.length &&
            _isMarkdownTableLine(lines[i + 1].trim())) {
          tableRows.add(_splitMarkdownTableRow(lines[++i].trim()));
        }
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _NovaMarkdownTable(rows: tableRows),
          ),
        );
        continue;
      }
      // Skip lone "#" / "##" lines (empty heading markers).
      if (RegExp(r'^#{1,3}\s*$').hasMatch(trimmed)) continue;
      final hm = RegExp(r'^(#{1,3})\s*(.+)$').firstMatch(trimmed);
      if (hm != null) {
        flushList();
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            child: _NovaMarkdownInline(
              text: hm.group(2)!,
              headingLevel: hm.group(1)!.length,
              documentPreview: documentPreview,
              onImage: onImage,
            ),
          ),
        );
        continue;
      }
      final lm = RegExp(r'^[-*•]\s+(.+)$').firstMatch(trimmed);
      if (lm != null) {
        listItems.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '• ',
                  style: TextStyle(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text),
                    height: 1.6,
                  ),
                ),
                Expanded(
                  child: _NovaMarkdownInline(
                    text: lm.group(1)!,
                    documentPreview: documentPreview,
                    onImage: onImage,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      final ordered = RegExp(r'^(\d+)[.)]\s+(.+)$').firstMatch(trimmed);
      if (ordered != null) {
        listItems.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${ordered.group(1)}. ',
                  style: TextStyle(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text),
                    height: 1.6,
                  ),
                ),
                Expanded(
                  child: _NovaMarkdownInline(
                    text: ordered.group(2)!,
                    documentPreview: documentPreview,
                    onImage: onImage,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      flushList();
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _NovaMarkdownInline(
            text: trimmed,
            documentPreview: documentPreview,
            onImage: onImage,
          ),
        ),
      );
    }
    flushList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

bool _containsMarkdownTable(String raw) {
  final lines = raw.split('\n');
  for (var i = 0; i + 1 < lines.length; i++) {
    if (_isMarkdownTableLine(lines[i].trim()) &&
        _isMarkdownTableSeparator(lines[i + 1].trim())) {
      return true;
    }
  }
  return false;
}

bool _isMarkdownTableLine(String line) =>
    line.startsWith('|') && line.contains('|', 1);

bool _isMarkdownTableSeparator(String line) {
  if (!_isMarkdownTableLine(line)) return false;
  final cells = _splitMarkdownTableRow(line);
  return cells.isNotEmpty &&
      cells.every((cell) => RegExp(r'^:?-{3,}:?$').hasMatch(cell.trim()));
}

List<String> _splitMarkdownTableRow(String line) {
  var value = line.trim();
  if (value.startsWith('|')) value = value.substring(1);
  if (value.endsWith('|')) value = value.substring(0, value.length - 1);
  return value.split('|').map((cell) => cell.trim()).toList(growable: false);
}

class _NovaMarkdownTable extends StatelessWidget {
  const _NovaMarkdownTable({required this.rows});

  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final columnCount = rows.fold<int>(
      0,
      (count, row) => row.length > count ? row.length : count,
    );
    if (columnCount == 0) return const SizedBox.shrink();
    final borderColor = DunesColors.resolve(
      context,
      DunesColors.border.withValues(alpha: 0.72),
    );
    final headerColor = DunesColors.resolve(context, DunesColors.bgCard);
    final bodyColor = DunesColors.resolve(context, DunesColors.bgApp);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: borderColor, width: 0.7),
          children: [
            for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
              TableRow(
                decoration: BoxDecoration(
                  color: rowIndex == 0 ? headerColor : bodyColor,
                ),
                children: [
                  for (
                    var columnIndex = 0;
                    columnIndex < columnCount;
                    columnIndex++
                  )
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 54,
                        maxWidth: 260,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 7,
                        ),
                        child: _NovaMarkdownInline(
                          text: columnIndex < rows[rowIndex].length
                              ? rows[rowIndex][columnIndex]
                              : '',
                          documentPreview: false,
                          onImage: (_) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _NovaMarkdownInline extends StatelessWidget {
  const _NovaMarkdownInline({
    required this.text,
    this.headingLevel = 0,
    this.linkOnly = false,
    this.documentPreview = false,
    this.onImage,
    this.onFileLink,
  });

  final String text;
  final int headingLevel;
  final bool linkOnly;
  final bool documentPreview;
  final Widget Function(NovaDeliverableItem item)? onImage;
  final Widget Function(String label, String url)? onFileLink;

  TextStyle _baseStyle(BuildContext context) => DunesTypography.sans(
    fontSize: headingLevel == 1
        ? 20
        : headingLevel == 2
        ? 18
        : headingLevel == 3
        ? 16
        : 15,
    fontWeight: headingLevel > 0 ? FontWeight.w700 : FontWeight.w400,
    color: DunesColors.resolve(context, DunesColors.text),
    height: headingLevel > 0 ? 1.4 : 1.6,
    context: context,
  );

  @override
  Widget build(BuildContext context) {
    if (documentPreview) {
      return Text(text, style: _baseStyle(context));
    }
    if (onImage != null &&
        RegExp(r'!\[[^\]]*\]\(https?:', caseSensitive: false).hasMatch(text)) {
      return _buildWithImageWidgets(context);
    }
    final spans = <InlineSpan>[];
    _parseInline(text, spans, context);
    final span = TextSpan(style: _baseStyle(context), children: spans);
    // 会话气泡外层已有 SelectionArea。这里再用 SelectableText 会抢选区，
    // 节选后复制得到整段或错位文本。
    return Text.rich(span);
  }

  Widget _buildWithImageWidgets(BuildContext context) {
    final widgets = <Widget>[];
    final imgRe = RegExp(
      r'!\[([^\]]*)\]\((https?:[^)\s]+)\)',
      caseSensitive: false,
    );
    var idx = 0;
    for (final m in imgRe.allMatches(text)) {
      if (m.start > idx) {
        widgets.add(
          _NovaMarkdownInline(
            text: text.substring(idx, m.start),
            documentPreview: documentPreview,
          ),
        );
      }
      var nm = m.group(1)?.trim() ?? '';
      if (nm.isEmpty) {
        try {
          nm = Uri.decodeComponent(
            m.group(2)!.split('/').last.split('?').first,
          );
        } catch (_) {
          nm = '图片';
        }
      }
      widgets.add(
        onImage!(
          NovaDeliverableItem(
            url: m.group(2)!,
            name: nm,
            ext: novaFileExt(m.group(2)!),
          ),
        ),
      );
      idx = m.end;
    }
    if (idx < text.length) {
      widgets.add(
        _NovaMarkdownInline(
          text: text.substring(idx),
          documentPreview: documentPreview,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  TextStyle _linkTextStyle(BuildContext context) {
    if (documentPreview) {
      return TextStyle(color: DunesColors.resolve(context, DunesColors.accent));
    }
    return TextStyle(
      color: DunesColors.resolve(context, DunesColors.accentDeep),
      decoration: TextDecoration.underline,
    );
  }

  void _parseInline(String input, List<InlineSpan> out, BuildContext context) {
    final re = RegExp(
      r'(\*\*.+?\*\*|\*.+?\*|`[^`\n]+`|\[([^\]]+)\]\((https?:[^)\s]+)\)|!\[([^\]]*)\]\((https?:[^)\s]+)\))',
    );
    var idx = 0;
    for (final m in re.allMatches(input)) {
      if (m.start > idx) {
        out.add(TextSpan(text: input.substring(idx, m.start)));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        out.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.accentDeep),
            ),
          ),
        );
      } else if (token.startsWith('*') &&
          token.endsWith('*') &&
          !token.startsWith('**')) {
        out.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        // 行内代码必须是真实文字。WidgetSpan 在选区里会变成占位符，节选复制会错位。
        out.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style:
                DunesTypography.mono(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.accentDeep),
                  context: context,
                ).copyWith(
                  backgroundColor: DunesColors.resolve(
                    context,
                    const Color(0x142F5D62),
                    role: DunesColorRole.surface,
                  ),
                ),
          ),
        );
      } else if (token.startsWith('![')) {
        // 图片由上层 onImage 处理；此处跳过
        final url = m.group(5);
        if (url != null && onImage == null) {
          out.add(
            TextSpan(
              text: url,
              style: _linkTextStyle(context),
              recognizer: TapGestureRecognizer()
                ..onTap = () => launchUrl(Uri.parse(url)),
            ),
          );
        }
      } else if (token.startsWith('[')) {
        final label = m.group(2)!;
        final url = m.group(3)!;
        if (onFileLink != null &&
            (novaShouldRenderLinkAsFileCard(label, url) ||
                novaIsImageExt(novaFileExt(url)))) {
          // 由 block 层处理
          out.add(TextSpan(text: label));
        } else {
          out.add(
            TextSpan(
              text: label,
              style: _linkTextStyle(context),
              recognizer: TapGestureRecognizer()
                ..onTap = () => launchUrl(Uri.parse(url)),
            ),
          );
        }
      } else {
        out.add(TextSpan(text: token));
      }
      idx = m.end;
    }
    if (idx < input.length) {
      final tail = input.substring(idx);
      out.add(TextSpan(text: tail.replaceAll('\n', linkOnly ? '' : '\n')));
    }
  }
}
