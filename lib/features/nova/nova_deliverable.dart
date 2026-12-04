import 'dart:convert';

import 'package:flutter/material.dart';

import 'nova_stream_parser.dart';
import 'nova_reply_presentation.dart';

/// 云枢回复中的可交付物（图片 / 文件），对齐 WebView `renderNovaImageCard` / `renderNovaFileCard`。
class NovaDeliverableItem {
  const NovaDeliverableItem({
    this.url = '',
    required this.name,
    this.ext = '',
    this.agentPath = '',
    this.path = '',
    this.agentPathCandidates = const <String>[],
  });

  final String url;
  final String name;
  final String ext;
  final String agentPath;
  final String path;
  final List<String> agentPathCandidates;

  String get effectiveAgentPath => agentPath.isNotEmpty ? agentPath : path;

  NovaDeliverableItem copyWithExt() {
    if (ext.isNotEmpty) return this;
    final e = novaFileExt(name).isNotEmpty
        ? novaFileExt(name)
        : novaFileExt(url.split('?').first);
    return NovaDeliverableItem(
      url: url,
      name: name,
      ext: e,
      agentPath: agentPath,
      path: path,
      agentPathCandidates: agentPathCandidates,
    );
  }
}

String sanitizeNovaDeliverableName(String name) {
  var s = name.trim();
  s = s.replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1)!);
  s = s.replaceAll('*', '');
  return s.trim().isEmpty ? 'image' : s.trim();
}

bool novaImageUrlNeedsAuthFetch(String url) {
  final u = url.trim();
  if (u.isEmpty) return false;
  // /v1/files/download 端点要求携带授权头，即便域名公网可达也不能跳过鉴权。
  if (RegExp(r'/v1/files/download', caseSensitive: false).hasMatch(u)) {
    return true;
  }
  return false;
}

String normalizeNovaBodyText(String text) {
  return text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .trim();
}

String sanitizeNovaBody(String text) {
  var s = normalizeNovaBodyText(text);
  s = s.replaceFirst(RegExp(r'^助手\s*[·•]\s*', unicode: true), '');
  s = s.replaceFirst(RegExp(r'^助手\s+', unicode: true), '');
  return s.trim();
}

