import 'turtle_pro_project_store.dart';

/// High-level user intent in Turtle Pro Mode (V6 §2).
/// Discussion is the default; file rendering requires explicit authorization.
enum TurtleProIntentKind {
  discuss,
  research,
  confirmCopy,
  lockPage,
  unlockPage,
  renderSinglePage,
  renderDeck,
  merge,
  exportOnly,
}

class TurtleProParsedIntent {
  const TurtleProParsedIntent({
    required this.kind,
    this.explicitPageNumbers = const <int>[],
    this.referringToLastPage = false,
    this.referringToCurrentPage = false,
    this.candidateIndex,
    this.requestedTotalPages,
    this.exportPdf = false,
    this.preserveNoBeautify = false,
    this.disallowWebSearch = false,
    this.requestWebSearch = false,
    this.requestKbSearch = false,
    this.guardReason = '',
  });

  final TurtleProIntentKind kind;

  /// 1-based page numbers explicitly named by the user (e.g. "第 2–4 页" -> [2,3,4]).
  final List<int> explicitPageNumbers;
  final bool referringToLastPage;
  final bool referringToCurrentPage;

  /// 1-based candidate index when user says "第二个再简洁一点" (NOT page 2).
  final int? candidateIndex;

  /// Explicit deck page count when user says "生成整份 12 页".
  final int? requestedTotalPages;
  final bool exportPdf;
  final bool preserveNoBeautify;
  final bool disallowWebSearch;
  final bool requestWebSearch;
  final bool requestKbSearch;
  final String guardReason;

  /// Whether this intent is allowed to launch a file-rendering/merge backend job.
  bool get triggersFileJob =>
      kind == TurtleProIntentKind.renderSinglePage ||
      kind == TurtleProIntentKind.renderDeck ||
      kind == TurtleProIntentKind.merge ||
      kind == TurtleProIntentKind.exportOnly;
}

/// Deterministic client-side guard & scope parser implementing V6 §2 rules:
/// - Default allows discussion without burning file-generation jobs.
/// - Recognizes negation ("先别生成"), questions ("怎么生成"), conditional &
///   future-tense phrasing ("明天再改") so they never trigger rendering.
/// - Distinguishes candidate references ("第二个标题/方向") from page references ("第二页/P2/2P").
class TurtleProIntentRouter {
  const TurtleProIntentRouter._();

  static const Map<String, int> _cnDigits = <String, int>{
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
    '十': 10,
    '十一': 11,
    '十二': 12,
    '十三': 13,
    '十四': 14,
    '十五': 15,
    '十六': 16,
    '十七': 17,
    '十八': 18,
    '十九': 19,
    '二十': 20,
  };

  static final RegExp _negationGuardRe = RegExp(
    r'先别生成|不要生成|别生成|暂不生成|先不做|先别做|不要做|别做|别渲染|先别渲染|不用生成|暂缓生成|先不渲染',
  );

  static final RegExp _questionGuardRe = RegExp(
    r'怎么生成|如何生成|能不能生成|可以生成吗|怎么合并|怎么导出|如何导出|什么是|为什么',
  );

  static final RegExp _futureIntentGuardRe = RegExp(
    r'明天再|后天再|下周再|晚点再|过会儿再|回头再|之后再改|下次再',
  );

  static final RegExp _confirmOnlyRe = RegExp(
    r'^(?:就用这个|就这个|采用这个|采用这版|定稿这版|确认这版|确认文案|选这个|用这个)(?:[，,。.！!]\s*(?:先别|不要|不用).*)?$',
  );

  static final RegExp _lockRe = RegExp(r'(?:锁定|锁住)(?:第|这|本|P|\d)');
  static final RegExp _unlockRe = RegExp(r'(?:解锁|取消锁定)(?:第|这|本|P|\d)');

  static final RegExp _mergeRe = RegExp(
    r'合并|合在一起|拼成一份|拼在一起|整合为一份|重新合并',
  );

  static final RegExp _exportPdfRe = RegExp(
    r'导出\s*pdf|转成\s*pdf|输出\s*pdf|生成\s*pdf',
    caseSensitive: false,
  );

  static final RegExp _renderActionRe = RegExp(
    r'生成|制作|出稿|渲染|做出来|做出|出图|出一版|出一份|做一版|做一份|做一个|做一页|出一页|单独做|直接做|开始做|按这版做|按这个做|重做|重新做|把.{0,10}(?:页|P|\d).{0,4}(?:做|出|生成|改|更新)|改一下第|修改第|更新第',
  );

  static final RegExp _discussOnlyHintRe = RegExp(
    r'先讨论|先聊聊|给.{0,4}方向|给.{0,4}方案|简洁一点|润色|比较一下|对比一下|解释一下|分析一下|保留这句|改一下文案|文案再',
  );

  static final RegExp _wishOrGoalRe = RegExp(
    r'(?:我想|想要|打算|计划|准备|想先|我像)(?:做|写|搞|弄)',
  );

