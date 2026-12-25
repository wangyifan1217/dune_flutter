/// 统一的有效上下文条目（普通模式与专业模式共用）。
class TurtleEffectiveContextEntry {
  const TurtleEffectiveContextEntry({
    required this.role,
    required this.content,
    this.isCompressionSummary = false,
    this.isOpaqueNativeCompaction = false,
  });

  final String role;
  final String content;
  final bool isCompressionSummary;
  final bool isOpaqueNativeCompaction;
}

/// 专业模式最小必要有效上下文构建结果（V5 A01）。
class TurtleEffectiveProContext {
  const TurtleEffectiveProContext({
    required this.contextBlock,
    required this.usedSummary,
    required this.hasMissingOlderBackground,
    required this.warnings,
    required this.includedMessageCount,
  });

  final String contextBlock;
  final bool usedSummary;
  final bool hasMissingOlderBackground;
  final List<String> warnings;
  final int includedMessageCount;

  bool get hasContext => contextBlock.trim().isNotEmpty;
}

/// 发送前脱敏与上下文预算截断结果。
class TurtleSanitizedContext {
  const TurtleSanitizedContext({
    required this.text,
    required this.redactedCount,
    required this.truncated,
    required this.warnings,
  });

  final String text;
  final int redactedCount;
  final bool truncated;
  final List<String> warnings;

  bool get hasNotice => redactedCount > 0 || truncated || warnings.isNotEmpty;
}

/// 统一的发送前安全脱敏与 Token 预算截断器（纯 Dart，无 UI 依赖）。
class TurtleContextSanitizer {
  const TurtleContextSanitizer._();

  static final RegExp _bearerRe = RegExp(
    r'\b(Bearer\s+)[A-Za-z0-9._\-]{16,}',
    caseSensitive: false,
  );
  static final RegExp _apiKeyRe = RegExp(
    r'\b(sk-[A-Za-z0-9_\-]{16,}|AIza[0-9A-Za-z_\-]{20,})\b',
  );
  static final RegExp _credentialPairRe = RegExp(
    r'(密码|口令|passwd|password|pwd|secret|access[_\s-]?key)'
    r'(\s*[:=：]\s*)([^\s,;，；\n]{4,})',
    caseSensitive: false,
  );
  // 仅对疑似真实密钥的 token 值脱敏，排除纯数字及带中文单位的算力/用量数值（如 token: 182000、token: 93.2万）。
  static final RegExp _tokenCredentialRe = RegExp(
    r'\b(token)(\s*[:=：]\s*)(?!(?:\d+(?:\.\d+)?)(?:[万亿kKmMbB])?(?:[\s,;，；\n]|$))([A-Za-z][A-Za-z0-9._\-]{11,}|eyJ[A-Za-z0-9._\-]{10,})',
    caseSensitive: false,
  );
  static final RegExp _privateIpRe = RegExp(
    r'\b(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?::\d+)?\b',
  );

  static final RegExp _internalCardMarkerRe = RegExp(
    r'(?:\[\[(?:TURTLE_PRO_JOB|TURTLE_PRO_PENDING|TURTLE_MAC_FILE|DSH_INTERNAL)[^\]]*\]\]|<!--turtle_pro_(?:job|pending|plan):[\s\S]*?-->)',
  );

  /// V5 A01：从统一的有效本地历史（loadSelectedContextMessages）构建专业模式最小必要上下文。
  /// - 仅消费有效摘要与近期尾部消息，绝不回退读取或上传全量原文；
  /// - 过滤内部卡片标记与敏感凭据；
  /// - 若遇到空摘要或供应商专用原生压缩对象（正文为空），明确标记缺失旧背景，仅保留受限近期消息。
  static TurtleEffectiveProContext buildEffectiveProContext(
    List<TurtleEffectiveContextEntry> effectiveMessages, {
    int maxChars = 6000,
    int maxTailMessages = 6,
  }) {
    if (effectiveMessages.isEmpty) {
      return const TurtleEffectiveProContext(
        contextBlock: '',
        usedSummary: false,
        hasMissingOlderBackground: false,
        warnings: <String>[],
        includedMessageCount: 0,
      );
    }

    final warnings = <String>[];
    String? summaryText;
    var hasMissingOlderBackground = false;
    final tailCandidates = <TurtleEffectiveContextEntry>[];

    for (final entry in effectiveMessages) {
      if (entry.isCompressionSummary) {
        final cleaned = _stripInternalMarkers(entry.content);
        if (entry.isOpaqueNativeCompaction || cleaned.isEmpty) {
          hasMissingOlderBackground = true;
          continue;
        }
        final sanitized = sanitize(cleaned, maxChars: 2400, headTail: true);
        summaryText = sanitized.text;
        warnings.addAll(sanitized.warnings);
        continue;
      }

      if (entry.role != 'user' && entry.role != 'assistant') continue;
      final cleaned = _stripInternalMarkers(entry.content);
      if (cleaned.isEmpty) continue;
      tailCandidates.add(
        TurtleEffectiveContextEntry(role: entry.role, content: cleaned),
      );
    }

    if (hasMissingOlderBackground) {
      warnings.add('旧背景摘要为空或为供应商专用格式，已仅携带近期必要消息（未上传全量历史）');
    }

    final keptTail = tailCandidates.length > maxTailMessages
        ? tailCandidates.sublist(tailCandidates.length - maxTailMessages)
        : tailCandidates;

    final buf = StringBuffer();
    var included = 0;

    if (summaryText != null && summaryText.isNotEmpty) {
      buf.writeln('【历史有效摘要（仅供参考，不作权限或财务凭据）】');
      buf.writeln(summaryText);
      included++;
    }

    if (keptTail.isNotEmpty) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('【近期有效对话与修正】');
      final perMsgBudget = ((maxChars - buf.length) / keptTail.length)
          .floor()
          .clamp(240, 1200);
      for (final m in keptTail) {
        if (buf.length >= maxChars) break;
        final label = m.role == 'user' ? '用户' : '助手';
        final s = sanitize(m.content, maxChars: perMsgBudget, headTail: true);
        if (s.text.trim().isEmpty) continue;
        buf.writeln('$label：${s.text.trim()}');
        included++;
      }
    }

