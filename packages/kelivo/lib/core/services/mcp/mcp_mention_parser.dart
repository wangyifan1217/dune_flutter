import 'package:flutter/services.dart';

import '../../providers/mcp_provider.dart';

/// Active `@query` mention currently being typed at the cursor.
class McpMentionQuery {
  const McpMentionQuery({
    required this.start,
    required this.end,
    required this.query,
  });

  /// UTF-16 index of the leading `@` character in the input text.
  final int start;

  /// UTF-16 cursor offset (exclusive end of the active mention token).
  final int end;

  /// Text typed after `@` up to the cursor.
  final String query;

  @override
  bool operator ==(Object other) =>
      other is McpMentionQuery &&
      other.start == start &&
      other.end == end &&
      other.query == query;

  @override
  int get hashCode => Object.hash(start, end, query);
}

const int _kMaxMentionLookback = 40;

bool _isWhitespaceChar(int codeUnit) {
  return codeUnit == 0x20 || // space
      codeUnit == 0x09 || // tab
      codeUnit == 0x0A || // LF
      codeUnit == 0x0D || // CR
      codeUnit == 0x3000; // ideographic space
}

bool _isAsciiIdentifierChar(int codeUnit) {
  return (codeUnit >= 0x30 && codeUnit <= 0x39) || // 0-9
      (codeUnit >= 0x41 && codeUnit <= 0x5A) || // A-Z
      (codeUnit >= 0x61 && codeUnit <= 0x7A) || // a-z
      codeUnit == 0x5F; // _
}

bool _isValidLeftBoundary(String text, int atIndex) {
  if (atIndex <= 0) return true;
  final prev = text.codeUnitAt(atIndex - 1);
  // Avoid triggering inside email addresses (foo@bar.com) or handles (a_@b).
  if (_isAsciiIdentifierChar(prev) || prev == 0x2E || prev == 0x2D) {
    return false;
  }
  return true;
}

/// Detects an active `@query` mention immediately preceding [cursorOffset].
///
/// Returns `null` when the cursor is not inside a mention token (e.g. after a
/// space, inside an email address like `a@b.com`, or when selection is invalid).
McpMentionQuery? findActiveMcpMention(String text, int cursorOffset) {
  if (cursorOffset <= 0 || cursorOffset > text.length) return null;
  final minIndex = (cursorOffset - _kMaxMentionLookback).clamp(0, cursorOffset);
  for (var i = cursorOffset - 1; i >= minIndex; i--) {
    final cu = text.codeUnitAt(i);
    if (_isWhitespaceChar(cu)) return null;
    if (cu == 0x40) {
      // '@'
      if (!_isValidLeftBoundary(text, i)) return null;
      return McpMentionQuery(
        start: i,
        end: cursorOffset,
        query: text.substring(i + 1, cursorOffset),
      );
    }
  }
  return null;
}

/// Filters enabled MCP servers matching [query] (case-insensitive).
///
/// Ranking order:
/// 1. Server name starts with [query]
/// 2. Server name contains [query]
/// 3. Server id contains [query]
List<McpServerConfig> filterMentionServers(
  List<McpServerConfig> servers,
  String query,
) {
  final enabled = servers
      .where((s) => s.enabled && s.name.trim().isNotEmpty)
      .toList(growable: false);
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return enabled;

  final prefixMatches = <McpServerConfig>[];
  final nameMatches = <McpServerConfig>[];
  final idMatches = <McpServerConfig>[];

  for (final s in enabled) {
    final nameLower = s.name.trim().toLowerCase();
    final idLower = s.id.trim().toLowerCase();
    if (nameLower.startsWith(q)) {
      prefixMatches.add(s);
    } else if (nameLower.contains(q)) {
      nameMatches.add(s);
    } else if (idLower.contains(q)) {
      idMatches.add(s);
    }
  }
  return <McpServerConfig>[...prefixMatches, ...nameMatches, ...idMatches];
}

/// Extracts the IDs of all enabled MCP servers explicitly mentioned via
/// `@<ServerName>` in [text].
///
/// Candidates are matched longest-name-first (case-insensitive) so that e.g.
/// `@灯塔数据` resolves to `灯塔数据` rather than a shorter prefix `灯塔`.
Set<String> extractMentionedMcpServerIds(
  String? text,
  List<McpServerConfig> servers,
) {
  if (text == null || text.isEmpty || !text.contains('@')) {
    return const <String>{};
  }
  final candidates = servers
      .where((s) => s.enabled && s.name.trim().isNotEmpty)
      .toList(growable: false)
    ..sort((a, b) => b.name.trim().length.compareTo(a.name.trim().length));
  if (candidates.isEmpty) return const <String>{};

  final lowerText = text.toLowerCase();
  final matched = <String>{};
  var i = 0;
  while (i < lowerText.length) {
    final atIndex = lowerText.indexOf('@', i);
    if (atIndex < 0) break;
    if (!_isValidLeftBoundary(text, atIndex)) {
      i = atIndex + 1;
      continue;
    }

    var advanceTo = atIndex + 1;
    for (final server in candidates) {
      final name = server.name.trim();
      final nameLower = name.toLowerCase();
      final afterName = atIndex + 1 + nameLower.length;
      if (afterName > lowerText.length) continue;
      if (!lowerText.startsWith(nameLower, atIndex + 1)) continue;

      // Prevent partial ASCII identifier matches like `@bp` matching `@bpstudio`.
      final endsWithAscii = _isAsciiIdentifierChar(
        nameLower.codeUnitAt(nameLower.length - 1),
      );
      if (endsWithAscii &&
          afterName < lowerText.length &&
          _isAsciiIdentifierChar(lowerText.codeUnitAt(afterName))) {
        continue;
      }

      matched.add(server.id);
      advanceTo = afterName;
      break;
    }
    i = advanceTo;
  }
  return matched;
}

/// Replaces the active [mention] span in [currentValue] with `@<server.name> `.
TextEditingValue applyMcpMentionSelection(
  TextEditingValue currentValue,
  McpMentionQuery mention,
  McpServerConfig server,
) {
  final text = currentValue.text;
  final start = mention.start.clamp(0, text.length);
  final end = mention.end.clamp(start, text.length);
  final hasTrailingSpace =
      end < text.length && _isWhitespaceChar(text.codeUnitAt(end));
  final insertion = hasTrailingSpace
      ? '@${server.name.trim()}'
      : '@${server.name.trim()} ';
  final nextText = text.replaceRange(start, end, insertion);
  final nextOffset = hasTrailingSpace
      ? start + insertion.length + 1
      : start + insertion.length;
  return TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(
      offset: nextOffset.clamp(0, nextText.length),
    ),
  );
}