String stripNovaToolCallLeak(String text) {
  if (text.isEmpty) return '';
  var s = text;
  s = s.replaceAll(
    RegExp(
      r'<\s*tool_calls[\s\S]*?<\s*/\s*tool_calls\s*>',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(
    RegExp(r'<\s*tool_call[\s\S]*?<\s*/\s*tool_call\s*>', caseSensitive: false),
    '',
  );
  s = s.replaceAll(
    RegExp(r'<\s*invoke[\s\S]*?<\s*/\s*invoke\s*>', caseSensitive: false),
    '',
  );
  s = s.replaceAll(
    RegExp(r'<\s*parameter[\s\S]*?<\s*/\s*parameter\s*>', caseSensitive: false),
    '',
  );
  s = s.replaceAll(
    RegExp(
      r'\btool_calls\s*>[\s\S]*?(?:>\s*/\s*tool_calls\s*>|>\s*tool_calls\s*>)',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(
    RegExp(
      r'''\binvoke\s*name\s*=\s*["'][^"']+["'][\s\S]*?(?:>\s*/\s*invoke\s*>|>\s*invoke\s*>)''',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(
    RegExp(
      r'''(?:parameter\s*name\s*=|parametername\s*=)\s*["'][^"']+["'][\s\S]*?>\s*parameter\s*>''',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(RegExp(r'<\/?tool_calls\s*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<\/?invoke\s*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<\/?parameter\s*>', caseSensitive: false), '');
  return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// 复制/转发用的正文：去掉工具调用泄漏，与气泡里实际显示的文字一致。
final _novaMarkdownSyntax = RegExp(
  // 块级：标题、列表、引用、代码块、表格行
  r'(^|\n)[ \t]{0,3}(#{1,6}[ \t]|[-*+][ \t]|\d+[.)][ \t]|>[ \t]?|```|\|.*\|)'
  // 行内：加粗、行内代码、链接/图片、删除线、颜色标签
  r'|\*\*[^*\n]+\*\*|__[^_\n]+__|`[^`\n]+`|!?\[[^\]\n]+\]\([^)\s]+\)|~~[^~\n]+~~|<color',
);

/// 回复是否真的带 Markdown 排版。纯文字转发到 IM 时按普通文字消息发送：
/// 气泡宽度随内容自适应，并且可以像普通消息一样选取、复制。
bool novaTextHasMarkdown(String text) =>
    _novaMarkdownSyntax.hasMatch(text.trim());

String novaAssistantCopyText(String body) {
  final prep = prepareNovaAssistantBody(body);
  final shown = prep.raw.trim();
  if (shown.isNotEmpty) {
    return NovaLighthouseReplyPresentation.tryParse(shown)?.copyText ?? shown;
  }
  return stripNovaToolCallLeak(prep.toolRaw).trim();
}

({String raw, String toolRaw}) prepareNovaAssistantBody(String body) {
  final split = splitNovaReasoningReply(body, finalPass: true);
  final reply = stripHermesProgressLines(
    sanitizeNovaBody(split.reply.isNotEmpty ? split.reply : body),
  );
  if (reply.isEmpty) return (raw: '', toolRaw: '');
  return (raw: stripNovaToolCallLeak(reply), toolRaw: reply);
}

String novaFileExt(String name) {
  final path = name.split('?').first;
  final i = path.lastIndexOf('.');
  return i >= 0 ? path.substring(i + 1).toLowerCase() : '';
}

bool novaIsImageExt(String ext) {
  return RegExp(
    r'^(jpe?g|png|gif|webp|svg|bmp)$',
    caseSensitive: false,
  ).hasMatch(ext);
}

bool novaIsDeliverableFileExt(String ext) {
  return RegExp(
    r'^(md|txt|html?|pdf|docx?|xlsx?|csv|json|xml|yaml|yml|zip|rar|7z|pptx?)$',
    caseSensitive: false,
  ).hasMatch(ext);
}

bool novaIsImageFile(NovaDeliverableItem file) {
  if (file.url.isEmpty) return false;
  return novaIsImageExt(file.ext) || novaIsImageExt(novaFileExt(file.url));
}

bool novaShouldRenderLinkAsFileCard(String label, String url) {
  if (!RegExp(r'^https?:', caseSensitive: false).hasMatch(url) &&
      !RegExp(r'^/ai/assistant/artifacts/\d+$').hasMatch(url)) {
    return false;
  }
  final ext = novaFileExt(label).isNotEmpty
      ? novaFileExt(label)
      : novaFileExt(url.split('?').first);
  return ext.isNotEmpty &&
      !novaIsImageExt(ext) &&
      novaIsDeliverableFileExt(ext);
}

IconData novaFileIconData(String ext) {
  switch (ext.toLowerCase()) {
    case 'html':
    case 'htm':
      return Icons.code;
    case 'pdf':
      return Icons.picture_as_pdf_outlined;
    case 'doc':
    case 'docx':
      return Icons.description_outlined;
    case 'xls':
    case 'xlsx':
      return Icons.table_chart_outlined;
    case 'zip':
    case 'rar':
    case '7z':
      return Icons.folder_zip_outlined;
    case 'md':
    case 'txt':
      return Icons.article_outlined;
    default:
      if (novaIsImageExt(ext)) return Icons.photo_outlined;
      return Icons.insert_drive_file_outlined;
  }
}

String _extractUrlFromMarkdownLink(String link) {
  final m = RegExp(r'\((https?:[^)\s]+)\)').firstMatch(link);
  return m?.group(1)?.trim() ?? '';
}

String _extractNameFromMarkdownLink(String link) {
  final m = RegExp(r'^\[([^\]]+)\]').firstMatch(link.trim());
  return m?.group(1)?.trim() ?? '';
}

NovaDeliverableItem? tryParseHermesFileJson(String text) {
  final raw = normalizeNovaBodyText(text);
  if (raw.isEmpty) return null;

  NovaDeliverableItem? fromObj(Map<String, dynamic> o) {
    var url = (o['download_url'] ?? o['downloadUrl'] ?? '').toString().trim();
    if (url.isEmpty) {
      url = _extractUrlFromMarkdownLink(
        (o['chat_link'] ?? o['chatLink'] ?? '').toString(),
      );
    }
    var name = (o['display_filename'] ?? o['displayFilename'] ?? '')
        .toString()
        .trim();
    if (name.isEmpty) {
      name = _extractNameFromMarkdownLink(
        (o['chat_link'] ?? o['chatLink'] ?? '').toString(),
      );
    }
    if (url.isEmpty && name.isEmpty) return null;
    if (name.isEmpty && url.isNotEmpty) {
      try {
        name = Uri.decodeComponent(url.split('/').last.split('?').first);
      } catch (_) {
        name = '文件';
      }
    }
    name = sanitizeNovaDeliverableName(name.isEmpty ? '文件' : name);
    return NovaDeliverableItem(url: url, name: name, ext: novaFileExt(name));
  }

  try {
    final direct = fromObj(jsonDecode(raw) as Map<String, dynamic>);
    if (direct != null && direct.url.isNotEmpty) return direct;
  } catch (_) {}

  final block = RegExp(
    r'\{[\s\S]*"(?:download_url|chat_link|display_filename)"[\s\S]*\}',
  ).firstMatch(raw);
  if (block != null) {
    try {
      final inner = fromObj(
        jsonDecode(block.group(0)!) as Map<String, dynamic>,
      );
      if (inner != null && inner.url.isNotEmpty) return inner;
    } catch (_) {}
  }
  return null;
}

NovaDeliverableItem? tryParseMarkdownFileLink(String text) {
  final raw = normalizeNovaBodyText(text);
  final m = RegExp(
    r'^\[([^\]]+)\]\((https?:[^)\s]+|/ai/assistant/artifacts/\d+)\)\s*$',
  ).firstMatch(raw);
  if (m == null) return null;
  return NovaDeliverableItem(
    url: m.group(2)!,
    name: m.group(1)!,
    ext: novaFileExt(m.group(1)!).isNotEmpty
        ? novaFileExt(m.group(1)!)
        : novaFileExt(m.group(2)!),
  );
}

const _novaGenFileExt =
    r'md|txt|html?|pdf|docx?|xlsx?|csv|json|xml|yaml|yml|zip|rar|7z|png|jpe?g|gif|webp|svg|pptx?';

RegExp novaGeneratedFilePathRe() {
  return RegExp(
    r'((?:/[\w\u4e00-\u9fff()._-]+)+\.(?:' + _novaGenFileExt + r'))',
    caseSensitive: false,
  );
}

List<NovaDeliverableItem> extractNovaMarkdownFileLinks(String text) {
  final files = <NovaDeliverableItem>[];
  final seen = <String>{};
  final re = RegExp(
    r'\[([^\]]+)\]\((https?:[^)\s]+|/ai/assistant/artifacts/\d+)\)',
    caseSensitive: false,
  );
  for (final m in re.allMatches(text)) {
    final name = m.group(1)?.trim() ?? '文件';
    final url = m.group(2)?.trim() ?? '';
    if (url.isEmpty) continue;
    final ext = novaFileExt(name).isNotEmpty
        ? novaFileExt(name)
        : novaFileExt(url.split('?').first);
    if (ext.isEmpty || novaIsImageExt(ext) || !novaIsDeliverableFileExt(ext))
      continue;
    if (seen.contains(url)) continue;
    seen.add(url);
    files.add(NovaDeliverableItem(url: url, name: name, ext: ext));
  }
  return files;
}

final RegExp _novaBareFileUrlRe = RegExp(
  r'''(https?://)?([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+(?:/[^\s<>'"()\[\]：:，。！？；]*?)\.(?:docx?|xlsx?|pptx?|pdf|md|txt|csv|json|xml|yaml|yml|zip|rar|7z|html?))(\?[A-Za-z0-9_=&%.~+/-]+)?''',
  caseSensitive: false,
);

/// 提取正文中裸露的文件直链（包含省略 https:// 协议头的域名链接，如
/// `image.heunion.com/zdfiles/nova/generated/Energy_BP_港股上市.docx`）。
List<NovaDeliverableItem> extractNovaBareFileUrls(String text) {
  final raw = normalizeNovaBodyText(text);
  if (raw.isEmpty) return const [];
  final files = <NovaDeliverableItem>[];
  final seenUrl = <String>{};
  for (final m in _novaBareFileUrlRe.allMatches(raw)) {
    // 跳过已经在 Markdown 链接 `](url)` 里的 URL。
    if (m.start >= 2 && raw.substring(m.start - 2, m.start) == '](') {
      continue;
    }
    final scheme = (m.group(1) ?? '').trim();
    final hostAndPath = (m.group(2) ?? '').trim();
    final query = (m.group(3) ?? '').trim();
    if (hostAndPath.isEmpty) continue;
    final fullUrl =
        '${scheme.isNotEmpty ? scheme : 'https://'}$hostAndPath$query';
    if (seenUrl.contains(fullUrl)) continue;
    var name = hostAndPath.split('/').last;
    try {
      name = Uri.decodeComponent(name);
    } catch (_) {}
    name = sanitizeNovaDeliverableName(name);
    final ext = novaFileExt(name);
    if (ext.isEmpty || novaIsImageExt(ext) || !novaIsDeliverableFileExt(ext)) {
      continue;
    }
    seenUrl.add(fullUrl);
    files.add(NovaDeliverableItem(url: fullUrl, name: name, ext: ext));
  }
  return files;
}

List<NovaDeliverableItem> extractNovaToolCallFiles(String text) {
  if (!RegExp(
    r'tool_calls|invoke|write_file|parametername',
    caseSensitive: false,
  ).hasMatch(text)) {
    return const [];
  }
  final files = <NovaDeliverableItem>[];
  final seen = <String>{};
  final re = RegExp(
    r'''(?:parameter\s*name\s*=\s*["']path["']|parametername\s*=\s*["']path["']|["']path["'][^>]*>)\s*(\/[\w./-]+\.\w+)''',
    caseSensitive: false,
  );
  for (final m in re.allMatches(text)) {
    final path = m.group(1)?.trim() ?? '';
    if (path.isEmpty || seen.contains(path)) continue;
    seen.add(path);
    final name = path.split('/').last;
    files.add(
      NovaDeliverableItem(
        path: path,
        agentPath: path,
        name: name,
        ext: novaFileExt(name),
      ),
    );
  }
  return files;
}

List<NovaDeliverableItem> extractNovaGeneratedFiles(String text) {
  final raw = normalizeNovaBodyText(text);
  if (raw.isEmpty) return const [];
  if (extractNovaMarkdownFileLinks(raw).isNotEmpty) return const [];
  final files = <NovaDeliverableItem>[];
  final seen = <String>{};
  for (final m in novaGeneratedFilePathRe().allMatches(raw)) {
    final path = m.group(1)!;
    if (seen.contains(path)) continue;
    seen.add(path);
    final name = path.split('/').last;
    files.add(
      NovaDeliverableItem(
        path: path,
        agentPath: path,
        name: name,
        ext: novaFileExt(name),
      ),
    );
  }
  return files;
}

List<String> guessNovaAgentPaths(String name) {
  name = name.trim();
  if (name.isEmpty) return const [];
  final base = name.split('/').last;
  final out = <String>[];
  for (final p in [
    name,
    base,
    '/opt/data/$base',
    '/workspace/$base',
    '/tmp/$base',
    '/root/$base',
  ]) {
    if (p.isNotEmpty && !out.contains(p)) out.add(p);
  }
  return out;
}

/// 知识库会议纪要文件名，不是 Nova agent 交付物。
bool isNovaKbMinutesReferenceFilename(String name) {
  final base = sanitizeNovaDeliverableName(name).split('?').first.toLowerCase();
  if (RegExp(r'^会议纪要[-_]').hasMatch(base)) return true;
  if (RegExp(r'^meeting-minutes[-_]').hasMatch(base)) return true;
  return false;
}

/// 正文里引用的知识库来源文档（如《会议纪要-测试.md》）不应渲染为 Nova 可下载卡片。
bool isNovaCitationFilename(String raw, int start, int end, String name) {
  if (name.isEmpty) return false;
  if (isNovaKbMinutesReferenceFilename(name)) return true;
  final ctxStart = (start - 96).clamp(0, start);
  final ctxEnd = (end + 48).clamp(end, raw.length);
  final ctx = raw.substring(ctxStart, ctxEnd);
  final isDeliverable = RegExp(
    r'(?:已生成|可下载|下载并查看|文件名称|生成(?:的)?文件|可直接下载)',
    caseSensitive: false,
  ).hasMatch(ctx);
  if (isDeliverable) return false;
  if (RegExp(
    r'(?:来源文档|内容来源|基于知识库|知识库文档|知识库里的|知识库中)',
    caseSensitive: false,
  ).hasMatch(ctx)) {
    return true;
  }
  final before = raw.substring(0, start);
  final lastOpen = before.lastIndexOf('《') > before.lastIndexOf('「')
      ? before.lastIndexOf('《')
      : before.lastIndexOf('「');
  final lastClose = before.lastIndexOf('》') > before.lastIndexOf('」')
      ? before.lastIndexOf('》')
      : before.lastIndexOf('」');
  if (lastOpen > lastClose) return true;
  return false;
}

List<NovaDeliverableItem> extractNovaNamedDownloadFiles(String text) {
  final raw = normalizeNovaBodyText(text);
  if (raw.isEmpty) return const [];
  if (!RegExp(
    r'(?:可下载|下载链接|点击下载|Markdown文件|markdown文件|Word文档|word文档|docx文件|📎|下载\s*链接)',
    caseSensitive: false,
  ).hasMatch(raw)) {
    return const [];
  }
  if (tryParseHermesFileJson(raw) != null ||
      extractNovaMarkdownFileLinks(raw).isNotEmpty) {
    return const [];
  }
  final files = <NovaDeliverableItem>[];
  final seen = <String>{};
  final re = RegExp(
    r'([\w\u4e00-\u9fff._-]+\.(?:md|txt|html?|pdf|docx?|xlsx?|pptx?|csv|json|xml|yaml|yml|zip|rar|7z))',
    caseSensitive: false,
  );
  for (final m in re.allMatches(raw)) {
    final name = m.group(1)?.trim() ?? '';
    if (name.isEmpty || seen.contains(name)) continue;
    if (isNovaCitationFilename(raw, m.start, m.end, name)) continue;
    if (isNovaKbMinutesReferenceFilename(name)) continue;
    if (!novaIsDeliverableFileExt(novaFileExt(name))) continue;
    seen.add(name);
    final paths = guessNovaAgentPaths(name);
    files.add(
      NovaDeliverableItem(
        name: name,
        ext: novaFileExt(name),
        agentPath: paths.isNotEmpty ? paths.first : name,
        agentPathCandidates: paths,
      ),
    );
  }
  return files;
}

List<NovaDeliverableItem> collectNovaExtraFiles(
  String displayRaw,
  Set<String> shownNames,
  Set<String> shownUrls, {
  String toolRaw = '',
}) {
  final toolSource = toolRaw.trim().isNotEmpty ? toolRaw : displayRaw;
  final markdownFiles = extractNovaMarkdownFileLinks(displayRaw);
  final bareUrlFiles = extractNovaBareFileUrls(displayRaw);
  final directNames = <String>{
    for (final f in markdownFiles) f.name,
    for (final f in bareUrlFiles) f.name,
  };
  final all = <NovaDeliverableItem>[
    ...markdownFiles,
    ...bareUrlFiles,
    ...extractNovaToolCallFiles(toolSource),
    ...extractNovaGeneratedFiles(toolSource),
    ...extractNovaNamedDownloadFiles(displayRaw),
  ];
  final hasDownloadIntent = RegExp(
    r'(?:可下载|下载链接|点击下载|文件路径|已生成|生成好了|Markdown文件|markdown文件|Word文档|word文档|docx文件|pptx?文件|PRD|📎|下载\s*链接|附件|\.md\)|\.pdf\)|\.docx\))',
    caseSensitive: false,
  ).hasMatch(displayRaw);
  final out = <NovaDeliverableItem>[];
  final seenUrl = <String>{};
  final seenAgent = <String>{};
  final seenLocalNames = <String>{};
  for (final f in all) {
    if (f.url.isEmpty && isNovaKbMinutesReferenceFilename(f.name)) continue;
    if (f.url.isNotEmpty) {
      if (seenUrl.contains(f.url) || shownUrls.contains(f.url)) continue;
      seenUrl.add(f.url);
    } else {
      final agentKey = f.effectiveAgentPath;
      if (agentKey.isEmpty || seenAgent.contains(agentKey)) continue;
      if (directNames.contains(f.name)) continue;
      if (!hasDownloadIntent && f.url.isEmpty) continue;
      seenAgent.add(agentKey);
    }
    if (shownNames.contains(f.name) || seenLocalNames.contains(f.name)) {
      continue;
    }
    seenLocalNames.add(f.name);
    out.add(f);
  }
  return out;
}

/// 当回复底部或行内即将以文件卡片渲染交付物时，剔除正文中冗余的
/// `文件名: xxx.docx下载链接: domain/.../xxx.docx` 或裸露文件下载链接，
/// 并在前后紧贴正文处补足换行，避免丑陋的裸链与文字粘连。
String stripRedundantNovaDownloadLinks(
  String text,
  Iterable<NovaDeliverableItem> files,
) {
  final fileNames = <String>{
    for (final f in files)
      if (f.name.trim().isNotEmpty) f.name.trim(),
  };
  if (text.isEmpty || fileNames.isEmpty) return text;
  var s = text;
  for (final name in fileNames) {
    final escaped = RegExp.escape(name);
    // 1. 连带的 "文件名: xxx.docx" + "下载链接: (https?://)?.../xxx.docx"
    final combinedRe = RegExp(
      r'''(?:[\r\n]*\s*(?:[-•●*]\s*)?(?:\*\*)?(?:文件名|文件名称)(?:\*\*)?\s*[:：]\s*`?'''
      '$escaped'
      r'''`?\s*)?(?:[\r\n]*\s*(?:[-•●*]\s*)?(?:\*\*)?(?:下载链接|下载地址|文件链接|访问链接|链接)(?:\*\*)?\s*[:：]\s*`?(?:https?://)?[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+/[^\s<>'"()\[\]：:，。！？；]*?'''
      '$escaped'
      r'(?:\?[A-Za-z0-9_=&%.~+/-]+)?`?)',
      caseSensitive: false,
    );
    s = s.replaceAllMapped(combinedRe, (m) {
      final before = m.start > 0 ? s[m.start - 1] : '';
      final after = m.end < s.length ? s[m.end] : '';
      if (before.isNotEmpty &&
          after.isNotEmpty &&
          before != '\n' &&
          after != '\n') {
        return '\n\n';
      }
      return '';
    });

    // 2. 单独裸露的 (https?://)?domain/.../filename（不在 Markdown `](...)` 中）
    final bareRe = RegExp(
      r'''(?<!\]\()(?:https?://)?[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+/[^\s<>'"()\[\]：:，。！？；]*?'''
      '$escaped'
      r'(?:\?[A-Za-z0-9_=&%.~+/-]+)?',
      caseSensitive: false,
    );
    s = s.replaceAllMapped(bareRe, (m) {
      final before = m.start > 0 ? s[m.start - 1] : '';
      final after = m.end < s.length ? s[m.end] : '';
      if (before.isNotEmpty &&
          after.isNotEmpty &&
          before != '\n' &&
          after != '\n') {
        return '\n\n';
      }
      return '';
    });
    // 3. 原始沙箱绝对路径（如 `文件路径如下：/opt/data/.../PRD-xxx.md`），卡片已渲染则剔除避免露丑或被误拆。
    for (final f in files) {
      final ap = f.effectiveAgentPath.trim();
      if (ap.isEmpty || !ap.startsWith('/')) continue;
      final escapedPath = RegExp.escape(ap);
      final pathRe = RegExp(
        r'(?:[\r\n]*\s*(?:文件路径|保存路径|存储路径|路径)(?:如下|为)?\s*[:：]\s*)?`?'
        '$escapedPath'
        r'`?',
        caseSensitive: false,
      );
      s = s.replaceAllMapped(pathRe, (m) {
        final before = m.start > 0 ? s[m.start - 1] : '';
        final after = m.end < s.length ? s[m.end] : '';
        if (before.isNotEmpty &&
            after.isNotEmpty &&
            before != '\n' &&
            after != '\n') {
          return '\n\n';
        }
        return '';
      });
    }
  }
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

String normalizeNovaMarkdownLayout(String text) {
  var s = text;
  // 先保护绝对路径（如 /opt/data/.../PRD-会议纪要-xxx.md），避免里面的 `-` 被下面的列表规则误拆。
  final protectedPaths = <String>[];
  s = s.replaceAllMapped(novaGeneratedFilePathRe(), (m) {
    final idx = protectedPaths.length;
    protectedPaths.add(m.group(0)!);
    return '__NOVA_PROTECTED_PATH_${idx}__';
  });
  // Normalize headings like "##标题" / "###标题" to "## 标题" so they are parsed as headings.
  s = s.replaceAllMapped(
    RegExp(r'(^|\n)(\s*#{1,3})([^\s#\n])'),
    (m) => '${m.group(1)}${m.group(2)} ${m.group(3)}',
  );
  s = s.replaceAll(
    RegExp(
      r'(\.(?:md|txt|html?|pdf|docx?|xlsx?|pptx?|csv|json|yaml|yml|zip|rar|7z))(#\s*)',
      caseSensitive: false,
    ),
    r'$1\n\n$2',
  );
  // 文件后缀紧贴中文正文（如 `Energy_BP_港股上市.docx文档按照...`）自动补段间换行。
  s = s.replaceAllMapped(
    RegExp(
      r'(\.(?:md|txt|html?|pdf|docx?|xlsx?|pptx?|csv|json|yaml|yml|zip|rar|7z))(?=[\u4e00-\u9fff])',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}\n\n',
  );
  // 「文件名: xxx」「下载链接: xxx」紧贴前文时单独换行。
  s = s.replaceAllMapped(
    RegExp(r'([^\n\s])((?:文件名|文件名称|下载链接|下载地址)\s*[:：])'),
    (m) => '${m.group(1)}\n${m.group(2)}',
  );
  s = s.replaceAllMapped(
    RegExp(r'([。！？!?.])(#\s*[^\n#]+)'),
    (m) => '${m.group(1)}\n\n${m.group(2)}',
  );
  s = s.replaceAllMapped(
    RegExp(r'([^\n])(#[#]?\s*[🔍✅🎯💡][^\n]*)'),
    (m) => '${m.group(1)}\n\n${m.group(2)}',
  );
  s = s.replaceAllMapped(
    RegExp(r'([^\n])(-\s*[✅🎯💡])'),
    (m) => '${m.group(1)}\n${m.group(2)}',
  );
  // 有些模型把列表压成“说明 -项目：内容。 -项目：内容”。这些项目名
  // 带冒号，和普通连字符（日期、范围、负数等）可区分，拆开后交给 Markdown
  // block renderer 呈现，避免整段回复挤成一行。
  s = s.replaceAllMapped(
    RegExp(
      r'([。！？!?；;）)])\s*[-－—]\s*(?=[\u4e00-\u9fff][\u4e00-\u9fffA-Za-z0-9（）()·、]{0,15}[：:])',
    ),
    (m) => '${m.group(1)}\n- ',
  );
  // 「小雨-气温：」「）-风力：」这类贴在词尾的标签也拆成列表。
  s = s.replaceAllMapped(
    RegExp(r'([^\s\n])([-－—])(?=[\u4e00-\u9fff]{1,8}[：:])'),
    (m) => '${m.group(1)}\n- ',
  );
  // 模型有时把关键字段加粗后压成“**天气：**多云-**气温：**23℃”。
  // 放宽标签前后的 Markdown 标记，保持字段仍按列表分行展示。
  s = s.replaceAllMapped(
    RegExp(
      r'([^\s\n])\s*[-－—]\s*(?=(?:\*\*)?[\u4e00-\u9fffA-Za-z0-9（）()]{1,12}(?:\*\*)?[：:])',
    ),
    (m) => '${m.group(1)}\n- ',
  );
  // 模型有时把无冒号的章节/要点列表压成一行，如：
  // "• 执行摘要- 公司概况- 行业与市场分析- 商业模式"
  // 左侧紧贴汉字/右括号、右侧为 "-" + 空白 + 汉字/加粗，与日期/数字范围/英文连字符无冲突。
  s = s.replaceAllMapped(
    RegExp(r'([\u4e00-\u9fff）)])-\s+(?=[\u4e00-\u9fff*])'),
    (m) => '${m.group(1)}\n- ',
  );
  s = s.replaceAllMapped(
    RegExp(r'([^\n])([•●])\s*'),
    (m) => '${m.group(1)}\n${m.group(2)} ',
  );
  // Generic heading normalization: if "## " appears mid-line, split it into a new block.
  // Do not split on consecutive '#' (e.g. "## 标题" must not become "#\n\n## 标题").
  s = s.replaceAllMapped(
    RegExp(r'([^\n#])\s*(#{1,3}\s+)'),
    (m) => '${m.group(1)}\n\n${m.group(2)}',
  );
  s = s.replaceAllMapped(RegExp(r'([：:])\s*-\s*'), (m) => '${m.group(1)}\n- ');
  // 贴在句尾的 Markdown 引用块（如 `家庭医生工作站>文档来源...`）自动换行。
  s = s.replaceAllMapped(
    RegExp(r'([^\n>])(>\s*[\u4e00-\u9fff*])'),
    (m) => '${m.group(1)}\n\n${m.group(2)}',
  );
  // Drop orphan heading markers left on their own line (legacy bad splits).
  s = s
      .split('\n')
      .where((line) => !RegExp(r'^\s*#{1,3}\s*$').hasMatch(line))
      .join('\n');
  for (var i = 0; i < protectedPaths.length; i++) {
    s = s.replaceAll('__NOVA_PROTECTED_PATH_${i}__', protectedPaths[i]);
  }
  return s.trim();
}

class NovaFencePart {
  const NovaFencePart({
    this.lang = '',
    required this.body,
    this.isCode = false,
    this.open = false,
  });

  final String lang;
  final String body;
  final bool isCode;
  final bool open;
}

List<NovaFencePart> splitNovaMarkdownFences(String text) {
  final parts = <NovaFencePart>[];
  final re = RegExp(r'```(\w*)\n?([\s\S]*?)```');
  var last = 0;
  var hit = false;
  for (final m in re.allMatches(text)) {
    hit = true;
    if (m.start > last)
      parts.add(NovaFencePart(body: text.substring(last, m.start)));
    parts.add(
      NovaFencePart(
        lang: m.group(1)?.trim() ?? '',
        body: (m.group(2) ?? '').replaceAll(RegExp(r'\n$'), ''),
        isCode: true,
      ),
    );
    last = m.end;
  }
  if (hit) {
    if (last < text.length)
      parts.add(NovaFencePart(body: text.substring(last)));
    return parts;
  }
  final open = RegExp(r'```(\w*)\n?([\s\S]*)$').firstMatch(text);
  if (open != null && text.indexOf('```') == text.lastIndexOf('```')) {
    final before = text.substring(0, open.start);
    if (before.isNotEmpty) parts.add(NovaFencePart(body: before));
    parts.add(
      NovaFencePart(
        lang: open.group(1)?.trim() ?? '',
        body: open.group(2) ?? '',
        isCode: true,
        open: true,
      ),
    );
    return parts;
  }
  parts.add(NovaFencePart(body: text));
  return parts;
}