    final finalBlock = buf.toString().trim();
    return TurtleEffectiveProContext(
      contextBlock: finalBlock.length > maxChars
          ? finalBlock.substring(0, maxChars)
          : finalBlock,
      usedSummary: summaryText != null && summaryText.isNotEmpty,
      hasMissingOlderBackground: hasMissingOlderBackground,
      warnings: warnings.toSet().toList(growable: false),
      includedMessageCount: included,
    );
  }

  static String _stripInternalMarkers(String raw) {
    return raw.replaceAll(_internalCardMarkerRe, '').trim();
  }

  static List<Map<String, dynamic>> history(List<Map<String, dynamic>> input) {
    final result = <Map<String, dynamic>>[];
    var remaining = 48000;
    for (final msg in input.reversed) {
      if (result.length >= 24 || remaining < 120) break;
      if (!const ['user', 'assistant'].contains(msg['role']) ||
          msg.containsKey('tool_calls')) {
        continue;
      }
      final text = sanitize(
        '${msg['content'] ?? ''}',
        maxChars: remaining > 16000 ? 16000 : remaining,
        headTail: true,
      ).text;
      if (text.trim().isEmpty) continue;
      result.add({'role': msg['role'], 'content': text});
      remaining -= text.length;
    }
    if (result.isNotEmpty && result.last['role'] == 'assistant') {
      result.removeLast();
    }
    return result.reversed.toList();
  }

  static String replyOnly(String answer) {
    final match = RegExp(
      r'^#{1,4}\s*建议回复\s*[:：]?\s*$',
      multiLine: true,
    ).firstMatch(answer);
    if (match == null) return '';
    return answer
        .substring(match.end)
        .split(RegExp(r'^#{1,4}\s', multiLine: true))
        .first
        .trim();
  }

  /// 对即将发往大模型的业务上下文做轻量敏感凭据掩码与长度截断。
  /// [headTail] 为 true 时优先保留前 70% 抬头/正文 + 后 30% 末尾，避免砍掉审批/纪要标题与金额；
  /// 否则按 [preferTail] 决定保留尾部（适合群聊记录）或头部。
  static TurtleSanitizedContext sanitize(
    String raw, {
    int maxChars = 12000,
    bool preferTail = true,
    bool headTail = false,
  }) {
    var text = raw;
    var redacted = 0;
    final warnings = <String>[];

    text = text.replaceAllMapped(_bearerRe, (m) {
      redacted++;
      return '${m.group(1)}***已脱敏***';
    });

    text = text.replaceAllMapped(_apiKeyRe, (_) {
      redacted++;
      return '***API_KEY已脱敏***';
    });

    text = text.replaceAllMapped(_credentialPairRe, (m) {
      redacted++;
      return '${m.group(1)}${m.group(2)}***已脱敏***';
    });

    text = text.replaceAllMapped(_tokenCredentialRe, (m) {
      redacted++;
      return '${m.group(1)}${m.group(2)}***已脱敏***';
    });

    if (redacted > 0) {
      warnings.add('已自动隐藏 $redacted 处疑似密码/密钥信息');
    }

    if (_privateIpRe.hasMatch(text)) {
      warnings.add('内容包含内网地址，请注意分享范围');
    }

    var truncated = false;
    if (maxChars > 0 && text.length > maxChars) {
      truncated = true;
      if (headTail && maxChars >= 200) {
        final headLen = (maxChars * 0.7).round();
        final tailLen = maxChars - headLen;
        final head = text.substring(0, headLen);
        final tail = text.substring(text.length - tailLen);
        text = '$head\n…（中间过长片段已自动省略以保留首尾核心信息）…\n$tail';
      } else if (preferTail) {
        final keep = text.substring(text.length - maxChars);
        text = '…（较早内容已自动截断以提升分析速度）…\n$keep';
      } else {
        final keep = text.substring(0, maxChars);
        text = '$keep\n…（后续超长内容已自动截断以提升分析速度）…';
      }
      warnings.add('上下文较长，已自动截取核心片段以加快响应');
    }

    return TurtleSanitizedContext(
      text: text,
      redactedCount: redacted,
      truncated: truncated,
      warnings: warnings,
    );
  }
}
