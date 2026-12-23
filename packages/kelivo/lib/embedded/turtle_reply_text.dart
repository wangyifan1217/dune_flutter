// Preserve the label of old internal links, including while streaming.
final _internalScheme = RegExp(r'dunes:', caseSensitive: false);
final _turtleMacFileSection = RegExp(
  r'(?:\r?\n\s*---\s*\r?\n|\r?\n\r?\n|^)\*\*本次隔离任务生成的文件：\*\*\s*(?:\r?\n-\s+[^\r\n]*dunes://(?:turtle-mac-file|bp-file|doc-file)/[^\r\n]*)+',
  caseSensitive: false,
);
final _bpFileOnlyLine = RegExp(
  r'^\s*(?:[-*]\s+)?\[[^\]\n]*\]\(\s*dunes://(?:bp-file|doc-file)/[^\)\n]*\)\s*$',
  caseSensitive: false,
  multiLine: true,
);
final _internalMarkdown = RegExp(
  r'!?\[([^\]\n]*)\]\(\s*<?dunes:[^)\n]*(?:\)|$)',
  caseSensitive: false,
  multiLine: true,
);
final _internalAddress = RegExp(
  r'<?dunes:/+[a-z0-9_./?=&%+#~-]*>?',
  caseSensitive: false,
);

final _fenceRe = RegExp(r'^(`{3,}|~{3,})');
final _headingRe = RegExp(r'^#{1,6}\s+');
final _horizRuleRe = RegExp(r'^[-*_]{3,}$');
final _spacesRe = RegExp(r'\s+');
final _sentenceRe = RegExp(r'[^。！？!?\n]+[。！？!?]|[^。！？!?\n]+$');

String _normalizeDedupKey(String s) => s.replaceAll(_spacesRe, ' ').trim();

bool _isProseLine(String trimmed) =>
    trimmed.isNotEmpty &&
    !trimmed.startsWith('|') &&
    !_horizRuleRe.hasMatch(trimmed) &&
    !_headingRe.hasMatch(trimmed);

String _dedupeSentencesInLine(String line) {
  final trimmed = line.trim();
  if (!_isProseLine(trimmed) || trimmed.length < 28) return line;
  final matches = _sentenceRe.allMatches(line).toList();
  if (matches.length < 2) return line;
  final out = StringBuffer();
  var prevKey = '';
  var dropped = false;
  for (final m in matches) {
    final part = m.group(0)!;
    final key = _normalizeDedupKey(part);
    final t = part.trimRight();
    final hasEnd =
        t.endsWith('。') ||
        t.endsWith('！') ||
        t.endsWith('？') ||
        t.endsWith('!') ||
        t.endsWith('?');
    if (hasEnd && key.length >= 14 && key == prevKey) {
      dropped = true;
      continue;
    }
    out.write(part);
    prevKey = hasEnd ? key : '';
  }
  return dropped ? out.toString() : line;
}

String _dedupeProseBlock(String block) {
  final lines = block.split('\n');
  final kept = <String>[];
  var prevLineKey = '';
  for (final rawLine in lines) {
    final line = _dedupeSentencesInLine(rawLine);
    final trimmed = line.trim();
    final key = _normalizeDedupKey(trimmed);
    if (_isProseLine(trimmed) && key.length >= 16 && key == prevLineKey) {
      continue;
    }
    kept.add(line);
    prevLineKey = _isProseLine(trimmed) ? key : '';
  }
  return kept.join('\n');
}

class _TurtlePara {
  const _TurtlePara({
    required this.text,
    required this.key,
    required this.isProse,
    required this.headingOnly,
    required this.isTable,
  });

  final String text;
  final String key;
  final bool isProse;
  final bool headingOnly;
  final bool isTable;
}

List<_TurtlePara> _collapseRepeatedParaWindows(List<_TurtlePara> kept) {
  final nonEmpty = <int>[];
  for (var i = 0; i < kept.length; i++) {
    if (kept[i].text.trim().isNotEmpty) nonEmpty.add(i);
  }
  final n = nonEmpty.length;
  for (var period = 2; period <= 4; period++) {
    if (n < period * 2) break;
    var match = true;
    var totalLen = 0;
    var tableOnly = true;
    for (var j = 0; j < period; j++) {
      final a = kept[nonEmpty[n - 2 * period + j]];
      final b = kept[nonEmpty[n - period + j]];
      if (a.key != b.key || a.key.isEmpty) {
        match = false;
        break;
      }
      if (!a.isTable) tableOnly = false;
      totalLen += a.key.length;
    }
    if (match && !tableOnly && totalLen >= 30) {
      return kept.sublist(0, nonEmpty[n - period]);
    }
  }
  return kept;
}