  static final RegExp _explicitImmediateRenderRe = RegExp(
    r'直接生成|立即生成|马上生成|立刻生成|直接出稿|直接渲染|按这版直接做',
  );

  static final RegExp _disallowWebRe = RegExp(
    r'禁网|不联网|不要联网|别联网|禁止联网|不要外搜|离线',
  );

  static final RegExp _webSearchRe = RegExp(r'联网|查公开资料|上网查|外部数据|外搜');
  static final RegExp _kbSearchRe = RegExp(r'知识库|内部资料|内部口径|历史纪要');

  static final RegExp _candidateRefRe = RegExp(
    r'第\s*([一二两三四五六七八九十\d]+)\s*个(?:方向|方案|版本|候选|标题|选项|点)?',
  );

  static final RegExp _totalPagesRe = RegExp(
    r'(?:整份|共|总共|一共|完整)\s*(\d{1,3})\s*页',
  );

  static TurtleProParsedIntent parse(String rawInput) {
    final text = rawInput.trim();
    if (text.isEmpty) {
      return const TurtleProParsedIntent(kind: TurtleProIntentKind.discuss);
    }

    final disallowWeb = _disallowWebRe.hasMatch(text);
    final wantWeb = !disallowWeb && _webSearchRe.hasMatch(text);
    final wantKb = _kbSearchRe.hasMatch(text);
    final exportPdf = _exportPdfRe.hasMatch(text);
    final noBeautify = text.contains('不要美化') || text.contains('不美化');
    final explicitPages = parseExplicitPageNumbers(text);
    final refersLast = text.contains('最后一页') || text.contains('尾页');
    final refersCurrent =
        text.contains('本页') || text.contains('这一页') || text.contains('当前页');
    final candidateIdx = _parseCandidateIndex(text);
    final totalPages = _parseTotalPages(text);

    // 1. Hard guards: negation, meta-questions, future-tense intents NEVER trigger file jobs.
    if (_negationGuardRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: _confirmOnlyRe.hasMatch(text)
            ? TurtleProIntentKind.confirmCopy
            : TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
        requestWebSearch: wantWeb,
        requestKbSearch: wantKb,
        guardReason: '检测到否定或暂缓指令，仅进行文字讨论/确认，不触发文件生成',
      );
    }
    if (_questionGuardRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
        guardReason: '检测到咨询类问句，仅文字解答',
      );
    }
    if (_futureIntentGuardRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
        guardReason: '检测到将来时意图，保留为会话备忘，不立即创建任务',
      );
    }

    // 2. Lock / unlock
    if (_unlockRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.unlockPage,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
      );
    }
    if (_lockRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.lockPage,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
      );
    }

    // 3. Copy confirmation only ("就用这个" / "就这个") -> confirm without rendering.
    if (_confirmOnlyRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.confirmCopy,
        explicitPageNumbers: explicitPages,
        referringToCurrentPage: true,
        candidateIndex: candidateIdx,
      );
    }

    // 4. Merge (e.g. "把两页合并，先不要美化" / "重新合并并导出 PDF")
    if (_mergeRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.merge,
        explicitPageNumbers: explicitPages,
        exportPdf: exportPdf,
        preserveNoBeautify: noBeautify,
        disallowWebSearch: disallowWeb,
      );
    }

    // 5. Pure discussion / research hints without explicit render verb
    final hasRenderVerb = _renderActionRe.hasMatch(text);
    if (!hasRenderVerb) {
      if (exportPdf) {
        return TurtleProParsedIntent(
          kind: TurtleProIntentKind.exportOnly,
          explicitPageNumbers: explicitPages,
          exportPdf: true,
          disallowWebSearch: disallowWeb,
        );
      }
      if (wantWeb || wantKb) {
        return TurtleProParsedIntent(
          kind: TurtleProIntentKind.research,
          explicitPageNumbers: explicitPages,
          referringToLastPage: refersLast,
          referringToCurrentPage: refersCurrent,
          candidateIndex: candidateIdx,
          disallowWebSearch: disallowWeb,
          requestWebSearch: wantWeb,
          requestKbSearch: wantKb,
        );
      }
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
      );
    }

    // If user expresses a wish/goal ("我想做一个能源相关的BP") without explicitly
    // commanding immediate generation ("直接生成"), keep it in discussion/outline
    // flow so we never prematurely launch a heavy rendering job (V6 §2).
    if (_wishOrGoalRe.hasMatch(text) &&
        !_explicitImmediateRenderRe.hasMatch(text)) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
        requestWebSearch: wantWeb,
        requestKbSearch: wantKb,
      );
    }

    // If explicitly asking to discuss/polish/brainstorm and NOT commanding render
    if (_discussOnlyHintRe.hasMatch(text) &&
        !text.contains('生成') &&
        !text.contains('直接做') &&
        !text.contains('出稿')) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.discuss,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
        candidateIndex: candidateIdx,
        disallowWebSearch: disallowWeb,
      );
    }

    // 6. Single-page render vs full-deck render
    final isSinglePage =
        (explicitPages.length == 1 && totalPages == null) ||
        (explicitPages.isEmpty &&
            totalPages == null &&
            (refersCurrent ||
                refersLast ||
                text.contains('一页') ||
                text.contains('单页')));

    if (isSinglePage) {
      return TurtleProParsedIntent(
        kind: TurtleProIntentKind.renderSinglePage,
        explicitPageNumbers: explicitPages,
        referringToLastPage: refersLast,
        referringToCurrentPage: refersCurrent,
        requestedTotalPages: 1,
        exportPdf: exportPdf,
        disallowWebSearch: disallowWeb,
        requestWebSearch: wantWeb,
        requestKbSearch: wantKb,
      );
    }

    return TurtleProParsedIntent(
      kind: TurtleProIntentKind.renderDeck,
      explicitPageNumbers: explicitPages,
      requestedTotalPages: totalPages,
      exportPdf: exportPdf,
      disallowWebSearch: disallowWeb,
      requestWebSearch: wantWeb,
      requestKbSearch: wantKb,
    );
  }

  /// Parses explicit 1-based page numbers from natural Chinese/English input:
  /// supports `1P`, `P1`, `第一页`, `第 2–4 页`, `第2-4页`, `P2-P4`.
  /// Does NOT match candidate phrases like `第二个标题` or `第二个方向`.
  static List<int> parseExplicitPageNumbers(String text) {
    final result = <int>{};

    // Range: 第 2-4 页 / 第 2–4 页 / P2-4 / P2-P4
    final rangeRe = RegExp(
      r'(?:第\s*(\d{1,3})\s*[-–—~至到]\s*(\d{1,3})\s*页|[Pp]\s*(\d{1,3})\s*[-–—~至到]\s*[Pp]?\s*(\d{1,3}))',
    );
    for (final m in rangeRe.allMatches(text)) {
      final a = int.tryParse(m.group(1) ?? m.group(3) ?? '');
      final b = int.tryParse(m.group(2) ?? m.group(4) ?? '');
      if (a != null && b != null && a >= 1 && b >= a && (b - a) <= 100) {
        for (var i = a; i <= b; i++) {
          result.add(i);
        }
      }
    }

    // Single numeric: 第 1 页 / 1P / P1
    final singleNumRe = RegExp(
      r'第\s*(\d{1,3})\s*页|(?<![A-Za-z0-9])(\d{1,3})\s*[Pp](?![A-Za-z0-9])|(?<![A-Za-z0-9])[Pp]\s*(\d{1,3})(?![A-Za-z0-9])',
    );
    for (final m in singleNumRe.allMatches(text)) {
      final n = int.tryParse(m.group(1) ?? m.group(2) ?? m.group(3) ?? '');
      if (n != null && n >= 1 && n <= 200) {
        result.add(n);
      }
    }

    // Single Chinese numeral: 第一页 / 第二页 / 第十页
    final singleCnRe = RegExp(r'第\s*([一二两三四五六七八九十]{1,3})\s*页');
    for (final m in singleCnRe.allMatches(text)) {
      final cn = m.group(1) ?? '';
      final n = _cnDigits[cn];
      if (n != null) result.add(n);
    }

    final sorted = result.toList()..sort();
    return sorted;
  }

  static int? _parseCandidateIndex(String text) {
    final m = _candidateRefRe.firstMatch(text);
    if (m == null) return null;
    final token = (m.group(1) ?? '').trim();
    return int.tryParse(token) ?? _cnDigits[token];
  }

  static int? _parseTotalPages(String text) {
    final m = _totalPagesRe.firstMatch(text);
    if (m == null) return null;
    final n = int.tryParse(m.group(1) ?? '');
    if (n != null && n >= 1 && n <= 200) return n;
    return null;
  }

  /// Resolves parsed page references into stable `pageId`s from [project] (V6 §2).
  static List<String> resolveTargetPageIds(
    TurtleProProject project,
    TurtleProParsedIntent intent,
  ) {
    final order = project.pageOrder;
    if (order.isEmpty) return const <String>[];

    final resolved = <String>[];
    final seen = <String>{};
    for (final num in intent.explicitPageNumbers) {
      if (num >= 1 && num <= order.length) {
        final id = order[num - 1];
        if (seen.add(id)) resolved.add(id);
      }
    }
    if (intent.referringToLastPage && order.isNotEmpty) {
      final last = order.last;
      if (seen.add(last)) resolved.add(last);
    }
    if (resolved.isNotEmpty) return resolved;

    if (project.activePageId != null && order.contains(project.activePageId)) {
      return <String>[project.activePageId!];
    }
    return <String>[order.first];
  }
}