String _dedupeProseSegment(String seg) {
  final rawParas = seg.split('\n\n');
  var kept = <_TurtlePara>[];
  final seenInSection = <String>{};
  for (final raw in rawParas) {
    final cleaned = _dedupeProseBlock(raw);
    final trimmed = cleaned.trim();
    if (trimmed.isEmpty) {
      if (kept.isNotEmpty && kept.last.text.trim().isEmpty) continue;
      kept.add(
        _TurtlePara(
          text: cleaned,
          key: '',
          isProse: false,
          headingOnly: false,
          isTable: false,
        ),
      );
      continue;
    }
    final nl = trimmed.indexOf('\n');
    final firstLine = (nl < 0 ? trimmed : trimmed.substring(0, nl)).trim();
    final rest = nl < 0 ? '' : trimmed.substring(nl + 1).trim();
    final isHeading = _headingRe.hasMatch(firstLine);
    final headingOnly = isHeading && rest.isEmpty;
    final isTable = firstLine.startsWith('|');
    final isRule = _horizRuleRe.hasMatch(firstLine);
    final isProse = !headingOnly && !isTable && !isRule;
    final key = _normalizeDedupKey(trimmed);
    final sectionBodyKey = (isHeading && !headingOnly)
        ? _normalizeDedupKey(rest)
        : key;

    if (isProse && key.length >= 18) {
      var lastIdx = kept.length - 1;
      while (lastIdx >= 0 && kept[lastIdx].text.trim().isEmpty) {
        lastIdx--;
      }
      if (lastIdx >= 0 && kept[lastIdx].isProse && kept[lastIdx].key == key) {
        continue;
      }
    }
    if (isProse && !isHeading && key.length >= 28) {
      if (seenInSection.contains(key)) continue;
    }
    if (isHeading) {
      seenInSection.clear();
    }
    kept.add(
      _TurtlePara(
        text: cleaned,
        key: key,
        isProse: isProse,
        headingOnly: headingOnly,
        isTable: isTable,
      ),
    );
    if (isProse && sectionBodyKey.length >= 28) {
      seenInSection.add(sectionBodyKey);
    }
    kept = _collapseRepeatedParaWindows(kept);
  }
  return kept.map((p) => p.text).join('\n\n');
}

/// Removes obvious LLM repetition loops (consecutive duplicate sentences, lines,
/// paragraphs, repeated multi-paragraph sections, and non-adjacent duplicate
/// prose paragraphs within the same heading section) while preserving fenced
/// code blocks, Markdown tables, short labels, and identical text under
/// distinct headings.
String dedupeTurtleReplyText(String text) {
  if (text.length < 32) return text;
  final lines = text.split('\n');
  final segs = <({String text, bool fence})>[];
  final cur = <String>[];
  var inFence = false;
  var fenceChar = '';
  var fenceLen = 0;

  void flush(bool isFence) {
    if (cur.isEmpty) return;
    segs.add((text: cur.join('\n'), fence: isFence));
    cur.clear();
  }

  for (final line in lines) {
    final trimmed = line.trimLeft();
    final m = _fenceRe.firstMatch(trimmed);
    if (m != null) {
      final token = m.group(1)!;
      if (!inFence) {
        flush(false);
        inFence = true;
        fenceChar = token[0];
        fenceLen = token.length;
        cur.add(line);
        continue;
      } else if (token[0] == fenceChar &&
          token.length >= fenceLen &&
          trimmed.substring(token.length).trim().isEmpty) {
        cur.add(line);
        flush(true);
        inFence = false;
        fenceChar = '';
        fenceLen = 0;
        continue;
      }
    }
    cur.add(line);
  }
  flush(inFence);

  return segs
      .map((s) => s.fence ? s.text : _dedupeProseSegment(s.text))
      .join('\n');
}

String turtleReplyText(String text) {
  var out = text;
  if (_internalScheme.hasMatch(out)) {
    final withoutMacFiles = out
        .replaceAll(_turtleMacFileSection, '')
        .replaceAll(_bpFileOnlyLine, '')
        .trimRight();
    out = withoutMacFiles
        .replaceAllMapped(_internalMarkdown, (m) => m[1]!)
        .replaceAll(_internalAddress, '');
  }
  return dedupeTurtleReplyText(out);
}
