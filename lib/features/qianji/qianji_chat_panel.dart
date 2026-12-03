import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../auth/auth_session.dart';
import '../chat/file_download.dart' as file_dl;
import '../chat/im_ui_kit.dart';
import '../shell/dunes_main_tab_bar.dart';
import '../kb/kb_document_preview_modal.dart';
import '../meeting/native_meeting_detail_page.dart';
import '../shell/dunes_toast.dart';
import 'qianji_chat_service.dart';

const qianjiAllScopes = '全部板块';

const _purple = ImVisualTokens.purple;
const _ink = Color(0xFF1A1726);
const _muted = Color(0xFF7D778C);
const _faint = Color(0xFFA7A1B6);
const _line = Color(0xFFEBE7F3);
const _soft = ImVisualTokens.iosGroupedBgLight;
const _tint = Color(0xFFF6F4FA);
const _hoverBg = Color(0xFFF0EDF7);
const _disabled = Color(0xFFC9C4D6);
const _errorRed = Color(0xFFEA4B4B);

const qianjiScopeIcons = <String, IconData>{
  qianjiAllScopes: Icons.auto_awesome_rounded,
  '资金流向': Icons.account_balance_rounded,
  '月结': Icons.receipt_long_rounded,
  '资金借调': Icons.account_balance_wallet_rounded,
  '差旅管理': Icons.flight_takeoff_rounded,
  '工作情况': Icons.groups_outlined,
  '员工画像': Icons.person_search_rounded,
  '使用热力': Icons.grid_view_rounded,
  '会议纪要': Icons.fact_check_outlined,
  'IM会话': Icons.forum_outlined,
  '知识库': Icons.folder_shared_outlined,
  '任务': Icons.task_alt_outlined,
  '日报': Icons.edit_calendar_outlined,
  '群响应': Icons.mark_chat_unread_outlined,
  '提案时效': Icons.timer_outlined,
  '研发账号': Icons.manage_accounts_outlined,
};

class QianjiChatScope {
  const QianjiChatScope(this.label, this.onOpen);

  final String label;

  /// 原页面入口；为 null 时该板块不可选。
  final VoidCallback? onOpen;
}

class QianjiChatScopeGroup {
  const QianjiChatScopeGroup(
    this.title,
    this.scopes, {
    this.initiallyExpanded = false,
  });

  final String title;
  final List<QianjiChatScope> scopes;
  final bool initiallyExpanded;
}

List<String> qianjiScopeSuggestions(String scope) => switch (scope) {
  '资金流向' => const ['资金流向概览', '资金流向流水列表'],
  '月结' => const ['月结概览', '应收账单列表', '应付账单列表', '应收逾期多少？', '应付逾期多少？'],
  '资金借调' => const ['资金借调有多少条记录？', '资金借调未结清列表', '资金借调逾期多少？'],
  '任务' => const ['我的任务有多少？', '我的进行中任务列表', '我的已完成任务有多少？'],
  '知识库' => const ['知识库有多少文档？', '知识库人员列表'],
  'IM会话' => const ['IM会话有多少？', 'IM会话人员列表'],
  '会议纪要' => const ['会议纪要有多少？', '会议纪要列表'],
  '使用热力' => const ['使用热力概览', '使用热力有多少人？'],
  '研发账号' => const ['研发账号有多少？'],
  '提案时效' => const ['提案时效有多少提案？', '提案时效列表'],
  '差旅管理' || '工作情况' || '员工画像' => ['$scope有多少人？'],
  '日报' || '群响应' => ['$scope有多少？'],
  _ => const [],
};

final _detailAsk = RegExp(
  r'明细|列表|清单|名单|详情|详细|哪些|有谁|是谁|列出|列一下|都有什么|每个|逐个|excel|导出|表格',
  caseSensitive: false,
);

/// 问题里明确要明细/列表时才默认展开查询明细。
bool qianjiAsksForDetail(String question) => _detailAsk.hasMatch(question);

/// 新版饕：独立对话查询页。会话与小饕历史不共用，结果按当前权限实时重查。
class QianjiChatPanel extends StatefulWidget {
  const QianjiChatPanel({
    super.key,
    required this.scopeGroups,
    required this.onSwitchLegacy,
    this.session,
    this.chatService,
  });

  final List<QianjiChatScopeGroup> scopeGroups;
  final VoidCallback onSwitchLegacy;
  final AuthSession? session;
  final QianjiChatService? chatService;

  @override
  State<QianjiChatPanel> createState() => _QianjiChatPanelState();
}

class _QianjiChatPanelState extends State<QianjiChatPanel>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _composerKey = GlobalKey();
  final _scroll = ScrollController();
  late final AnimationController _sidebarAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 200),
  );
  late final _sidebarCurve = CurvedAnimation(
    parent: _sidebarAnim,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  bool _sidebarOpen = false;
  bool _composerFocused = false;
  int _view = 0;
  Object? _freshReplyId;
  bool _sidebarInitialized = false;
  bool _wide = false;
  String _scope = qianjiAllScopes;

  List<dynamic> _history = [];
  bool _historyHasMore = false;
  bool _historyLoading = false;
  bool _historyExpanded = true;
  List<dynamic> _turns = [];
  int? _chatId;
  bool _busy = false;
  final Set<int> _exportingTurnIds = <int>{};
  bool _hasOlder = false;
  String? _error;
  String? _pendingQuestion;
  String _pendingScope = qianjiAllScopes;
  String _streamText = '';
  String _streamProgress = '';
  List<dynamic> _streamSources = const [];
  String? _failedQuestion;
  int _generation = 0;
  bool? _visible;
  bool _sessionRestored = false;
  final Map<String, bool> _groupExpanded = {};
  final _sidebarScroll = ScrollController();
  final _historySearchController = TextEditingController();
  final _historySearchFocus = FocusNode();
  String _historyQuery = '';
  bool _historySearchOpen = false;
  String _welcomeGroup = '';
  bool _nearBottom = true;
  bool _showScrollDown = false;
  bool _slashMenuOpen = false;
  String _slashQuery = '';
  _QuotedSource? _quotedSource;
  _QianjiBgJob? _bgTracker;
  QianjiChatService? _ownedService;
  Timer? _draftPersistTimer;

  String get _bgKey => widget.chatService != null
      ? 'svc_${identityHashCode(widget.chatService)}'
      : _prefsPrefix;

  QianjiChatService? get _service {
    if (widget.chatService != null) return widget.chatService;
    final s = widget.session;
    if (s == null) return null;
    return _ownedService ??= QianjiChatService(s);
  }

  Map<String, VoidCallback?> get _scopeActions => {
    for (final group in widget.scopeGroups)
      for (final scope in group.scopes) scope.label: scope.onOpen,
  };

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (_composerFocused != _focusNode.hasFocus) {
        setState(() => _composerFocused = _focusNode.hasFocus);
      }
    });
    _scroll.addListener(_onScrollChanged);
    _controller.addListener(_onDraftChanged);
    _attachBgTracker();
    unawaited(_restoreSessionThenLoad());
  }

  void _attachBgTracker() {
    final job = _QianjiBgJob.get(_bgKey);
    if (job == null) return;
    _bgTracker?.removeListener(_onBgJobChanged);
    _bgTracker = job;
    job.addListener(_onBgJobChanged);
    _syncFromBgJob(job, initial: true);
  }

  void _onBgJobChanged() {
    final job = _bgTracker;
    if (!mounted || job == null) return;
    _syncFromBgJob(job);
  }

  void _syncFromBgJob(_QianjiBgJob job, {bool initial = false}) {
    if (!mounted) return;
    if (job.running) {
      setState(() {
        _busy = true;
        _error = null;
        _failedQuestion = null;
        if (job.chatId != null) _chatId = job.chatId;
        _pendingQuestion = job.question;
        _pendingScope = job.scope;
        _streamText = job.streamText;
        _streamProgress = job.streamProgress;
        _streamSources = job.streamSources;
      });
      if (!initial) _scrollToBottom();
      return;
    }
    if (job.completedTurn != null) {
      final turn = job.completedTurn!;
      final autoExport = job.shouldAutoExport;
      final hadStream = job.streamText.isNotEmpty;
      final cid = job.chatId;
      _QianjiBgJob.clear(_bgKey, job);
      _bgTracker?.removeListener(_onBgJobChanged);
      _bgTracker = null;
      final alreadyHas = _turns.any((t) => t is Map && t['id'] == turn['id']);
      setState(() {
        if (cid != null) _chatId = cid;
        if (!alreadyHas) _turns = [..._turns, turn];
        _pendingQuestion = null;
        _freshReplyId = hadStream ? null : turn['id'];
        _streamText = '';
        _streamProgress = '';
        _streamSources = const [];
        _busy = false;
      });
      _scrollToBottom();
      unawaited(_persistSession());
      unawaited(_loadHistory());
      if (autoExport) unawaited(_exportTurn(turn));
      return;
    }
    if (job.failed) {
      final q = job.question;
      _QianjiBgJob.clear(_bgKey, job);
      _bgTracker?.removeListener(_onBgJobChanged);
      _bgTracker = null;
      setState(() {
        _pendingQuestion = null;
        _failedQuestion = q;
        _streamText = '';
        _streamProgress = '';
        _streamSources = const [];
        _busy = false;
      });
      _scrollToBottom();
    }
  }

  String get _prefsPrefix {
    final uid = widget.session?.userId ?? 'anon';
    final base = widget.session?.apiBase ?? '';
    return 'qianji_chat_${uid}_$base';
  }

  void _onScrollChanged() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.positions.last;
    final near = (pos.maxScrollExtent - pos.pixels) <= 84;
    final showBtn = !near && _turns.isNotEmpty && pos.maxScrollExtent > 120;
    if (near != _nearBottom || showBtn != _showScrollDown) {
      setState(() {
        _nearBottom = near;
        _showScrollDown = showBtn;
      });
    }
  }

  void _onDraftChanged() {
    final raw = _controller.text;
    final isSlash = raw.startsWith('/') && !raw.contains('\n') && raw.length <= 24;
    final query = isSlash ? raw.substring(1).trim() : '';
    if (isSlash != _slashMenuOpen || query != _slashQuery) {
      setState(() {
        _slashMenuOpen = isSlash;
        _slashQuery = query;
      });
    }
    _draftPersistTimer?.cancel();
    _draftPersistTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) unawaited(_persistSession());
    });
  }

  Future<void> _restoreSessionThenLoad() async {
    await _restoreSession();
    if (!mounted) return;
    unawaited(_loadHistory());
    final id = _chatId;
    if (id != null) unawaited(_openChat(id));
  }

  Future<void> _restoreSession() async {
    if (_sessionRestored) return;
    _sessionRestored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = _prefsPrefix;
      final chatId = prefs.getInt('${prefix}_chatId');
      final scope = prefs.getString('${prefix}_scope');
      final draft = prefs.getString('${prefix}_draft') ?? '';
      final sidebarOpen = prefs.getBool('${prefix}_sidebarOpen') ?? false;
      final historyExpanded =
          prefs.getBool('${prefix}_historyExpanded') ?? false;
      final groups =
          prefs.getStringList('${prefix}_groups') ?? const <String>[];
      if (!mounted) return;
      setState(() {
        if (chatId != null) _chatId = chatId;
        if (scope != null && scope.isNotEmpty) _scope = scope;
        if (draft.isNotEmpty) {
          _controller.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          );
        }
        _historyExpanded = historyExpanded;
        for (final title in groups) {
          _groupExpanded[title] = true;
        }
        if (sidebarOpen) {
          _sidebarOpen = true;
          _sidebarAnim.value = 1;
          _sidebarInitialized = true;
        }
      });
    } catch (_) {
      // ignore restore failures
    }
  }

  Future<void> _persistSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = _prefsPrefix;
      final id = _chatId;
      if (id == null) {
        await prefs.remove('${prefix}_chatId');
      } else {
        await prefs.setInt('${prefix}_chatId', id);
      }
      await prefs.setString('${prefix}_scope', _scope);
      await prefs.setString('${prefix}_draft', _controller.text);
      await prefs.setBool('${prefix}_sidebarOpen', _sidebarOpen);
      await prefs.setBool('${prefix}_historyExpanded', _historyExpanded);
      await prefs.setStringList('${prefix}_groups', [
        for (final e in _groupExpanded.entries)
          if (e.value) e.key,
      ]);
    } catch (_) {
      // ignore persist failures
    }
  }

  void _setSidebar(bool open) {
    _sidebarOpen = open;
    if (open) {
      unawaited(_sidebarAnim.forward());
    } else {
      unawaited(_sidebarAnim.reverse());
    }
    unawaited(_persistSession());
  }

  void _toggleSidebar() => setState(() => _setSidebar(!_sidebarOpen));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Host keep-alive hides hub with TickerMode(false). Keep in-memory
    // chatId / turns / sidebar / scope / draft so leave+return restores.
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible == visible) return;
    final wasVisible = _visible;
    _visible = visible;
    if (!visible && wasVisible == true) {
      _focusNode.unfocus();
    }
    if (visible && wasVisible == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _visible != true) return;
        _attachBgTracker();
        unawaited(_loadHistory());
        final id = _chatId;
        if (id != null && _turns.isEmpty && !_busy) unawaited(_openChat(id));
      });
    }
  }

  /// 点输入区以外（空白、板块、模块入口）时收起键盘。
  void _dismissKeyboardIfOutsideComposer(PointerDownEvent event) {
    if (!_focusNode.hasFocus) return;
    final box = _composerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) {
      _focusNode.unfocus();
      return;
    }
    final local = box.globalToLocal(event.position);
    if (!box.size.contains(local)) _focusNode.unfocus();
  }

  @override
  void didUpdateWidget(covariant QianjiChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatService == widget.chatService &&
        oldWidget.session == widget.session) {
      return;
    }
    final sameAccount =
        oldWidget.chatService == widget.chatService &&
        oldWidget.session?.userId == widget.session?.userId &&
        oldWidget.session?.apiBase == widget.session?.apiBase;
    final previousId = sameAccount ? _chatId : null;
    _ownedService = null;
    if (!sameAccount) {
      _bgTracker?.removeListener(_onBgJobChanged);
      _bgTracker = null;
      _quotedSource = null;
      _slashMenuOpen = false;
      _slashQuery = '';
    }
    _generation++;
    _history = [];
    _historyHasMore = false;
    _historyLoading = false;
    _turns = [];
    _chatId = previousId;
    _hasOlder = false;
    _busy = false;
    _error = null;
    _pendingQuestion = null;
    _streamText = '';
    _streamProgress = '';
    _streamSources = const [];
    _failedQuestion = null;
    if (!sameAccount) _controller.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _visible != true) return;
      unawaited(_loadHistory());
      if (previousId != null) unawaited(_openChat(previousId));
    });
  }

  @override
  void dispose() {
    // 不在页面销毁/切走时取消正在进行的流式回复，确保切其他页面再返回时异步继续生成或已显示完整答案。
    _draftPersistTimer?.cancel();
    _bgTracker?.removeListener(_onBgJobChanged);
    _sidebarAnim.dispose();
    _sidebarScroll.dispose();
    _historySearchController.dispose();
    _historySearchFocus.dispose();
    _controller.dispose();
    _focusNode.dispose();
    _scroll.removeListener(_onScrollChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool force = false}) {
    if (!force && !_nearBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.positions.last;
      if (force && _showScrollDown) {
        setState(() {
          _nearBottom = true;
          _showScrollDown = false;
        });
      }
      unawaited(
        position.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  void _stopGenerating() {
    if (!_busy) return;
    _generation++;
    final job = _bgTracker;
    if (job != null) {
      job.cancel();
      _QianjiBgJob.clear(_bgKey, job);
      job.removeListener(_onBgJobChanged);
      _bgTracker = null;
    } else {
      _service?.cancelActiveStream();
    }
    final question = _pendingQuestion;
    final partial = _streamText.trim();
    final scope = _streamSources.isNotEmpty
        ? '会议纪要'
        : _pendingScope;
    setState(() {
      _busy = false;
      _pendingQuestion = null;
      _streamText = '';
      _streamProgress = '';
      if (question != null && partial.isNotEmpty) {
        _turns = [
          ..._turns,
          {
            'id': -DateTime.now().millisecondsSinceEpoch,
            'scope': scope,
            'question': question,
            'reply': '$partial\n\n（已停止生成）',
            if (_streamSources.isNotEmpty)
              'data': {'meetingSources': _streamSources},
          },
        ];
      } else if (question != null && _controller.text.trim().isEmpty) {
        _controller.value = TextEditingValue(
          text: question,
          selection: TextSelection.collapsed(offset: question.length),
        );
      }
      _streamSources = const [];
    });
    showDunesToast(context, '已停止生成');
  }

  Future<void> _loadHistory({bool more = false}) async {
    final service = _service;
    final generation = _generation;
    if (service == null || _historyLoading) return;
    setState(() => _historyLoading = true);
    try {
      final history = await service.conversations(
        offset: more ? _history.length : 0,
      );
      if (mounted && generation == _generation) {
        setState(() {
          if (more) {
            final existing = _history.map((item) => item['id']).toSet();
            _history = [
              ..._history,
              ...history.where((item) => !existing.contains(item['id'])),
            ];
          } else {
            _history = history;
          }
          _historyHasMore = history.length == 30;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = '无法读取对话历史，请稍后重试');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _historyLoading = false);
      }
    }
  }

  Future<void> _openChat(int id) async {
    final service = _service;
    final generation = _generation;
    if (service == null || _busy) return;
    if (_chatId == id && _turns.isNotEmpty && _error == null) {
      if (!_wide) setState(() => _setSidebar(false));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _failedQuestion = null;
      _quotedSource = null;
      _slashMenuOpen = false;
      _slashQuery = '';
      if (!_wide) _setSidebar(false);
      _chatId = null;
      _turns = [];
      _freshReplyId = null;
      _view++;
    });
    try {
      final turns = await service.turns(id);
      if (mounted && generation == _generation) {
        setState(() {
          _chatId = id;
          _turns = turns;
          _hasOlder = turns.length == 10;
        });
        unawaited(_persistSession());
        _scrollToBottom();
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = '无法读取此对话，请检查权限或稍后重试');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadOlder() async {
    final service = _service;
    final id = _chatId;
    final generation = _generation;
    if (service == null || id == null || _turns.isEmpty || _busy) return;
    final before = (_turns.first['id'] as num?)?.toInt() ?? 0;
    if (before <= 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final older = await service.turns(id, before: before);
      if (mounted && generation == _generation && _chatId == id) {
        setState(() {
          _turns = [...older, ..._turns];
          _hasOlder = older.length == 10;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = '无法读取更早的对话，请稍后重试');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
  }

  void _quoteSource(_QuotedSource src) {
    setState(() {
      _quotedSource = src;
      if (_scope != qianjiAllScopes && _scope != '会议纪要' && _scope != '知识库') {
        _scope = src.isKB ? '知识库' : '会议纪要';
      }
    });
    _focusNode.requestFocus();
  }

  Future<void> _send([String? preset]) async {
    final service = _service;
    final scope = _scope;
    final rawQuestion = (preset ?? _controller.text).trim();
    if (service == null || rawQuestion.isEmpty || _busy) return;
    final quoted = preset == null ? _quotedSource : null;
    final question = quoted == null
        ? rawQuestion
        : '${quoted.formatPrefix()}$rawQuestion';
    setState(() {
      _busy = true;
      _error = null;
      _failedQuestion = null;
      _pendingQuestion = question;
      _pendingScope = scope;
      _streamText = '';
      _streamProgress = '';
      _streamSources = const [];
      _slashMenuOpen = false;
      _slashQuery = '';
      _quotedSource = null;
      _nearBottom = true;
      _showScrollDown = false;
      _controller.clear();
    });
    _scrollToBottom(force: true);
    final job = _QianjiBgJob.start(
      key: _bgKey,
      service: service,
      initialChatId: _chatId,
      scope: scope,
      question: question,
    );
    _bgTracker?.removeListener(_onBgJobChanged);
    _bgTracker = job;
    job.addListener(_onBgJobChanged);
    await job.future;
  }

  void _newChat() {
    if (_busy) return;
    setState(() {
      _chatId = null;
      _turns = [];
      _hasOlder = false;
      _error = null;
      _failedQuestion = null;
      _freshReplyId = null;
      _scope = qianjiAllScopes;
      _quotedSource = null;
      _slashMenuOpen = false;
      _slashQuery = '';
      _view++;
      if (!_wide) _setSidebar(false);
      _controller.clear();
    });
    unawaited(_persistSession());
  }

  Future<void> _deleteChat(int id) async {
    final service = _service;
    if (service == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteChatDialog(),
    );
    if (confirmed != true || !mounted) return;
    final generation = _generation;
    try {
      await service.delete(id);
      if (!mounted || generation != _generation) return;
      setState(() {
        _history = [
          for (final item in _history)
            if (item is! Map || item['id'] != id) item,
        ];
        if (_chatId == id) {
          _chatId = null;
          _turns = [];
          _hasOlder = false;
          _failedQuestion = null;
        }
      });
      showDunesToast(context, '已删除对话');
    } catch (_) {
      if (mounted) showDunesToast(context, '删除失败，请稍后重试');
    }
  }

  Future<void> _deleteAllChats() async {
    final service = _service;
    if (service == null || _busy || _history.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAllChatsDialog(),
    );
    if (confirmed != true || !mounted) return;
    final generation = _generation;
    setState(() => _historyLoading = true);
    try {
      var guard = 0;
      while (guard < 40) {
        guard += 1;
        final batch = await service.conversations(offset: 0);
        if (batch.isEmpty) break;
        for (final raw in batch) {
          if (raw is! Map) continue;
          final id = (raw['id'] as num?)?.toInt();
          if (id != null) await service.delete(id);
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _history = [];
        _historyHasMore = false;
        _chatId = null;
        _turns = [];
        _hasOlder = false;
        _failedQuestion = null;
        _historyLoading = false;
      });
      showDunesToast(context, '已清空');
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _historyLoading = false);
      showDunesToast(context, '清空失败，请稍后重试');
      unawaited(_loadHistory());
    }
  }

  void _editFailed() {
    final question = _failedQuestion;
    if (question == null) return;
    setState(() => _failedQuestion = null);
    _controller.value = TextEditingValue(
      text: question,
      selection: TextSelection.collapsed(offset: question.length),
    );
    _focusNode.requestFocus();
  }

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    showDunesToast(context, '已复制');
  }

  /// 回答有没有帮助：后端记日志，用来整理问答评测集。
  Future<void> _sendFeedback(
    int turnId,
    bool helpful, {
    String comment = '',
  }) async {
    final service = _service;
    final chatId = _chatId;
    if (service == null || chatId == null) return;
    try {
      await service.feedback(chatId, turnId, helpful, comment: comment);
      if (mounted) {
        showDunesToast(
          context,
          comment.isNotEmpty
              ? '已补充原因，感谢反馈'
              : helpful
              ? '谢谢反馈'
              : '已记录，可补充具体原因',
        );
      }
    } catch (_) {
      if (mounted) showDunesToast(context, '反馈没有发送成功，请稍后再试');
    }
  }

  void _selectScope(String scope) {
    setState(() {
      _scope = scope;
      if (!_wide) _setSidebar(false);
    });
    unawaited(_persistSession());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        _wide = wide;
        if (!_sidebarInitialized) {
          // 左右分栏时也不默认展开侧栏，避免一进页面就被「限定查询范围」占掉主区。
          _sidebarOpen = false;
          _sidebarAnim.value = 0;
          _sidebarInitialized = true;
        }
        final sidebar = _buildSidebar();
        final main = Column(
          children: [
            _buildHeader(),
            Expanded(child: _centered(_buildBody())),
            _centered(_buildComposerArea()),
          ],
        );
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _dismissKeyboardIfOutsideComposer,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.34, 1.0],
                colors: ImVisualTokens.isDark(context)
                    ? [
                        const Color(0xFF231C38),
                        const Color(0xFF14141D),
                        const Color(0xFF12121A),
                      ]
                    : [
                        const Color(0xFFE5DCFA),
                        const Color(0xFFF0EDF7),
                        const Color(0xFFF3F0F9),
                      ],
              ),
            ),
            child: AnimatedBuilder(
              animation: _sidebarCurve,
              child: main,
              builder: (context, main) {
                final t = _sidebarCurve.value;
                return Stack(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide && t > 0)
                          ClipRect(
                            child: Align(
                              alignment: Alignment.centerRight,
                              widthFactor: t,
                              child: Container(
                                width: 272,
                                decoration: BoxDecoration(
                                  border: Border(
                                    right: BorderSide(
                                      color: _c(_line, border: true),
                                    ),
                                  ),
                                ),
                                child: sidebar,
                              ),
                            ),
                          ),
                        Expanded(child: main!),
                      ],
                    ),
                    if (!wide && t > 0) ...[
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => setState(() => _setSidebar(false)),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.32 * t),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: -296 * (1 - t),
                        width: 296,
                        child: Material(
                          elevation: 16 * t,
                          shadowColor: const Color(0x66331E54),
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(22),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: sidebar,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Color _c(Color light, {bool surface = false, bool border = false}) =>
      DunesColors.resolve(
        context,
        light,
        role: surface
            ? DunesColorRole.surface
            : border
            ? DunesColorRole.border
            : DunesColorRole.foreground,
      );

  Widget _centered(Widget child) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: child,
    ),
  );

  Widget _buildHeader() {
    final hasChat = _turns.isNotEmpty || _chatId != null;
    final dark = ImVisualTokens.isDark(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: ImVisualTokens.cardSurface(
              context,
            ).withValues(alpha: dark ? 0.78 : 0.84),
            border: Border(
              bottom: BorderSide(
                color: ImVisualTokens.hairlineBorder(context),
                width: 0.6,
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: _sidebarOpen ? '收起板块' : '展开板块',
                      visualDensity: VisualDensity.compact,
                      onPressed: _toggleSidebar,
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        transitionBuilder: (child, animation) =>
                            RotationTransition(
                              turns: Tween(
                                begin: 0.85,
                                end: 1.0,
                              ).animate(animation),
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                        child: Icon(
                          _sidebarOpen
                              ? Icons.menu_open_rounded
                              : Icons.menu_rounded,
                          key: ValueKey(_sidebarOpen),
                          size: 21,
                          color: _c(_ink),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const QianjiTaoMark(size: 28),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '智能业务查询',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: _c(_ink),
                              context: context,
                            ),
                          ),
                          Text(
                            '按当前权限实时取数',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 10.5,
                              color: _c(_muted),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: animation,
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: hasChat
                          ? IconButton(
                              key: const ValueKey('new-chat'),
                              tooltip: '新对话',
                              visualDensity: VisualDensity.compact,
                              onPressed: _busy ? null : _newChat,
                              icon: Icon(
                                Icons.add_comment_outlined,
                                size: 20,
                                color: _c(_ink),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 4),
                    QianjiPillButton(
                      icon: Icons.dashboard_outlined,
                      label: '模块入口',
                      onTap: () {
                        _focusNode.unfocus();
                        widget.onSwitchLegacy();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final noContent =
        _turns.isEmpty && _pendingQuestion == null && _failedQuestion == null;
    final Widget child;
    if (noContent && !_busy) {
      child = KeyedSubtree(
        key: ValueKey('welcome-$_view'),
        child: _buildWelcome(),
      );
    } else if (noContent) {
      child = const _ChatSkeleton(key: ValueKey('loading'));
    } else {
      child = KeyedSubtree(
        key: ValueKey('chat-$_view'),
        child: _buildConversation(),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.015),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }

  Widget _buildConversation() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 820;
        final contentMax = isWide ? 800.0 : constraints.maxWidth;
        final bubbleMax = ((contentMax - 32) * 0.78).clamp(180.0, 620.0);
        final olderOffset = _hasOlder ? 1 : 0;
        final tail = (_pendingQuestion != null || _failedQuestion != null)
            ? 1
            : 0;
        return Stack(
          children: [
            ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(
                isWide ? 24 : 16,
                10,
                isWide ? 24 : 16,
                20,
              ),
              itemCount: olderOffset + _turns.length + tail,
              itemBuilder: (context, index) {
            Widget wrapCentered(Widget child) {
              if (!isWide) return child;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: child,
                ),
              );
            }

            if (_hasOlder && index == 0) {
              return wrapCentered(
                Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: _c(_purple),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                    onPressed: _busy ? null : _loadOlder,
                    icon: _busy
                        ? SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: _c(_purple),
                            ),
                          )
                        : const Icon(Icons.expand_less_rounded, size: 16),
                    label: Text(_busy ? '加载中…' : '查看更早的对话'),
                  ),
                ),
              );
            }
            final i = index - olderOffset;
            final gap = EdgeInsets.only(top: i == 0 ? 4 : 24);
            if (i < _turns.length) {
              final turn = _turns[i] as Map;
              final scope = '${turn['scope'] ?? ''}';
              final reply = '${turn['reply'] ?? ''}';
              final turnData = turn['data'];
              final exportable = _hasExportRows(turnData);
              final turnId = (turn['id'] as num?)?.toInt();
              final isLast = i == _turns.length - 1 && tail == 0;
              final fresh =
                  _freshReplyId != null && turn['id'] == _freshReplyId;
              return wrapCentered(
                Padding(
                  padding: gap,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Appear(
                        key: ValueKey('q-${turn['id']}'),
                        skip: fresh,
                        child: _QuestionBubble(
                          text: '${turn['question']}',
                          maxWidth: bubbleMax,
                          onCopy: () => _copy('${turn['question']}'),
                          onResend: _busy
                              ? null
                              : () => unawaited(_send('${turn['question']}')),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _Appear(
                        key: ValueKey('r-${turn['id']}'),
                        child: _ReplyCard(
                          scope: scope,
                          reply: reply,
                          reveal: fresh,
                          maxWidth: isWide ? 760 : bubbleMax + 64,
                          onCopy: () => _copy(reply),
                          onOpenPage: _scopeActions[scope],
                          onOpenMeeting: widget.session == null
                              ? null
                              : (meetingId) => unawaited(
                                  showNativeMeetingDetail(
                                    context: context,
                                    session: widget.session!,
                                    meetingId: meetingId,
                                  ),
                                ),
                          data: turnData,
                          exporting:
                              turnId != null &&
                              _exportingTurnIds.contains(turnId),
                          onExport:
                              exportable &&
                                  !_busy &&
                                  turnId != null &&
                                  !_exportingTurnIds.contains(turnId)
                              ? () => unawaited(_exportTurn(turn))
                              : null,
                          followUps: isLast && !_busy
                              ? _followUpsFor(turn)
                              : const [],
                          onFollowUp: (q) => unawaited(_send(q)),
                          onQuoteSource: _quoteSource,
                          onOpenKbDoc: widget.session == null
                              ? null
                              : (doc) => unawaited(
                                  showKbDocumentPreviewModal(
                                    context,
                                    session: widget.session!,
                                    docId: '${doc['docId'] ?? ''}',
                                    title: '${doc['title'] ?? '知识库文档'}',
                                    recordedBy: '${doc['recordedBy'] ?? ''}',
                                    onQuote: () => _quoteSource(
                                      _QuotedSource(
                                        title: '${doc['title'] ?? '知识库文档'}',
                                        meta: '${doc['recordedBy'] ?? ''}'
                                                .trim()
                                                .isNotEmpty
                                            ? '登记人：${doc['recordedBy']}'
                                            : '',
                                        isKB: true,
                                      ),
                                    ),
                                    onOpenFullPage: _scopeActions['知识库'] ??
                                        _scopeActions[scope],
                                  ),
                                ),
                          onRevealed: () => _scrollToBottom(),
                          onFeedback: turnId == null || turnId <= 0
                              ? null
                              : (helpful, {String comment = ''}) => unawaited(
                                  _sendFeedback(
                                    turnId,
                                    helpful,
                                    comment: comment,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
            final failed = _failedQuestion;
            return wrapCentered(
              Padding(
                padding: gap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Appear(
                      key: const ValueKey('q-pending'),
                      child: _QuestionBubble(
                        text: failed ?? _pendingQuestion!,
                        maxWidth: bubbleMax,
                        failed: failed != null,
                        onCopy: () => _copy(failed ?? _pendingQuestion!),
                        onResend: _busy
                            ? null
                            : () =>
                                  unawaited(_send(failed ?? _pendingQuestion!)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_streamText.isNotEmpty)
                      _ReplyCard(
                        scope: _streamSources.isNotEmpty
                            ? '会议纪要'
                            : (_pendingScope == qianjiAllScopes
                                  ? ''
                                  : _pendingScope),
                        reply: _streamText,
                        maxWidth: isWide ? 760 : bubbleMax + 64,
                        onCopy: () => _copy(_streamText),
                        onOpenPage: null,
                        onOpenMeeting: widget.session == null
                            ? null
                            : (meetingId) => unawaited(
                                showNativeMeetingDetail(
                                  context: context,
                                  session: widget.session!,
                                  meetingId: meetingId,
                                ),
                              ),
                        data: {'meetingSources': _streamSources},
                        onExport: null,
                        followUps: const [],
                        onFollowUp: (_) {},
                      ),
                    if (failed != null || _streamText.isEmpty)
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topLeft,
                          children: [...previous, ?current],
                        ),
                        child: failed != null
                            ? _FailedHint(
                                key: const ValueKey('failed'),
                                onRetry: () => unawaited(_send(failed)),
                                onEdit: _editFailed,
                              )
                            : _ThinkingCard(
                                key: const ValueKey('thinking'),
                                message: _streamProgress,
                                startedAt: _bgTracker?.startedAt,
                              ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
            Positioned(
              right: isWide ? 28 : 16,
              bottom: 12,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                offset: _showScrollDown ? Offset.zero : const Offset(0, 0.5),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _showScrollDown ? 1 : 0,
                  child: IgnorePointer(
                    ignoring: !_showScrollDown,
                    child: Material(
                      color: ImVisualTokens.cardSurface(context),
                      elevation: 6,
                      shadowColor: ImVisualTokens.purple.withValues(alpha: 0.24),
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: ImVisualTokens.hairlineBorder(context),
                          width: 0.8,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _scrollToBottom(force: true),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: _c(_purple),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '回到底部',
                                style: DunesTypography.sans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: _c(_purple),
                                  context: context,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<String> _followUpsFor(Map turn) {
    final fromServer = turn['suggestions'];
    // 板块默认问题是 const 列表，不能直接 insert。先复制成可改的。
    final list = <String>[
      if (fromServer is List)
        ...fromServer.map((e) => '$e').where((e) => e.trim().isNotEmpty)
      else
        ...qianjiScopeSuggestions('${turn['scope']}'),
    ];
    final asked = '${turn['question']}'.trim();
    if (_hasExportRows(turn['data']) &&
        !list.any((q) => q.contains('Excel') || q.contains('excel'))) {
      list.insert(0, '生成 Excel');
    }
    return list.where((q) => q != asked).take(4).toList();
  }

  bool _hasExportRows(dynamic value) {
    if (value is Map && value.containsKey('meetingSources')) return false;
    if (value is List) {
      return value.any((item) => item is Map && item.isNotEmpty);
    }
    if (value is Map) {
      for (final entry in value.entries) {
        if (const {
              'rows',
              'content',
              'items',
              'details',
              'legs',
              'modules',
              'owners',
            }.contains('${entry.key}') &&
            _hasExportRows(entry.value)) {
          return true;
        }
      }
      for (final item in value.values) {
        if (item is Map && _hasExportRows(item)) return true;
      }
      return value.entries.any((entry) {
        if (const {
          'scope',
          'month',
          'person',
          'department',
          'note',
        }.contains('${entry.key}')) {
          return false;
        }
        return entry.value != null &&
            entry.value is! Map &&
            entry.value is! List;
      });
    }
    return false;
  }

  Future<void> _exportTurn(Map turn) async {
    final service = _service;
    final chatId = _chatId;
    final turnId = (turn['id'] as num?)?.toInt();
    if (service == null ||
        chatId == null ||
        turnId == null ||
        _busy ||
        _exportingTurnIds.contains(turnId)) {
      return;
    }
    setState(() => _exportingTurnIds.add(turnId));
    try {
      final bytes = await service.exportTurn(chatId, turnId);
      final fileName = '饕查询_${turn['scope'] ?? '结果'}_$turnId.xlsx';
      if (isDesktopCommOnly) {
        final location = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Excel 工作簿', extensions: ['xlsx']),
          ],
        );
        if (location == null) return;
        await XFile.fromData(
          bytes,
          name: fileName,
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ).saveTo(location.path);
        if (mounted) showDunesToast(context, 'Excel 已保存');
      } else {
        final path = await file_dl.saveBytesAsFile(bytes, fileName);
        if (mounted) {
          showDunesToast(
            context,
            path == null || path.isEmpty ? 'Excel 已开始下载' : 'Excel 已保存：$path',
          );
        }
      }
    } catch (error) {
      if (mounted) {
        showDunesToast(
          context,
          error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingTurnIds.remove(turnId));
    }
  }

  static String _shortGroupTabLabel(String title) => switch (title) {
    '业务看板' => '看板',
    '工作概览' => '概览',
    '业务查阅' => '查阅',
    _ => title,
  };

  Widget _buildWelcome() {
    final name = widget.session?.displayName?.trim() ?? '';
    final scoped = _scope != qianjiAllScopes;
    final suggestions = qianjiScopeSuggestions(_scope);
    final availableGroups = [
      for (final group in widget.scopeGroups)
        if (group.scopes.any((s) => s.onOpen != null)) group,
    ];
    final activeGroup = availableGroups.any((g) => g.title == _welcomeGroup)
        ? _welcomeGroup
        : '';
    final allBoards = [
      for (final group in availableGroups)
        for (final scope in group.scopes)
          if (scope.onOpen != null) scope.label,
    ];
    final boards = [
      for (final group in availableGroups)
        if (activeGroup.isEmpty || group.title == activeGroup)
          for (final scope in group.scopes)
            if (scope.onOpen != null) scope.label,
    ];
    final quickPrompts = <String>[];
    for (final board in allBoards) {
      final first = qianjiScopeSuggestions(board).firstOrNull;
      if (first != null && !quickPrompts.contains(first)) {
        quickPrompts.add(first);
      }
      if (quickPrompts.length >= 4) break;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 620 ? 3 : 2;
        const gap = 10.0;
        final cardWidth =
            ((constraints.maxWidth - 32 - gap * (columns - 1)) / columns)
                .floorToDouble();
        final openCurrentPage = _scopeActions[_scope];
        final Widget section = scoped && suggestions.isNotEmpty
            ? Column(
                key: ValueKey('scope-$_scope'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(child: _SectionLabel(text: '常用问题')),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _selectScope(qianjiAllScopes),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_back_rounded,
                                size: 13,
                                color: _c(_muted),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '全部板块',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: _c(_muted),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (openCurrentPage != null) ...[
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: openCurrentPage,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ImVisualTokens.accentSoftSurface(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.open_in_new_rounded,
                                  size: 12,
                                  color: _c(_purple),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '打开原页面',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: _c(_purple),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < suggestions.length; i++)
                        _Appear(
                          delay: i * 40,
                          child: QianjiSuggestionChip(
                            label: suggestions[i],
                            onTap: () => unawaited(_send(suggestions[i])),
                          ),
                        ),
                    ],
                  ),
                ],
              )
            : allBoards.isEmpty
            ? const SizedBox.shrink(key: ValueKey('no-boards'))
            : Column(
                key: const ValueKey('boards'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (quickPrompts.isNotEmpty) ...[
                    const _SectionLabel(text: '快捷一问 · 点击直接查询'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < quickPrompts.length; i++)
                          _Appear(
                            delay: 30 + i * 30,
                            child: QianjiSuggestionChip(
                              label: quickPrompts[i],
                              onTap: () => unawaited(_send(quickPrompts[i])),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  Row(
                    children: [
                      const Expanded(
                        child: _SectionLabel(text: '按板块筛选 · 点选查看常用问题'),
                      ),
                    ],
                  ),
                  if (availableGroups.length > 1) ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final tab in [
                            ('', '全部 (${allBoards.length})'),
                            for (final g in availableGroups)
                              (g.title, _shortGroupTabLabel(g.title)),
                          ]) ...[
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () =>
                                    setState(() => _welcomeGroup = tab.$1),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: activeGroup == tab.$1
                                        ? ImVisualTokens.accent(context)
                                        : ImVisualTokens.cardSurface(context),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: activeGroup == tab.$1
                                          ? Colors.transparent
                                          : ImVisualTokens.hairlineBorder(
                                              context,
                                            ),
                                      width: 0.75,
                                    ),
                                  ),
                                  child: Text(
                                    tab.$2,
                                    style: DunesTypography.sans(
                                      fontSize: 11.5,
                                      fontWeight: activeGroup == tab.$1
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: activeGroup == tab.$1
                                          ? Colors.white
                                          : _c(_muted),
                                      context: context,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var i = 0; i < boards.length; i++)
                        _Appear(
                          delay: 60 + i * 30,
                          child: SizedBox(
                            width: cardWidth,
                            child: _BoardTile(
                              label: boards[i],
                              hint:
                                  qianjiScopeSuggestions(
                                    boards[i],
                                  ).firstOrNull ??
                                  '直接提问',
                              onTap: () => _selectScope(boards[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
        final dark = ImVisualTokens.isDark(context);
        final accent = ImVisualTokens.accent(context);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          children: [
            _Appear(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: dark ? 0.22 : 0.14),
                      blurRadius: 28,
                      spreadRadius: -6,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: dark
                              ? [
                                  const Color(0xD92B2440),
                                  const Color(0xCC1E1C2A),
                                ]
                              : [
                                  const Color(0xF5FFFFFF),
                                  const Color(0xEBEDE6FA),
                                ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.white.withValues(alpha: 0.90),
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          const _HeroAmbientMark(size: 58),
                          const SizedBox(height: 14),
                          Text(
                            name.isEmpty ? '你好，想查点什么？' : '$name，你好',
                            textAlign: TextAlign.center,
                            style: DunesTypography.sans(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.35,
                              color: _c(_ink),
                              context: context,
                            ),
                          ),
                          const SizedBox(height: 6),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: Text(
                              scoped
                                  ? '已限定在「$_scope」范围，直接提问即可'
                                  : '直接说出想查的内容，会自动识别板块、人员、部门和月份',
                              key: ValueKey(scoped ? _scope : ''),
                              textAlign: TextAlign.center,
                              style: DunesTypography.sans(
                                fontSize: 12.5,
                                height: 1.5,
                                color: _c(_muted),
                                context: context,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: const [
                              _HeroFeatureBadge(
                                icon: Icons.bolt_rounded,
                                label: '实时取数',
                              ),
                              _HeroFeatureBadge(
                                icon: Icons.verified_user_outlined,
                                label: '权限隔离',
                              ),
                              _HeroFeatureBadge(
                                icon: Icons.table_view_rounded,
                                label: '支持导出',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.04),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                );
              },
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: section,
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                '只读查询 · 结果按你当前的数据权限实时计算',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: _c(_muted),
                  context: context,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildComposerArea() {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // 用底栏实际视觉高度（56 + 安全区）而非包含上方留白的 96px 堆叠高度，
    // 让输入框自然贴合在 APP 底部毛玻璃金刚位上方 12px 处，不再高悬。
    final navVisual = keyboard > 0
        ? 0.0
        : dunesAppBottomNavVisualExtent(context);
    final recordingExtra = keyboard > 0
        ? 0.0
        : MeetingRecordingChromeInset.of(context);
    final bottom = keyboard > 0
        ? keyboard + 8
        : navVisual > 0
        ? navVisual + recordingExtra + 12
        : MediaQuery.paddingOf(context).bottom + 12;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isWide = MediaQuery.sizeOf(context).width > 820;
    return AnimatedPadding(
      key: _composerKey,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(
        isWide ? 24 : 14,
        4,
        isWide ? 24 : 14,
        bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWide ? 800 : double.infinity),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: _error == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ErrorBanner(
                          message: _error!,
                          onDismiss: () => setState(() => _error = null),
                        ),
                      ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: _slashMenuOpen
                    ? _buildSlashScopeBar()
                    : const SizedBox(width: double.infinity),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: _quotedSource != null
                    ? _buildQuotedSourceBar(_quotedSource!)
                    : const SizedBox(width: double.infinity),
              ),
              _ComposerGlowShell(
                busy: _busy,
                focused: _composerFocused,
                child: _buildComposer(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuotedSourceBar(_QuotedSource src) {
    final accent = ImVisualTokens.accent(context);
    final ink = _c(_ink);
    final muted = _c(_muted);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
        decoration: BoxDecoration(
          color: ImVisualTokens.accentSoftSurface(context),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: accent.withValues(alpha: 0.28),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(
              src.isKB ? Icons.menu_book_rounded : Icons.format_quote_rounded,
              size: 14,
              color: accent,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '引用追问：',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                    TextSpan(
                      text: '《${src.title}》',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: ink,
                      ),
                    ),
                    if (src.meta.isNotEmpty)
                      TextSpan(
                        text: '（${src.meta}）',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: '取消引用',
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => setState(() => _quotedSource = null),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded, size: 15, color: muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlashScopeBar() {
    final q = _slashQuery.toLowerCase();
    final options = <String>[
      qianjiAllScopes,
      for (final group in widget.scopeGroups)
        for (final scope in group.scopes)
          if (scope.onOpen != null) scope.label,
    ].where((label) => q.isEmpty || label.toLowerCase().contains(q)).toList();
    if (options.isEmpty) return const SizedBox(width: double.infinity);
    final accent = ImVisualTokens.accent(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accent.withValues(alpha: 0.25),
            width: 0.8,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bolt_rounded, size: 13, color: accent),
                const SizedBox(width: 4),
                Text(
                  '快捷切换范围',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _c(_muted),
                    context: context,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < options.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _ScopeOption(
                      label: options[i],
                      selected: _scope == options[i],
                      onTap: () {
                        _controller.clear();
                        setState(() {
                          _slashMenuOpen = false;
                          _slashQuery = '';
                        });
                        _selectScope(options[i]);
                        _focusNode.requestFocus();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _insertComposerNewline() {
    final value = _controller.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final next = value.text.replaceRange(start, end, '\n');
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + 1),
    );
  }

  Widget _buildComposer() {
    final scoped = _scope != qianjiAllScopes;
    final focused = _composerFocused;
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: focused
                ? accent.withValues(alpha: dark ? 0.24 : 0.16)
                : const Color(0xFF331E54).withValues(alpha: dark ? 0.30 : 0.08),
            blurRadius: focused ? 22 : 18,
            spreadRadius: -3,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: AnimatedContainer(
            duration: ImVisualTokens.fastAnim,
            curve: ImVisualTokens.iosCurve,
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            decoration: BoxDecoration(
              color: ImVisualTokens.cardSurface(
                context,
              ).withValues(alpha: dark ? 0.86 : 0.92),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: focused
                    ? accent.withValues(alpha: 0.56)
                    : ImVisualTokens.hairlineBorder(context),
                width: focused ? 1.1 : 0.75,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 2, 0),
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        shift: true,
                      ): _insertComposerNewline,
                      const SingleActivator(
                        LogicalKeyboardKey.numpadEnter,
                        shift: true,
                      ): _insertComposerNewline,
                      const SingleActivator(LogicalKeyboardKey.enter): () {
                        if (!_controller.value.composing.isCollapsed) return;
                        unawaited(_send());
                      },
                      const SingleActivator(
                        LogicalKeyboardKey.numpadEnter,
                      ): () {
                        if (!_controller.value.composing.isCollapsed) return;
                        unawaited(_send());
                      },
                    },
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      maxLength: 1000,
                      maxLines: 5,
                      minLines: 1,
                      textInputAction: TextInputAction.send,
                      onTapOutside: (_) => _focusNode.unfocus(),
                      onSubmitted: (_) => unawaited(_send()),
                      cursorColor: accent,
                      style: DunesTypography.sans(
                        fontSize: 14,
                        height: 1.45,
                        color: _c(_ink),
                        context: context,
                      ),
                      decoration: InputDecoration(
                        hintText: _busy
                            ? '正在查询，可先输入下一个问题…'
                            : scoped
                            ? '在「$_scope」中查询，输入 / 切换板块…'
                            : '问点什么，例如：张三的知识库有多少文档（输入 / 切换板块）',
                        hintStyle: DunesTypography.sans(
                          fontSize: 13.5,
                          color: _c(_faint),
                          context: context,
                        ),
                        counterText: '',
                        filled: false,
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _ScopeChip(
                      scope: _scope,
                      onTap: _openScopePicker,
                      onClear: scoped
                          ? () {
                              setState(() => _scope = qianjiAllScopes);
                              unawaited(_persistSession());
                            }
                          : null,
                    ),
                    const Spacer(),
                    if (isDesktopCommOnly)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          'Enter 发送 · Shift+Enter 换行',
                          style: TextStyle(fontSize: 10.5, color: _c(_faint)),
                        ),
                      ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        final hasText = value.text.trim().isNotEmpty;
                        return _SendButton(
                          busy: _busy,
                          active: hasText,
                          onTap: _busy ? null : () => unawaited(_send()),
                          onStop: _busy ? _stopGenerating : null,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openScopePicker() async {
    final picked = await showQianjiScopePicker(
      context: context,
      groups: widget.scopeGroups,
      selected: _scope,
    );
    if (picked != null && mounted) _selectScope(picked);
  }

  String _historyTitle(Map item) {
    final title = '${item['title'] ?? ''}'.trim();
    return title.isEmpty ? '对话 ${item['id']}' : title;
  }

  static int? _daysAgo(DateTime? time) {
    if (time == null) return null;
    final now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(time.year, time.month, time.day)).inDays;
  }

  static String _historyBucket(DateTime? time) {
    final days = _daysAgo(time);
    if (days == null) return '更早';
    if (days <= 0) return '今天';
    if (days == 1) return '昨天';
    if (days < 7) return '近 7 天';
    return '更早';
  }

  static String _historyTime(DateTime? time) {
    if (time == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    final days = _daysAgo(time)!;
    if (days <= 1) return '${two(time.hour)}:${two(time.minute)}';
    if (time.year == DateTime.now().year) return '${time.month}月${time.day}日';
    return '${time.year}-${two(time.month)}-${two(time.day)}';
  }

  List<Widget> _buildHistoryList() {
    final q = _historyQuery.trim().toLowerCase();
    final widgets = <Widget>[];
    String? bucket;
    for (final raw in _history) {
      if (raw is! Map) continue;
      final title = _historyTitle(raw);
      if (q.isNotEmpty && !title.toLowerCase().contains(q)) continue;
      final id = (raw['id'] as num).toInt();
      final time = DateTime.tryParse('${raw['updatedAt']}')?.toLocal();
      final current = _historyBucket(time);
      if (current != bucket) {
        bucket = current;
        widgets.add(
          Padding(
            padding: EdgeInsets.fromLTRB(8, widgets.isEmpty ? 2 : 10, 8, 4),
            child: Text(
              current,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                letterSpacing: 0.3,
                fontWeight: FontWeight.w500,
                color: _c(_faint),
              ),
            ),
          ),
        );
      }
      widgets.add(
        _HistoryTile(
          title: title,
          time: _historyTime(time),
          selected: _chatId == id,
          onTap: () => _openChat(id),
          onDelete: _busy ? null : () => unawaited(_deleteChat(id)),
        ),
      );
    }
    if (widgets.isEmpty && q.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Text(
            '未找到匹配的对话',
            style: TextStyle(fontSize: 12, color: _c(_muted)),
          ),
        ),
      );
    }
    return widgets;
  }

  IconData _groupIcon(String title) => switch (title) {
    '业务看板' => Icons.monitor_heart_outlined,
    '工作概览' => Icons.groups_outlined,
    '业务查阅' => Icons.manage_search_rounded,
    _ => Icons.folder_open_outlined,
  };

  Widget _buildSidebar() {
    final muted = _c(_muted);
    final faint = _c(_faint);
    final accent = ImVisualTokens.accent(context);
    final accentSoft = ImVisualTokens.accentSoftSurface(context);
    final hairline = _c(_line, border: true);
    final showSearchBox =
        _history.isNotEmpty &&
        (_historySearchOpen ||
            _historyQuery.isNotEmpty ||
            _history.length >= 5);

    Widget scopeTile(
      String label,
      VoidCallback? action, {
      double indent = 0,
      double height = 34,
      bool showJump = true,
      String? badge,
    }) => _SideTile(
      label: label,
      icon: qianjiScopeIcons[label] ?? Icons.circle_outlined,
      selected: _scope == label,
      onTap: action == null ? null : () => _selectScope(label),
      onOpenPage: showJump && action != null
          ? () {
              if (!_wide) setState(() => _setSidebar(false));
              action();
            }
          : null,
      indent: indent,
      height: height,
      badge: badge,
    );

    return Material(
      color: _c(_soft, surface: true),
      child: SafeArea(
        right: false,
        child: ListView(
          controller: _sidebarScroll,
          padding: EdgeInsets.fromLTRB(
            12,
            14,
            12,
            dunesAppBottomNavContentPadding(context, fallback: 20),
          ),
          children: [
            // 顶部品牌与收起栏
            SizedBox(
              height: 36,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const QianjiTaoMark(size: 26),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            '业务查询',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 15.5,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              color: _c(_ink),
                              context: context,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '饕',
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: '收起侧边栏',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _setSidebar(false)),
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: Icon(
                          Icons.keyboard_double_arrow_left_rounded,
                          size: 18,
                          color: muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _NewChatButton(enabled: !_busy, onTap: _newChat),
            const SizedBox(height: 18),
            // 历史对话标题栏
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SizedBox(
                height: 28,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          setState(() => _historyExpanded = !_historyExpanded);
                          unawaited(_persistSession());
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '历史对话',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                  color: muted,
                                ),
                              ),
                              if (_history.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ImVisualTokens.cardSurface(context),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: hairline,
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Text(
                                    '${_history.length}${_historyHasMore ? '+' : ''}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_history.isNotEmpty && _history.length < 5)
                      TapRegion(
                        groupId: 'qianji_history_search',
                        child: Tooltip(
                          message: showSearchBox ? '收起搜索' : '搜索历史对话',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () {
                              setState(() {
                                _historySearchOpen = !_historySearchOpen;
                                if (!_historySearchOpen) {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  _historySearchController.clear();
                                  _historyQuery = '';
                                } else {
                                  _historyExpanded = true;
                                }
                              });
                            },
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: Icon(
                                Icons.search_rounded,
                                size: 15,
                                color: showSearchBox ? accent : muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_history.isNotEmpty) ...[
                      const SizedBox(width: 2),
                      Tooltip(
                        message: '清空全部历史对话',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: _busy || _historyLoading
                              ? null
                              : () => unawaited(_deleteAllChats()),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Text(
                              '清空',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _busy || _historyLoading ? faint : muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: () {
                        setState(() => _historyExpanded = !_historyExpanded);
                        unawaited(_persistSession());
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: AnimatedRotation(
                          turns: _historyExpanded ? 0 : -0.5,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            Icons.expand_less_rounded,
                            size: 16,
                            color: muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_historyExpanded) ...[
              const SizedBox(height: 6),
              if (_history.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                  child: Text(
                    _historyLoading ? '加载中…' : '暂无历史对话',
                    style: TextStyle(fontSize: 12, color: faint),
                  ),
                )
              else ...[
                if (showSearchBox)
                  TapRegion(
                    groupId: 'qianji_history_search',
                    onTapOutside: (_) {
                      if (_historySearchFocus.hasFocus) {
                        _historySearchFocus.unfocus();
                      }
                      if (_historySearchOpen && _historyQuery.trim().isEmpty) {
                        setState(() => _historySearchOpen = false);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        height: 32,
                        decoration: BoxDecoration(
                          color: ImVisualTokens.cardSurface(context),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: hairline, width: 0.8),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, size: 14, color: faint),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: _historySearchController,
                                focusNode: _historySearchFocus,
                                onChanged: (v) =>
                                    setState(() => _historyQuery = v),
                                style: TextStyle(fontSize: 12, color: _c(_ink)),
                                decoration: InputDecoration(
                                  hintText: '搜索历史对话…',
                                  hintStyle: TextStyle(
                                    fontSize: 11.5,
                                    color: faint,
                                  ),
                                  isDense: true,
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                            if (_historyQuery.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _historySearchController.clear();
                                  setState(() => _historyQuery = '');
                                },
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ..._buildHistoryList(),
                if (_historyHasMore && _historyQuery.trim().isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: _historyLoading
                            ? null
                            : () => _loadHistory(more: true),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Text(
                            _historyLoading ? '加载中…' : '查看更多对话',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.8, color: hairline),
            const SizedBox(height: 14),
            // 限定查询范围标题栏
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Text(
                    '限定查询范围',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: muted,
                    ),
                  ),
                  const Spacer(),
                  if (_scope != qianjiAllScopes)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _selectScope(qianjiAllScopes),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '重置',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            scopeTile(
              qianjiAllScopes,
              () {},
              showJump: false,
              height: 36,
              badge: '智能',
            ),
            const SizedBox(height: 4),
            for (final group in widget.scopeGroups)
              _ScopeGroupSection(
                title: group.title,
                icon: _groupIcon(group.title),
                count: group.scopes.length,
                expanded: _groupExpanded[group.title] ?? false,
                hasActiveChild: group.scopes.any((s) => s.label == _scope),
                onToggle: () {
                  final next = !(_groupExpanded[group.title] ?? false);
                  setState(() => _groupExpanded[group.title] = next);
                  unawaited(_persistSession());
                },
                children: [
                  for (final scope in group.scopes)
                    scopeTile(
                      scope.label,
                      scope.onOpen,
                      indent: 0,
                      height: 32,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// 查询范围选择：APP 底部卡片，PC 居中卡片。
Future<String?> showQianjiScopePicker({
  required BuildContext context,
  required List<QianjiChatScopeGroup> groups,
  required String selected,
}) {
  Widget panel(BuildContext ctx, {required bool sheet}) {
    Color c(Color light, {bool surface = false}) => DunesColors.resolve(
      ctx,
      light,
      role: surface ? DunesColorRole.surface : DunesColorRole.foreground,
    );
    Widget option(String label, bool enabled) => _ScopeOption(
      label: label,
      selected: selected == label,
      onTap: enabled ? () => Navigator.of(ctx).pop(label) : null,
    );
    return Material(
      color: ImVisualTokens.groupedBackground(ctx),
      borderRadius: sheet
          ? const BorderRadius.vertical(top: Radius.circular(24))
          : BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, sheet ? 12 : 18, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sheet)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: c(const Color(0xFFE8E0F0), surface: true),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              Text(
                '选择查询范围',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c(_ink),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '默认智能识别；问题里写明板块、人员或部门时会自动匹配',
                style: TextStyle(fontSize: 11.5, color: c(_muted)),
              ),
              const SizedBox(height: 14),
              option(qianjiAllScopes, true),
              for (final group in groups)
                if (group.scopes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    group.title,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                      color: c(_muted),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final scope in group.scopes)
                        option(scope.label, scope.onOpen != null),
                    ],
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }

  if (isDesktopCommOnly) {
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: 0.28),
      pageBuilder: (ctx, _, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: panel(ctx, sheet: false),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(top: false, child: panel(ctx, sheet: true)),
  );
}

/// 饕品牌标识：与全 App 统一的品牌紫微渐变底座。
class QianjiTaoMark extends StatelessWidget {
  const QianjiTaoMark({super.key, this.size = 32, this.glow = false});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final mark = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: ImVisualTokens.primaryGradient(context),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.28),
          width: 0.7,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: glow ? 0.34 : 0.22),
            blurRadius: glow ? 24 : 8,
            spreadRadius: glow ? -2 : 0,
            offset: Offset(0, glow ? 8 : 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.auto_awesome_rounded,
        size: size * 0.52,
        color: Colors.white,
      ),
    );
    if (!glow) return mark;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ImVisualTokens.accentSoftSurface(context),
        border: Border.all(color: accent.withValues(alpha: 0.16), width: 0.8),
      ),
      child: mark,
    );
  }
}

class QianjiPillButton extends StatelessWidget {
  const QianjiPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accentText = ImVisualTokens.accentText(context);
    final accent = ImVisualTokens.accent(context);
    return ImTapScale(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.95,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: ImVisualTokens.accentSoftSurface(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: 0.24),
            width: 0.65,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: accentText),
            const SizedBox(width: 4.5),
            Text(
              label,
              style: DunesTypography.sans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: accentText,
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class QianjiSuggestionChip extends StatelessWidget {
  const QianjiSuggestionChip({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accentText = ImVisualTokens.accentText(context);
    final accent = ImVisualTokens.accent(context);
    return ImTapScale(
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.96,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: accent.withValues(alpha: 0.22),
            width: 0.75,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.north_east_rounded, size: 12.5, color: accent),
            const SizedBox(width: 4.5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accentText,
                  context: context,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: DunesTypography.sans(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: DunesColors.resolve(context, _muted),
        context: context,
      ),
    );
  }
}

class _HeroFeatureBadge extends StatelessWidget {
  const _HeroFeatureBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: ImVisualTokens.isDark(context)
            ? accent.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.22), width: 0.65),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: accent),
          const SizedBox(width: 4),
          Text(
            label,
            style: DunesTypography.sans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: accentText,
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardTile extends StatelessWidget {
  const _BoardTile({
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final String label;
  final String hint;
  final VoidCallback onTap;

  static List<Color> _tileGradient(String label) => switch (label) {
    '资金流向' => const [Color(0xFF2CB67D), Color(0xFF1D8C5E)],
    '月结' => const [Color(0xFF9071EB), Color(0xFF6B4BD0)],
    '资金借调' => const [Color(0xFFF39C38), Color(0xFFD6721A)],
    '差旅管理' => const [Color(0xFF2EA5C4), Color(0xFF1A7D9B)],
    '工作情况' => const [Color(0xFF8B6BE8), Color(0xFF6743D3)],
    '员工画像' => const [Color(0xFF9F77DF), Color(0xFF6E47AC)],
    '使用热力' => const [Color(0xFF6B5CE8), Color(0xFF4A3BC7)],
    '会议纪要' => const [Color(0xFFA84AC9), Color(0xFF7D25A0)],
    'IM会话' => const [Color(0xFF4E89EC), Color(0xFF2D63BE)],
    '知识库' => const [Color(0xFFDE8437), Color(0xFFB5611B)],
    '任务' => const [Color(0xFF2F9B88), Color(0xFF1F6F62)],
    '日报' => const [Color(0xFF3E8398), Color(0xFF275C6B)],
    '群响应' => const [Color(0xFF6275CE), Color(0xFF3E529E)],
    '提案时效' => const [Color(0xFFCC5F80), Color(0xFF9E3E5C)],
    _ => const [Color(0xFF896AE4), Color(0xFF6747C8)],
  };

  @override
  Widget build(BuildContext context) {
    final grad = _tileGradient(label);
    return ImTapScale(
      borderRadius: BorderRadius.circular(18),
      pressedScale: 0.96,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 12),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: ImVisualTokens.hairlineBorder(context),
            width: 0.75,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: grad,
                    ),
                    borderRadius: BorderRadius.circular(10.5),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                      width: 0.6,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: grad.last.withValues(alpha: 0.28),
                        blurRadius: 8,
                        spreadRadius: -2,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    qianjiScopeIcons[label] ?? Icons.apps_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, _ink),
                      context: context,
                    ),
                  ),
                ),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 14,
                    color: ImVisualTokens.accent(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                fontSize: 11.5,
                height: 1.35,
                color: DunesColors.resolve(context, _muted),
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuestionBubble extends StatefulWidget {
  const _QuestionBubble({
    required this.text,
    required this.maxWidth,
    required this.onCopy,
    this.onResend,
    this.failed = false,
  });

  final String text;
  final double maxWidth;
  final VoidCallback onCopy;
  final VoidCallback? onResend;
  final bool failed;

  @override
  State<_QuestionBubble> createState() => _QuestionBubbleState();
}

class _QuestionBubbleState extends State<_QuestionBubble> {
  bool _hovered = false;
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _handleCopy() {
    widget.onCopy();
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = ImVisualTokens.isDark(context);
    const radius = BorderRadius.only(
      topLeft: Radius.circular(18),
      topRight: Radius.circular(6),
      bottomLeft: Radius.circular(18),
      bottomRight: Radius.circular(18),
    );
    final muted = DunesColors.resolve(context, _muted);
    final faint = DunesColors.resolve(context, _faint);
    final showActions =
        !isDesktopCommOnly || _hovered || _copied || widget.failed;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [
                            Color(0xFF9071EB),
                            Color(0xFF7756D6),
                            Color(0xFF6343BF),
                          ]
                        : const [
                            Color(0xFF9172EC),
                            Color(0xFF7B5CD8),
                            Color(0xFF6848C6),
                          ],
                  ),
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 0.6,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: ImVisualTokens.purple.withValues(
                        alpha: dark ? 0.30 : 0.22,
                      ),
                      blurRadius: 16,
                      spreadRadius: -4,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                foregroundDecoration: widget.failed
                    ? BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.35),
                        borderRadius: radius,
                      )
                    : null,
                child: SelectionArea(
                  child: Text(
                    widget.text,
                    style: DunesTypography.sans(
                      fontSize: 14.5,
                      height: 1.5,
                      color: Colors.white,
                      context: context,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 160),
                opacity: showActions ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !showActions,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _UserBubbleAction(
                        label: _copied ? '已复制' : '复制',
                        color: _copied ? DunesColors.brandPurple : muted,
                        onTap: _handleCopy,
                      ),
                      const SizedBox(width: 12),
                      _UserBubbleAction(
                        label: '重发',
                        color: widget.onResend == null ? faint : muted,
                        onTap: widget.onResend,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserBubbleAction extends StatelessWidget {
  const _UserBubbleAction({
    required this.label,
    required this.color,
    this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Text(
          label,
          style: TextStyle(fontSize: 12, height: 1.2, color: color),
        ),
      ),
    );
  }
}

final _metricPattern = RegExp(
  r'\d[\d,]*(?:\.\d+)?\s*(?:万元|元|份文档|份|个会话|个账号|个提案|个|条|人|笔|次|小时|%)',
);

class _ReplyCard extends StatefulWidget {
  const _ReplyCard({
    required this.scope,
    required this.reply,
    required this.maxWidth,
    required this.onCopy,
    required this.onOpenPage,
    required this.onOpenMeeting,
    required this.data,
    required this.onExport,
    required this.followUps,
    required this.onFollowUp,
    this.onQuoteSource,
    this.onOpenKbDoc,
    this.exporting = false,
    this.reveal = false,
    this.onRevealed,
    this.onFeedback,
  });

  final String scope;
  final String reply;

  /// 「有用 / 答错了」反馈；为空时不显示。
  final void Function(bool helpful, {String comment})? onFeedback;

  final double maxWidth;
  final VoidCallback onCopy;
  final VoidCallback? onOpenPage;
  final ValueChanged<int>? onOpenMeeting;
  final dynamic data;
  final VoidCallback? onExport;
  final bool exporting;
  final List<String> followUps;
  final ValueChanged<String> onFollowUp;
  final ValueChanged<_QuotedSource>? onQuoteSource;
  final ValueChanged<Map>? onOpenKbDoc;

  /// 新回复逐字展开；历史回复直接完整显示。
  final bool reveal;
  final VoidCallback? onRevealed;

  @override
  State<_ReplyCard> createState() => _ReplyCardState();
}

class _ReplyCardState extends State<_ReplyCard>
    with SingleTickerProviderStateMixin {
  late String _headline;
  late List<String> _bullets;
  AnimationController? _anim;
  double _headShare = 1;
  bool _basisOpen = false;
  bool _copied = false;
  Timer? _copiedTimer;
  bool? _feedback;
  bool _feedbackReasonOpen = false;
  String? _feedbackReasonSent;
  final Map<int, TapGestureRecognizer> _meetingRecognizers = {};

  int? _meetingId(Object? value) {
    final id = value is num ? value.toInt() : int.tryParse('$value');
    return id != null && id > 0 ? id : null;
  }

  List<Map> _meetingSources() {
    final data = widget.data;
    if (data is! Map || data['meetingSources'] is! List) return const [];
    return (data['meetingSources'] as List)
        .whereType<Map>()
        .where((source) => _meetingId(source['meetingId']) != null)
        .toList();
  }

  List<Map> _kbSources() {
    final data = widget.data;
    if (data is! Map || data['kbSources'] is! List) return const [];
    return (data['kbSources'] as List)
        .whereType<Map>()
        .where((source) => '${source['title'] ?? ''}'.trim().isNotEmpty)
        .toList();
  }

  Map<String, int> _uniqueMeetingTitles(List<Map> sources) {
    final titles = <String, int>{};
    final ambiguous = <String>{};
    for (final source in sources) {
      final title = '${source['title'] ?? ''}'.trim();
      final id = _meetingId(source['meetingId']);
      if (title.isEmpty || id == null) continue;
      if (titles.containsKey(title) && titles[title] != id) {
        ambiguous.add(title);
      }
      titles[title] = id;
    }
    for (final title in ambiguous) {
      titles.remove(title);
    }
    return titles;
  }

  TapGestureRecognizer _meetingRecognizer(int id) =>
      _meetingRecognizers.putIfAbsent(
        id,
        () =>
            TapGestureRecognizer()
              ..onTap = () => widget.onOpenMeeting?.call(id),
      );

  VoidCallback? _meetingBulletTap(String text, Map<String, int> titles) {
    final id = titles[text.split(' · ').first];
    return id == null ? null : () => widget.onOpenMeeting?.call(id);
  }

  /// 通用查询的口径（数据、时间、筛选、计算……），折叠显示。
  List<String> _basis() {
    final data = widget.data;
    if (data is Map && data['basis'] is List) {
      return [for (final line in data['basis'] as List) '$line'];
    }
    return const [];
  }

  /// 按月趋势的折线图配置：{type, x, series, group?}。
  Map? _chart() {
    final data = widget.data;
    if (data is Map && data['chart'] is Map) return data['chart'] as Map;
    return null;
  }

  void _handleCopy() {
    widget.onCopy();
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  void _giveFeedback(bool helpful) {
    if (_feedback != null || widget.onFeedback == null) return;
    setState(() {
      _feedback = helpful;
      _feedbackReasonOpen = !helpful;
    });
    widget.onFeedback!(helpful);
  }

  void _giveFeedbackReason(String reason) {
    if (_feedbackReasonSent != null || widget.onFeedback == null) return;
    setState(() {
      _feedbackReasonSent = reason;
      _feedbackReasonOpen = false;
    });
    widget.onFeedback!(false, comment: reason);
  }

  @override
  void initState() {
    super.initState();
    _parse();
    if (widget.reveal) {
      final headMs = (_headline.length * 16).clamp(260, 900);
      final bulletMs = (_bullets.length * 70).clamp(0, 1200);
      final totalMs = headMs + bulletMs + 220;
      _headShare = headMs / totalMs;
      _anim = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: totalMs),
      );
      unawaited(
        _anim!.forward().whenComplete(() {
          if (mounted) widget.onRevealed?.call();
        }),
      );
    }
  }

  @override
  void didUpdateWidget(covariant _ReplyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reply != widget.reply) _parse();
  }

  Widget _buildFormattedHeadline(
    BuildContext context, {
    required String headline,
    required TextStyle baseStyle,
    required Color accent,
    required Color muted,
    required Color ink,
    required Color tintSurface,
    required Color borderColor,
    required int visibleChars,
    required Map<String, int> meetingTitles,
  }) {
    final normalized = headline
        .replaceAll(
          '部分资料暂时未能完成查询，上述结论仅覆盖已取得的证据。 部分资料未完成查询或分析。',
          '部分资料暂时未能完成查询，上述结论仅覆盖已取得的证据。',
        )
        .replaceAll(
          RegExp(r'(?<!\n)\s*部分资料未完成查询或分析。'),
          '\n部分资料暂时未能完成查询，上述结论仅覆盖已取得的证据。',
        );
    final rawLines = normalized.split('\n');
    final isEvidenceLayout = rawLines.any((l) {
      final t = l.trim();
      return t.startsWith('依据：') ||
          t.startsWith('原文（') ||
          t.startsWith('原文：') ||
          t.startsWith('原文:') ||
          t.startsWith('同一文档摘录：') ||
          t.startsWith('同一文档摘录:');
    });
    if (!isEvidenceLayout) {
      return Text.rich(
        _highlight(normalized, baseStyle, accent, visibleChars, meetingTitles),
      );
    }

    final items = <Widget>[];
    var remaining = visibleChars;
    final quoteOrphanRe = RegExp(r'^[^【\n]{0,12}】\s*');
    final quoteHeaderRe = RegExp(r'^原文（([^）]+)）[：:]\s*(.*)$');
    final mdHeadingRe = RegExp(r'(?:^|\s)#{1,6}\s+');

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i].trim();
      if (line.isEmpty) continue;
      final lineVisible = remaining.clamp(0, line.length);
      remaining = (remaining - line.length).clamp(0, 1 << 20);
      if (lineVisible <= 0 &&
          widget.reveal &&
          _anim != null &&
          !_anim!.isCompleted) {
        continue;
      }

      final isBasis = line.startsWith('依据：') || line.startsWith('依据:');
      final isQuote =
          line.startsWith('原文（') ||
          line.startsWith('原文：') ||
          line.startsWith('原文:');
      final isDocExcerpt =
          line.startsWith('同一文档摘录：') || line.startsWith('同一文档摘录:');
      final conclusionMatch = RegExp(
        r'^([^\n：:]{2,16}(?:结论原文|原文摘录|内容摘录|会议结论))[：:]\s*(.+)$',
      ).firstMatch(line);
      final isNotice =
          line.startsWith('对其余问题') ||
          line.startsWith('部分资料') ||
          line.startsWith('注：');

      if (isDocExcerpt) {
        final body = line
            .replaceFirst(RegExp(r'^同一文档摘录[：:]\s*'), '')
            .replaceAll(mdHeadingRe, ' ')
            .replaceAll('**', '')
            .trim();
        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: _CollapsibleExcerptCard(
              rawBody: body,
              accent: accent,
              muted: muted,
              ink: ink,
              borderColor: borderColor,
            ),
          ),
        );
      } else if (conclusionMatch != null) {
        final cardTitle = conclusionMatch.group(1)!.trim();
        final body = conclusionMatch
            .group(2)!
            .replaceAll(mdHeadingRe, ' ')
            .replaceAll('**', '')
            .trim();
        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: _CollapsibleExcerptCard(
              rawBody: body,
              defaultTitle: cardTitle,
              initialVisiblePoints: 4,
              accent: accent,
              muted: muted,
              ink: ink,
              borderColor: borderColor,
            ),
          ),
        );
      } else if (isBasis) {
        final sourceText = line.replaceFirst(RegExp(r'^依据[：:]\s*'), '').trim();
        // 如果下一行紧跟着同一来源的原文卡片，合并到卡片标题中，避免连续两行重复显示同一个标题。
        String? nextQuoteSource;
        for (var j = i + 1; j < rawLines.length; j++) {
          final nextLine = rawLines[j].trim();
          if (nextLine.isEmpty) continue;
          final nextMatch = quoteHeaderRe.firstMatch(nextLine);
          if (nextMatch != null) {
            nextQuoteSource = nextMatch.group(1)?.trim();
          }
          break;
        }
        if (nextQuoteSource != null && nextQuoteSource == sourceText) {
          continue;
        }
        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 5, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.description_outlined,
                    size: 13,
                    color: muted,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text.rich(
                    _highlight(
                      sourceText,
                      TextStyle(fontSize: 12, height: 1.5, color: muted),
                      accent,
                      sourceText.length,
                      meetingTitles,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (isQuote) {
        String quoteHeader = '原文摘录';
        String quoteBody = line;
        final m = quoteHeaderRe.firstMatch(line);
        if (m != null) {
          quoteHeader = m.group(1)?.trim() ?? '原文摘录';
          quoteBody = (m.group(2) ?? '').trim();
        } else {
          quoteBody = line.replaceFirst(RegExp(r'^原文[：:]\s*'), '').trim();
        }
        quoteBody = quoteBody
            .replaceFirst(quoteOrphanRe, '')
            .replaceAll(mdHeadingRe, ' ')
            .replaceAll('**', '')
            .trim();
        String? tableCaption;
        final capMatch = RegExp(r'^【([^】]+)】\s*(.*)$').firstMatch(quoteBody);
        if (capMatch != null) {
          tableCaption = capMatch.group(1)?.trim();
          quoteBody = (capMatch.group(2) ?? '').trim();
        }
        final isTableRows =
            (quoteBody.contains('｜') || quoteBody.contains(' | ')) &&
            (quoteBody.contains('；') || quoteBody.contains(';'));
        final tableRows = isTableRows
            ? [
                for (final r in quoteBody.split(RegExp(r'[；;]\s*')))
                  if (r.trim().isNotEmpty) r.trim(),
              ]
            : const <String>[];
        final headerDisplay = tableCaption != null && tableCaption.isNotEmpty
            ? '$quoteHeader · $tableCaption'
            : quoteHeader;

        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: ImVisualTokens.cardSurface(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor, width: 0.8),
              ),
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 3,
                      color: accent.withValues(alpha: 0.65),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(11, 9, 12, 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.format_quote_rounded,
                                  size: 13,
                                  color: accent.withValues(alpha: 0.85),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text.rich(
                                    _highlight(
                                      headerDisplay,
                                      TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                      accent,
                                      headerDisplay.length,
                                      meetingTitles,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (tableRows.length >= 2)
                              Builder(
                                builder: (_) {
                                  final splitRows = [
                                    for (final row in tableRows)
                                      [
                                        for (final cell in row.split(
                                          RegExp(r'\s*[｜|]\s*'),
                                        ))
                                          cell.trim(),
                                      ],
                                  ];
                                  final colCount = splitRows.first.length;
                                  final uniformGrid =
                                      colCount >= 2 &&
                                      colCount <= 4 &&
                                      splitRows.every(
                                        (r) => r.length == colCount,
                                      );
                                  if (uniformGrid) {
                                    return ClipRRect(
                                      borderRadius: BorderRadius.circular(7),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: borderColor.withValues(
                                              alpha: 0.7,
                                            ),
                                            width: 0.6,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            for (
                                              var r = 0;
                                              r < splitRows.length;
                                              r++
                                            )
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 6,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: r == 0
                                                      ? tintSurface
                                                      : (r.isEven
                                                            ? tintSurface
                                                                  .withValues(
                                                                    alpha: 0.45,
                                                                  )
                                                            : Colors
                                                                  .transparent),
                                                  border: r > 0
                                                      ? Border(
                                                          top: BorderSide(
                                                            color: borderColor
                                                                .withValues(
                                                                  alpha: 0.65,
                                                                ),
                                                            width: 0.6,
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    for (
                                                      var c = 0;
                                                      c < colCount;
                                                      c++
                                                    )
                                                      Expanded(
                                                        flex: c == 0 ? 3 : 4,
                                                        child: Padding(
                                                          padding:
                                                              EdgeInsets.only(
                                                                right:
                                                                    c <
                                                                        colCount -
                                                                            1
                                                                    ? 8
                                                                    : 0,
                                                              ),
                                                          child: Text(
                                                            splitRows[r][c],
                                                            style: TextStyle(
                                                              fontSize: r == 0
                                                                  ? 11.5
                                                                  : 12.5,
                                                              height: 1.4,
                                                              fontWeight: r == 0
                                                                  ? FontWeight
                                                                        .w600
                                                                  : FontWeight
                                                                        .w400,
                                                              color: r == 0
                                                                  ? muted
                                                                  : ink.withValues(
                                                                      alpha:
                                                                          0.9,
                                                                    ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (
                                        var r = 0;
                                        r < tableRows.length;
                                        r++
                                      ) ...[
                                        if (r > 0)
                                          Divider(
                                            height: 9,
                                            thickness: 0.6,
                                            color: borderColor.withValues(
                                              alpha: 0.75,
                                            ),
                                          ),
                                        Text(
                                          tableRows[r]
                                              .replaceAll(' | ', ' · ')
                                              .replaceAll('｜', ' · '),
                                          style: TextStyle(
                                            fontSize: r == 0 ? 11.5 : 12.5,
                                            height: 1.45,
                                            fontWeight: r == 0
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: r == 0
                                                ? muted
                                                : ink.withValues(alpha: 0.88),
                                          ),
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              )
                            else
                              Text(
                                quoteBody,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.58,
                                  color: ink.withValues(alpha: 0.86),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      } else if (isNotice) {
        items.add(
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: tintSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: muted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        items.add(
          Padding(
            padding: EdgeInsets.only(top: items.isEmpty ? 0 : 10, bottom: 2),
            child: Text.rich(
              _highlight(
                line,
                baseStyle.copyWith(
                  fontSize: 14,
                  height: 1.62,
                  fontWeight: FontWeight.w500,
                ),
                accent,
                lineVisible,
                meetingTitles,
              ),
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items,
    );
  }

  void _parse() {
    final lines = widget.reply.split('\n');
    _headline = _translateInlineEnums(
      _sanitizeHtmlMarkup(
        lines
            .where((line) => !line.trimLeft().startsWith('•'))
            .join('\n')
            .trim(),
      ),
    );
    _bullets = [
      for (final line in lines)
        if (line.trimLeft().startsWith('•'))
          _translateInlineEnums(line.trimLeft().substring(1).trim()),
    ];
  }

  List<Map<String, dynamic>> _dataRows() {
    if (widget.data is Map &&
        ((widget.data as Map).containsKey('meetingSources') ||
            (widget.data as Map).containsKey('kbSources'))) {
      return const [];
    }
    final found = <Map<String, dynamic>>[];
    void visit(dynamic value) {
      if (value is List) {
        for (final item in value) {
          if (item is Map && item.isNotEmpty) {
            found.add(Map<String, dynamic>.from(item));
          }
        }
      } else if (value is Map) {
        for (final entry in value.entries) {
          if (const {
            'rows',
            'content',
            'items',
            'details',
            'legs',
            'modules',
            'owners',
          }.contains('${entry.key}')) {
            visit(entry.value);
            if (found.isNotEmpty) return;
          }
        }
        if (found.isEmpty) {
          for (final item in value.values) {
            if (item is Map || item is List) visit(item);
            if (found.isNotEmpty) return;
          }
        }
      }
    }

    visit(widget.data);
    return found;
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _anim?.dispose();
    for (final recognizer in _meetingRecognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = _anim;
    if (anim == null) return _buildCard(context, 1);
    return AnimatedBuilder(
      animation: anim,
      builder: (context, _) => _buildCard(context, anim.value),
    );
  }

  Widget _buildCard(BuildContext context, double t) {
    Color c(Color light, {bool surface = false, bool border = false}) =>
        DunesColors.resolve(
          context,
          light,
          role: surface
              ? DunesColorRole.surface
              : border
              ? DunesColorRole.border
              : DunesColorRole.foreground,
        );
    final scope = widget.scope;
    final headline = _headline;
    final bullets = _bullets;
    final rows = _dataRows();
    final sources = _meetingSources();
    final kbSources = _kbSources();
    final meetingTitles = widget.onOpenMeeting == null
        ? <String, int>{}
        : _uniqueMeetingTitles(sources);
    final basis = _basis();
    final chart = _chart();
    final headProgress = _headShare <= 0
        ? 1.0
        : (t / _headShare).clamp(0.0, 1.0);
    final visibleChars = (headline.length * headProgress).ceil();
    final rest = 1 - _headShare;
    double bulletProgress(int i) {
      if (t >= 1) return 1;
      final step = rest / (bullets.length + 2);
      return ((t - _headShare - i * step) / (step * 2)).clamp(0.0, 1.0);
    }

    final tailProgress = t >= 1 ? 1.0 : ((t - 0.82) / 0.18).clamp(0.0, 1.0);
    final showScope = scope.isNotEmpty && scope != qianjiAllScopes;
    final baseStyle = TextStyle(fontSize: 14.5, height: 1.66, color: c(_ink));
    // 无框文档流排版：去掉厚重白盒外框，文本自然呼吸展开；结构化要点/表格/趋势图保留精致内嵌卡片。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const QianjiTaoMark(size: 22),
                    const SizedBox(width: 8),
                    Text(
                      '饕',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c(_ink),
                      ),
                    ),
                    if (showScope) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: DunesColors.brandPurple.withValues(
                            alpha: ImVisualTokens.isDark(context) ? 0.18 : 0.09,
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              qianjiScopeIcons[scope] ?? Icons.apps_rounded,
                              size: 11,
                              color: c(_purple),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              scope,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: c(_purple),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (headline.isNotEmpty)
                  SelectionArea(
                    child: _buildFormattedHeadline(
                      context,
                      headline: headline,
                      baseStyle: baseStyle,
                      accent: c(_purple),
                      muted: c(_muted),
                      ink: c(_ink),
                      tintSurface: c(_tint, surface: true),
                      borderColor: c(_line, border: true),
                      visibleChars: visibleChars,
                      meetingTitles: meetingTitles,
                    ),
                  ),
                if (bullets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SelectionArea(
                    child: Container(
                      decoration: BoxDecoration(
                        color: c(_tint, surface: true),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < bullets.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                indent: 12,
                                endIndent: 12,
                                color: c(_line, border: true),
                              ),
                            Opacity(
                              opacity: bulletProgress(i),
                              child: Transform.translate(
                                offset: Offset(0, 6 * (1 - bulletProgress(i))),
                                child: _BulletRow(
                                  text: bullets[i],
                                  onTap: _meetingBulletTap(
                                    bullets[i],
                                    meetingTitles,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                if (sources.isNotEmpty && widget.onOpenMeeting != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.library_books_outlined,
                        size: 13,
                        color: c(_muted),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '相关会议',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c(_muted),
                        ),
                      ),
                      Text(
                        ' · ${sources.length} 份',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: c(_muted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final source in sources)
                        _MeetingSourceChip(
                          title: '${source['title'] ?? '会议纪要'}',
                          date:
                              '${source['meetingDate'] ?? source['date'] ?? ''}'
                                  .trim(),
                          onTap: () => widget.onOpenMeeting!(
                            _meetingId(source['meetingId'])!,
                          ),
                          onQuote: widget.onQuoteSource == null
                              ? null
                              : () => widget.onQuoteSource!(
                                  _QuotedSource(
                                    title: '${source['title'] ?? '会议纪要'}',
                                    meta:
                                        '${source['meetingDate'] ?? source['date'] ?? ''}'
                                            .trim(),
                                    isKB: false,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ],
                if (kbSources.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.menu_book_outlined,
                        size: 13,
                        color: c(_muted),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '相关知识库文档',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c(_muted),
                        ),
                      ),
                      Text(
                        ' · ${kbSources.length} 份',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: c(_muted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final doc in kbSources)
                        _MeetingSourceChip(
                          title: '${doc['title'] ?? '知识库文档'}',
                          date: '${doc['recordedBy'] ?? ''}'.trim().isNotEmpty
                              ? '登记人：${doc['recordedBy']}'
                              : '知识库',
                          icon: Icons.menu_book_rounded,
                          onTap: widget.onOpenKbDoc != null
                              ? () => widget.onOpenKbDoc!(doc)
                              : widget.onOpenPage,
                          onQuote: widget.onQuoteSource == null
                              ? null
                              : () => widget.onQuoteSource!(
                                  _QuotedSource(
                                    title: '${doc['title'] ?? '知识库文档'}',
                                    meta: '${doc['recordedBy'] ?? ''}'
                                            .trim()
                                            .isNotEmpty
                                        ? '登记人：${doc['recordedBy']}'
                                        : '',
                                    isKB: true,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ],
                if (chart != null && rows.length >= 2) ...[
                  const SizedBox(height: 12),
                  Opacity(
                    opacity: tailProgress,
                    child: _TrendChart(
                      chart: chart,
                      rows: rows,
                      ink: c(_ink),
                      muted: c(_muted),
                      grid: c(_line, border: true),
                    ),
                  ),
                ],
                if (basis.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _basisOpen = !_basisOpen),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 13,
                            color: c(_muted),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '查询口径',
                            style: TextStyle(fontSize: 11.5, color: c(_muted)),
                          ),
                          Icon(
                            _basisOpen
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 15,
                            color: c(_muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_basisOpen)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
                      child: SelectableText(
                        basis.join('\n'),
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.55,
                          color: c(_muted),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Opacity(
                  opacity: tailProgress,
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _MiniAction(
                        icon: _copied
                            ? Icons.check_rounded
                            : Icons.copy_rounded,
                        label: _copied ? '已复制' : '复制',
                        highlight: _copied,
                        onTap: _handleCopy,
                      ),
                      if (widget.exporting)
                        _MiniAction(
                          icon: Icons.table_view_rounded,
                          label: '导出中…',
                          loading: true,
                          onTap: null,
                        )
                      else if (widget.onExport != null)
                        _MiniAction(
                          icon: Icons.table_view_rounded,
                          label: '生成 Excel',
                          onTap: widget.onExport!,
                        ),
                      if (widget.onOpenPage != null)
                        _MiniAction(
                          icon: Icons.open_in_new_rounded,
                          label: '打开原页面',
                          onTap: widget.onOpenPage!,
                        ),
                      if (widget.onFeedback != null && _feedback != false)
                        _MiniAction(
                          icon: _feedback == true
                              ? Icons.thumb_up_alt_rounded
                              : Icons.thumb_up_alt_outlined,
                          label: _feedback == true ? '已反馈' : '有用',
                          highlight: _feedback == true,
                          onTap: () => _giveFeedback(true),
                        ),
                      if (widget.onFeedback != null && _feedback != true)
                        _MiniAction(
                          icon: _feedback == false
                              ? Icons.thumb_down_alt_rounded
                              : Icons.thumb_down_alt_outlined,
                          label: _feedbackReasonSent != null
                              ? '已反馈 · $_feedbackReasonSent'
                              : _feedback == false
                              ? '已反馈'
                              : '答错了',
                          highlight: _feedback == false,
                          onTap: () => _giveFeedback(false),
                        ),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: _feedbackReasonOpen
                      ? Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '问题出在：',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c(_muted),
                                ),
                              ),
                              for (final reason in const [
                                '口径不对',
                                '数据不准',
                                '板块识别错',
                                '回答不完整',
                              ])
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _giveFeedbackReason(reason),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ImVisualTokens.accentSoftSurface(
                                        context,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: c(_purple).withValues(alpha: 0.25),
                                        width: 0.7,
                                      ),
                                    ),
                                    child: Text(
                                      reason,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: c(_purple),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: widget.followUps.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: IgnorePointer(
                    ignoring: tailProgress < 1,
                    child: Opacity(
                      opacity: tailProgress,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < widget.followUps.length; i++)
                            _Appear(
                              delay: i * 50,
                              child: QianjiSuggestionChip(
                                label: widget.followUps[i],
                                onTap: () =>
                                    widget.onFollowUp(widget.followUps[i]),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// 未展开的字符用透明色占位，保证逐字展开时卡片高度不跳动。
  TextSpan _highlight(
    String text,
    TextStyle base,
    Color accent,
    int visible,
    Map<String, int> meetings,
  ) {
    final spans = <TextSpan>[];
    void add(String part, int offset, {required bool metric, int? meetingId}) {
      final style = meetingId != null
          ? TextStyle(
              color: accent,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
            )
          : metric
          ? TextStyle(color: accent, fontWeight: FontWeight.w700)
          : null;
      final shown = (visible - offset).clamp(0, part.length);
      if (shown > 0) {
        spans.add(
          TextSpan(
            text: part.substring(0, shown),
            style: style,
            recognizer: meetingId != null && shown == part.length
                ? _meetingRecognizer(meetingId)
                : null,
          ),
        );
      }
      if (shown < part.length) {
        spans.add(
          TextSpan(
            text: part.substring(shown),
            style: (style ?? const TextStyle()).copyWith(
              color: Colors.transparent,
            ),
          ),
        );
      }
    }

    var start = 0;
    final terms = meetings.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final pattern = terms.isEmpty
        ? _metricPattern
        : RegExp(
            '${terms.map((t) => '《${RegExp.escape(t)}》').join('|')}|${_metricPattern.pattern}',
          );
    for (final match in pattern.allMatches(text)) {
      if (match.start > start) {
        add(text.substring(start, match.start), start, metric: false);
      }
      final part = match.group(0)!;
      final id = part.startsWith('《') && part.endsWith('》')
          ? meetings[part.substring(1, part.length - 1)]
          : null;
      add(part, match.start, metric: id == null, meetingId: id);
      start = match.end;
    }
    if (start < text.length) {
      add(text.substring(start), start, metric: false);
    }
    return TextSpan(style: base, children: spans);
  }
}

final _htmlCaptionRe = RegExp(
  r'<caption[^>]*>(.*?)</caption>',
  caseSensitive: false,
  dotAll: true,
);
final _htmlCellSepRe = RegExp(
  r'</t[dh]>\s*<t[dh][^>]*>',
  caseSensitive: false,
  dotAll: true,
);
final _htmlRowSepRe = RegExp(
  r'</tr>\s*<tr[^>]*>',
  caseSensitive: false,
  dotAll: true,
);
final _htmlBreakRe = RegExp(
  r'<br\s*/?>|</p>\s*<p[^>]*>|</div>\s*<div[^>]*>',
  caseSensitive: false,
  dotAll: true,
);
final _htmlKnownTagRe = RegExp(
  r'</?(?:table|thead|tbody|tfoot|tr|td|th|caption|p|div|span|br|ul|ol|li|b|strong|i|em|h[1-6]|section|article|blockquote|code|pre)\b[^>]*>',
  caseSensitive: false,
  dotAll: true,
);

/// 将历史或知识库表格切片中残留的 HTML（如 `<table><tr><td><caption>`）转为可读纯文本。
String _sanitizeHtmlMarkup(String raw) {
  if (!raw.contains('<') || !raw.contains('>')) return raw;
  var s = raw.replaceAllMapped(_htmlCaptionRe, (m) {
    var cap = (m.group(1) ?? '').replaceAll(_htmlKnownTagRe, '').trim();
    cap = cap
        .replaceFirst(RegExp(r'^table\s+location:\s*', caseSensitive: false), '')
        .trim();
    final gt = cap.lastIndexOf('>');
    if (gt >= 0) {
      final tail = cap.substring(gt + 1).trim();
      if (tail.isNotEmpty) cap = tail;
    }
    return cap.isEmpty ? '' : '【$cap】';
  });
  s = s
      .replaceAll(_htmlCellSepRe, '｜')
      .replaceAll(_htmlRowSepRe, '；')
      .replaceAll(_htmlBreakRe, '；')
      .replaceAll(_htmlKnownTagRe, '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'；\s*；+'), '；')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  return s;
}

const _inlineEnumZh = <String, String>{
  'GENERATED': '已生成',
  'GENERATING': '生成中',
  'TRANSCRIBING': '转写中',
  'PROCESSING': '处理中',
  'RECORDING': '录制中',
  'UPLOADED': '已上传',
  'PUBLISHED': '已发布',
  'ARCHIVED': '已归档',
  'DRAFT': '草稿',
  'SUBMITTED': '已提交',
  'APPROVED': '已通过',
  'REJECTED': '已驳回',
  'PENDING_APPROVAL': '待审批',
  'PENDING_REVIEW': '待审核',
  'IN_REVIEW': '审核中',
  'REVIEWING': '审核中',
  'PENDING_ASSIGNMENT': '待接收',
  'PENDING': '待处理',
  'TODO': '待办',
  'NOT_STARTED': '待办',
  'IN_PROGRESS': '进行中',
  'COMPLETED': '已完成',
  'FINISHED': '已完成',
  'OVERDUE': '已逾期',
  'CANCELLED': '已取消',
  'CANCELED': '已取消',
  'WITHDRAWN': '已撤回',
  'REVOKED': '已撤回',
  'CLOSED': '已关闭',
  'PAUSED': '已暂停',
  'SUSPENDED': '已暂停',
  'EXPIRED': '已过期',
  'FAILED': '失败',
  'REPLIED': '已回复',
  'UNREPLIED': '未回复',
  'SETTLED': '已结清',
  'UNSETTLED': '未结清',
  'PARTIAL_PAID': '部分结清',
  'PARTIALLY_PAID': '部分结清',
  'RECEIVABLE': '应收',
  'PAYABLE': '应付',
  'INFLOW': '流入',
  'OUTFLOW': '流出',
  'URGENT': '紧急',
};

final _inlineEnumRe = RegExp(
  r'\b(' + _inlineEnumZh.keys.join('|') + r')\b',
);

/// 将回复正文/历史记录里残留的大写英文状态枚举（如 `GENERATED`、`IN_PROGRESS`）转为中文。
String _translateInlineEnums(String raw) {
  if (!raw.contains(RegExp(r'[A-Z]{4,}'))) return raw;
  return raw.replaceAllMapped(
    _inlineEnumRe,
    (m) => _inlineEnumZh[m.group(1)] ?? m.group(0)!,
  );
}

/// 可折叠的结构化文档摘录卡片：自动拆分长段纯文本为易扫读的条目，默认展示前 3 条要点。
class _CollapsibleExcerptCard extends StatefulWidget {
  const _CollapsibleExcerptCard({
    required this.rawBody,
    required this.accent,
    required this.muted,
    required this.ink,
    required this.borderColor,
    this.defaultTitle = '同一文档摘录',
    this.initialVisiblePoints = 3,
  });

  final String rawBody;
  final Color accent;
  final Color muted;
  final Color ink;
  final Color borderColor;
  final String defaultTitle;
  final int initialVisiblePoints;

  @override
  State<_CollapsibleExcerptCard> createState() =>
      _CollapsibleExcerptCardState();
}

class _CollapsibleExcerptCardState extends State<_CollapsibleExcerptCard> {
  bool _expanded = false;

  static ({String title, List<String> points}) _segment(
    String raw,
    String defaultTitle,
  ) {
    var body = raw.trim();
    var title = defaultTitle;
    final topicMatch = RegExp(
      r'^(议题[一二三四五六七八九十\d]+[：:][^\n。；，]{2,20})',
    ).firstMatch(body);
    if (topicMatch != null) {
      title = '$defaultTitle · ${topicMatch.group(1)!.trim()}';
    }
    // 在“下一步分工/后续安排/说明：”等常见段落转折前补换行，提升扫读清晰度。
    body = body.replaceAllMapped(
      RegExp(r'(?<!\n)(下一步(?:分工|安排|计划)|后续(?:安排|分工)|说明[：:])'),
      (m) => '\n${m.group(0)}',
    );
    // 优先按真实换行拆段，若已被压成一整行再按中文句号分句。
    final rawLines = body
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final points = <String>[];
    for (final line in rawLines) {
      if (line.length <= 72) {
        points.add(line);
        continue;
      }
      final sentences = line.split(RegExp(r'(?<=。)'));
      for (final s in sentences) {
        final t = s.trim();
        if (t.isNotEmpty) points.add(t);
      }
    }
    return (title: title, points: points.isEmpty ? [body] : points);
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _segment(widget.rawBody, widget.defaultTitle);
    final points = parsed.points;
    final limit = widget.initialVisiblePoints;
    final collapsible = points.length > limit || widget.rawBody.length > 220;
    final visiblePoints = (!collapsible || _expanded)
        ? points
        : points.take(limit).toList();

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.borderColor, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 10, 6),
            child: Row(
              children: [
                Icon(
                  Icons.article_outlined,
                  size: 13.5,
                  color: widget.accent.withValues(alpha: 0.85),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    parsed.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: widget.muted,
                    ),
                  ),
                ),
                if (collapsible)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() => _expanded = !_expanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _expanded ? '收起' : '展开全部',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: widget.accent,
                            ),
                          ),
                          Icon(
                            _expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 14,
                            color: widget.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: widget.borderColor.withValues(alpha: 0.8),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < visiblePoints.length; i++) ...[
                  if (i > 0) const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 7),
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: widget.accent.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          visiblePoints[i],
                          maxLines: _expanded ? null : 3,
                          overflow: _expanded
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.55,
                            color: widget.ink.withValues(alpha: 0.86),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (collapsible && !_expanded && points.length > limit)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() => _expanded = true),
                      child: Text(
                        '还有 ${points.length - limit} 条内容，点击展开…',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: widget.accent,
                        ),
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

String _cleanDisplaySnippet(String raw) {
  var s = _sanitizeHtmlMarkup(raw)
      .replaceAll(RegExp(r'\r\n|\r|\n'), ' ')
      .replaceAll(RegExp(r'#{1,6}\s*'), '')
      .replaceAll(RegExp(r'\*\*|__|`'), '')
      .replaceAll(RegExp(r'\s*---+\s*'), ' ')
      .replaceAll(RegExp(r'(?:^|\s)>\s*'), ' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  if (s.length > 140) {
    s = '${s.substring(0, 140)}…';
  }
  return s;
}

class _BulletRow extends StatelessWidget {
  const _BulletRow({required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  static bool _isCompactMetric(String value) {
    final s = value.trim();
    if (s.isEmpty || s.length > 22) return false;
    if (s.contains('摘要') ||
        s.contains('会议类型') ||
        s.contains('#') ||
        s.contains('**') ||
        s.contains('---')) {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final p in text.split(' · '))
        if (_cleanDisplaySnippet(p).isNotEmpty) _cleanDisplaySnippet(p),
    ];
    final title = parts.isEmpty ? _cleanDisplaySnippet(text) : parts.first;
    final hasTrailingMetric = parts.length >= 3 && _isCompactMetric(parts.last);
    final metric = hasTrailingMetric ? parts.last : '';
    final detailParts = hasTrailingMetric
        ? parts.sublist(1, parts.length - 1)
        : parts.skip(1).toList();
    final detail = detailParts.join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: DunesColors.resolve(
                        context,
                        onTap == null ? _ink : _purple,
                      ),
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: DunesColors.resolve(context, _muted),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (metric.isNotEmpty) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 148),
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    metric,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, _purple),
                    ),
                  ),
                ),
              ),
            ],
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 1),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: DunesColors.resolve(context, _muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuotedSource {
  const _QuotedSource({
    required this.title,
    required this.meta,
    required this.isKB,
  });

  final String title;
  final String meta;
  final bool isKB;

  String formatPrefix() {
    final kind = isKB ? '知识库文档' : '会议';
    final suffix = meta.isNotEmpty ? '（$meta）' : '';
    return '基于$kind《$title》$suffix：';
  }
}

/// 定制会议/知识库来源胶囊：支持点击打开原页，也支持一键「引用」带入输入框追问。
class _MeetingSourceChip extends StatelessWidget {
  const _MeetingSourceChip({
    required this.title,
    required this.onTap,
    this.onQuote,
    this.date = '',
    this.icon = Icons.description_outlined,
  });

  final String title;
  final String date;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onQuote;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final ink = DunesColors.resolve(context, _ink);
    final muted = DunesColors.resolve(context, _muted);
    return Container(
      constraints: const BoxConstraints(maxWidth: 330),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accent.withValues(alpha: 0.22),
          width: 0.8,
        ),
        boxShadow: ImVisualTokens.softCardShadow(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
          Flexible(
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: ImVisualTokens.accentSoftSurface(context),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, size: 13.5, color: accent),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: ink,
                              context: context,
                            ),
                          ),
                          if (date.isNotEmpty)
                            Text(
                              date,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, color: muted),
                            ),
                        ],
                      ),
                    ),
                    if (onTap != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_outward_rounded,
                        size: 13,
                        color: muted.withValues(alpha: 0.8),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (onQuote != null) ...[
            Container(
              width: 0.8,
              height: 20,
              color: accent.withValues(alpha: 0.16),
            ),
            Tooltip(
              message: '引用此资料追问',
              child: InkWell(
                onTap: onQuote,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.format_quote_rounded,
                        size: 13.5,
                        color: accent,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '引用',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
        ),
      ),
    );
  }
}

/// 按月趋势的可交互折线图：支持点击图例显隐线条 + 悬停/滑动查看精确值与环比。
class _TrendChart extends StatefulWidget {
  const _TrendChart({
    required this.chart,
    required this.rows,
    required this.ink,
    required this.muted,
    required this.grid,
  });

  final Map chart;
  final List<Map<String, dynamic>> rows;
  final Color ink;
  final Color muted;
  final Color grid;

  static const _palette = [
    Color(0xFF6C5CE7),
    Color(0xFF2F80ED),
    Color(0xFF27AE60),
    Color(0xFFF2994A),
    Color(0xFFEB5757),
    Color(0xFF13A8A8),
  ];

  @override
  State<_TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<_TrendChart> {
  final Set<String> _hidden = {};
  int? _activeIndex;

  static double? _num(dynamic v) => v is num ? v.toDouble() : null;

  /// 线名 → 按 x 顺序的值（缺的为 null）。
  ({List<String> xs, Map<String, List<double?>> lines}) _series() {
    final xKey = '${widget.chart['x'] ?? '月份'}';
    final series = [
      for (final s in (widget.chart['series'] as List? ?? const [])) '$s',
    ];
    final group = widget.chart['group'] == null
        ? null
        : '${widget.chart['group']}';
    final xs = <String>[];
    for (final row in widget.rows) {
      final x = '${row[xKey] ?? ''}';
      if (x.isNotEmpty && !xs.contains(x)) xs.add(x);
    }
    final lines = <String, List<double?>>{};
    void put(String name, String x, double? v) {
      if (!lines.containsKey(name) &&
          lines.length >= _TrendChart._palette.length) {
        return;
      }
      final list = lines.putIfAbsent(
        name,
        () => List<double?>.filled(xs.length, null),
      );
      final i = xs.indexOf(x);
      if (i >= 0) list[i] = v;
    }

    for (final row in widget.rows) {
      final x = '${row[xKey] ?? ''}';
      if (group != null && series.isNotEmpty) {
        put('${row[group] ?? ''}', x, _num(row[series.first]));
      } else {
        for (final s in series) {
          put(s, x, _num(row[s]));
        }
      }
    }
    return (xs: xs, lines: lines);
  }

  void _toggleSeries(String name, List<String> allNames) {
    setState(() {
      if (_hidden.contains(name)) {
        _hidden.remove(name);
      } else if (allNames.length - _hidden.length > 1) {
        _hidden.add(name);
      }
    });
  }

  void _updateHover(double dx, double width, int count) {
    if (count < 2 || width <= 40) return;
    const approxLeft = 36.0;
    const rightPad = 8.0;
    final plotW = (width - approxLeft - rightPad).clamp(1.0, double.infinity);
    final ratio = ((dx - approxLeft) / plotW).clamp(0.0, 1.0);
    final idx = (ratio * (count - 1)).round().clamp(0, count - 1);
    if (idx != _activeIndex) setState(() => _activeIndex = idx);
  }

  String _momText(List<double?> values, int idx) {
    if (idx <= 0) return '';
    final cur = values[idx];
    final prev = values[idx - 1];
    if (cur == null || prev == null || prev == 0) return '';
    final pct = ((cur - prev) / prev.abs()) * 100;
    final sign = pct >= 0 ? '+' : '';
    return ' ($sign${pct.toStringAsFixed(1)}%)';
  }

  @override
  Widget build(BuildContext context) {
    final data = _series();
    if (data.xs.length < 2 || data.lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final allNames = data.lines.keys.toList();
    final visibleNames = [
      for (final n in allNames)
        if (!_hidden.contains(n)) n,
    ];
    final active = _activeIndex != null && _activeIndex! < data.xs.length
        ? _activeIndex
        : null;
    final dark = ImVisualTokens.isDark(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.grid, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < allNames.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _toggleSeries(allNames[i], allNames),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: _hidden.contains(allNames[i]) ? 0.38 : 1.0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color:
                                  _TrendChart._palette[i %
                                      _TrendChart._palette.length],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            allNames[i],
                            style: TextStyle(
                              fontSize: 11,
                              color: widget.muted,
                              decoration: _hidden.contains(allNames[i])
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (active != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.07)
                    : const Color(0xFFF5F1FD),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    data.xs[active],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: widget.ink,
                    ),
                  ),
                  for (final n in visibleNames)
                    if (data.lines[n]![active] != null)
                      Text(
                        '$n: ${_TrendPainter._fmt(data.lines[n]![active]!)}${_momText(data.lines[n]!, active)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _TrendChart._palette[allNames.indexOf(n) %
                              _TrendChart._palette.length],
                        ),
                      ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) => MouseRegion(
              onHover: (e) => _updateHover(
                e.localPosition.dx,
                constraints.maxWidth,
                data.xs.length,
              ),
              onExit: (_) => setState(() => _activeIndex = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _updateHover(
                  d.localPosition.dx,
                  constraints.maxWidth,
                  data.xs.length,
                ),
                onHorizontalDragUpdate: (d) => _updateHover(
                  d.localPosition.dx,
                  constraints.maxWidth,
                  data.xs.length,
                ),
                child: SizedBox(
                  height: 156,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _TrendPainter(
                      xs: data.xs,
                      lines: [for (final n in visibleNames) data.lines[n]!],
                      colors: [
                        for (final n in visibleNames)
                          _TrendChart._palette[allNames.indexOf(n) %
                              _TrendChart._palette.length],
                      ],
                      muted: widget.muted,
                      grid: widget.grid,
                      activeIndex: active,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.xs,
    required this.lines,
    required this.colors,
    required this.muted,
    required this.grid,
    this.activeIndex,
  });

  final List<String> xs;
  final List<List<double?>> lines;
  final List<Color> colors;
  final Color muted;
  final Color grid;
  final int? activeIndex;

  static String _fmt(double v) {
    final a = v.abs();
    if (a >= 10000) return '${(v / 10000).toStringAsFixed(1)}万';
    if (a >= 100 || v == v.roundToDouble()) return v.toStringAsFixed(0);
    return v.toStringAsFixed(1);
  }

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: 10, color: muted),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    double? lo, hi;
    for (final line in lines) {
      for (final v in line) {
        if (v == null) continue;
        lo = lo == null || v < lo ? v : lo;
        hi = hi == null || v > hi ? v : hi;
      }
    }
    if (lo == null || hi == null) return;
    final double low = lo > 0 ? 0 : lo;
    final double high = hi == low ? low + 1 : hi;
    final hiLabel = _text(_fmt(high));
    final loLabel = _text(_fmt(low));
    final left =
        (hiLabel.width > loLabel.width ? hiLabel.width : loLabel.width) + 6;
    const bottom = 18.0;
    const top = 6.0;
    final plotW = size.width - left - 8;
    final plotH = size.height - bottom - top;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = top + plotH * i / 2;
      canvas.drawLine(Offset(left, y), Offset(left + plotW, y), gridPaint);
    }
    hiLabel.paint(canvas, Offset(0, top - hiLabel.height / 2));
    loLabel.paint(canvas, Offset(0, top + plotH - loLabel.height / 2));
    double xAt(int i) =>
        left + (xs.length == 1 ? plotW / 2 : plotW * i / (xs.length - 1));
    double yAt(double v) => top + plotH * (1 - (v - low) / (high - low));
    final step = (xs.length / 6).ceil();
    for (var i = 0; i < xs.length; i += step) {
      final raw = xs[i];
      final label = _text(
        RegExp(r'^\d{4}-\d{2}$').hasMatch(raw)
            ? '${int.parse(raw.substring(5))}月'
            : raw,
      );
      label.paint(canvas, Offset(xAt(i) - label.width / 2, top + plotH + 4));
    }
    if (activeIndex != null && activeIndex! < xs.length) {
      final cx = xAt(activeIndex!);
      final guide = Paint()
        ..color = muted.withValues(alpha: 0.35)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(cx, top), Offset(cx, top + plotH), guide);
    }
    for (var l = 0; l < lines.length; l++) {
      final paint = Paint()
        ..color = colors[l]
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      final dot = Paint()..color = colors[l];
      final path = Path();
      var started = false;
      for (var i = 0; i < xs.length; i++) {
        final v = lines[l][i];
        if (v == null) {
          started = false;
          continue;
        }
        final p = Offset(xAt(i), yAt(v));
        if (started) {
          path.lineTo(p.dx, p.dy);
        } else {
          path.moveTo(p.dx, p.dy);
          started = true;
        }
        if (activeIndex == i) {
          canvas.drawCircle(
            p,
            5,
            Paint()..color = colors[l].withValues(alpha: 0.22),
          );
          canvas.drawCircle(p, 3.2, dot);
        } else {
          canvas.drawCircle(p, 2.4, dot);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.xs != xs ||
      old.lines != lines ||
      old.muted != muted ||
      old.activeIndex != activeIndex;
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlight;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final color = highlight
        ? DunesColors.resolve(context, _purple)
        : DunesColors.resolve(context, _muted);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: DunesColors.resolve(context, _purple),
                ),
              )
            else
              Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThinkingCard extends StatefulWidget {
  const _ThinkingCard({super.key, this.message = '', this.startedAt});

  final String message;
  final DateTime? startedAt;

  @override
  State<_ThinkingCard> createState() => _ThinkingCardState();
}

class _ThinkingCardState extends State<_ThinkingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();
  late final DateTime _origin = widget.startedAt ?? DateTime.now();
  Timer? _elapsedTimer;
  int _elapsedSec = 0;

  @override
  void initState() {
    super.initState();
    _elapsedSec = DateTime.now().difference(_origin).inSeconds.clamp(0, 9999);
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = DateTime.now().difference(_origin).inSeconds.clamp(0, 9999);
      if (next != _elapsedSec) {
        setState(() => _elapsedSec = next);
      }
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  String _longWaitHint() {
    if (_elapsedSec >= 20) {
      return '当前数据量较大、跨源检索耗时较长，正在全力处理中；您也可以先切换其他页面，完成后会自动保留答案。';
    }
    if (_elapsedSec >= 8) {
      return '当前涉及的数据量较大，正在深度检索与核对，请耐心等候…';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final dot = ImVisualTokens.accent(context);
    final muted = DunesColors.resolve(context, _muted);
    final faint = DunesColors.resolve(context, _faint);
    final isDark = ImVisualTokens.isDark(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final waitHint = _longWaitHint();
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 4, 4, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: ImVisualTokens.cardSurface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dot.withValues(alpha: isDark ? 0.24 : 0.16),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: dot.withValues(alpha: isDark ? 0.12 : 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const QianjiTaoMark(size: 22),
                    const SizedBox(width: 9),
                    for (var i = 0; i < 3; i++)
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) {
                          final t = (_controller.value + i * 0.18) % 1.0;
                          final bounce = (t < 0.5 ? t : 1 - t) * 2;
                          return Transform.translate(
                            offset: Offset(
                              0,
                              reduceMotion
                                  ? 0
                                  : -2.5 * Curves.easeOut.transform(bounce),
                            ),
                            child: Container(
                              width: 5.5,
                              height: 5.5,
                              margin: EdgeInsets.only(right: i < 2 ? 3.5 : 8),
                              decoration: BoxDecoration(
                                color: dot.withValues(
                                  alpha: 0.32 + bounce * 0.68,
                                ),
                                shape: BoxShape.circle,
                              ),
                            ),
                          );
                        },
                      ),
                    Flexible(
                      child: DunesShimmerText(
                        widget.message.isEmpty
                            ? '正在识别问题并查询…'
                            : '${widget.message}…',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: DunesColors.resolve(context, _ink),
                        ),
                      ),
                    ),
                    if (_elapsedSec >= 3) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: ImVisualTokens.accentSoftSurface(context),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${_elapsedSec}s',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: dot,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (!reduceMotion) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      width: double.infinity,
                      height: 3,
                      child: AnimatedBuilder(
                        animation: _controller,
                        builder: (_, _) {
                          final slide = _controller.value * 2.0 - 0.5;
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : const Color(0xFFEDE8F8),
                            ),
                            child: FractionallySizedBox(
                              alignment: Alignment(slide.clamp(-1.0, 1.0), 0),
                              widthFactor: 0.38,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0x007B5CD8),
                                      DunesColors.brandPurple,
                                      Color(0xFFB69BFF),
                                      Color(0x00B69BFF),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: waitHint.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1.5),
                                child: Icon(
                                  _elapsedSec >= 20
                                      ? Icons.hourglass_bottom_rounded
                                      : Icons.info_outline_rounded,
                                  size: 13,
                                  color: _elapsedSec >= 20 ? dot : faint,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  waitHint,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.45,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FailedHint extends StatelessWidget {
  const _FailedHint({super.key, required this.onRetry, required this.onEdit});

  final VoidCallback onRetry;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final coral = DunesColors.resolve(context, _errorRed);
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Icon(Icons.error_outline_rounded, size: 14, color: coral),
          Text(
            '未能确认查询结果，请求可能已保存',
            style: TextStyle(fontSize: 12, color: coral),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.resolve(context, _purple),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onRetry,
            child: const Text('重试'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.resolve(context, _muted),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onEdit,
            child: const Text('编辑'),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onDismiss});

  final String message;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final coral = DunesColors.resolve(context, _errorRed);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: coral.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: coral),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, height: 1.4, color: coral),
            ),
          ),
          if (onDismiss != null) ...[
            const SizedBox(width: 6),
            InkWell(
              onTap: onDismiss,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, size: 15, color: coral),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.scope, required this.onTap, this.onClear});

  final String scope;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final all = scope == qianjiAllScopes;
    final fg = all
        ? DunesColors.resolve(context, _ink)
        : ImVisualTokens.accentText(context);
    final bg = all
        ? (ImVisualTokens.isDark(context)
              ? Colors.white.withValues(alpha: 0.08)
              : _hoverBg)
        : ImVisualTokens.accentSoftSurface(context);
    return ImTapScale(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.96,
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: all
              ? null
              : Border.all(
                  color: ImVisualTokens.accent(context).withValues(alpha: 0.24),
                  width: 0.65,
                ),
        ),
        padding: EdgeInsets.fromLTRB(10, 5.5, onClear == null ? 8 : 6, 5.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              qianjiScopeIcons[scope] ?? Icons.apps_rounded,
              size: 13,
              color: fg,
            ),
            const SizedBox(width: 4.5),
            Text(
              all ? '范围 · 智能识别' : '范围 · $scope',
              style: DunesTypography.sans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
                context: context,
              ),
            ),
            if (onClear == null)
              Icon(Icons.expand_more_rounded, size: 15, color: fg)
            else
              GestureDetector(
                onTap: onClear,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Icon(Icons.close_rounded, size: 14, color: fg),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.busy,
    required this.active,
    required this.onTap,
    this.onStop,
  });

  final bool busy;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final canStop = busy && onStop != null;
    return Tooltip(
      message: canStop ? '停止生成' : '发送',
      child: AnimatedScale(
        scale: active || busy ? 1 : 0.92,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutBack,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: canStop ? onStop : onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: active && !busy
                    ? ImVisualTokens.primaryGradient(context)
                    : null,
                color: canStop
                    ? accent.withValues(alpha: 0.92)
                    : active && !busy
                    ? null
                    : DunesColors.resolve(
                        context,
                        _disabled,
                        role: DunesColorRole.surface,
                      ),
                boxShadow: (active && !busy) || canStop
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.34),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : const [],
              ),
              alignment: Alignment.center,
              child: canStop
                  ? const Icon(
                      Icons.stop_rounded,
                      size: 17,
                      color: Colors.white,
                    )
                  : busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      Icons.arrow_upward_rounded,
                      size: 18,
                      color: active
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.85),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewChatButton extends StatelessWidget {
  const _NewChatButton({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    return ImTapScale(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(11),
      pressedScale: 0.97,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.55,
        child: Container(
          height: 38,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: ImVisualTokens.primaryGradient(context),
            borderRadius: BorderRadius.circular(11),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.24),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : const [],
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: Colors.white,
                ),
                const SizedBox(width: 6),
                Text(
                  '新建对话',
                  style: DunesTypography.sans(
                    fontSize: 13.5,
                    height: 1.0,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScopeOption extends StatelessWidget {
  const _ScopeOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final accent = ImVisualTokens.accent(context);
    final dark = ImVisualTokens.isDark(context);
    final fg = selected
        ? Colors.white
        : enabled
        ? DunesColors.resolve(context, _ink)
        : DunesColors.resolve(context, _faint);
    return ImTapScale(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: ImVisualTokens.fastAnim,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7.5),
        decoration: BoxDecoration(
          gradient: selected ? ImVisualTokens.primaryGradient(context) : null,
          color: selected
              ? null
              : (dark
                    ? Colors.white.withValues(alpha: 0.08)
                    : ImVisualTokens.cardSurface(context)),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : ImVisualTokens.hairlineBorder(context),
            width: 0.75,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.28),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : const [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              qianjiScopeIcons[label] ?? Icons.apps_rounded,
              size: 14,
              color: selected
                  ? Colors.white
                  : DunesColors.resolve(context, _muted),
            ),
            const SizedBox(width: 5),
            Text(
              label == qianjiAllScopes ? '智能识别（全部板块）' : label,
              style: DunesTypography.sans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 侧栏分组折叠区：带数量角标、折叠态选中红/紫点提示与左侧细导引线。
class _ScopeGroupSection extends StatefulWidget {
  const _ScopeGroupSection({
    required this.title,
    required this.icon,
    required this.count,
    required this.expanded,
    required this.hasActiveChild,
    required this.onToggle,
    required this.children,
  });

  final String title;
  final IconData icon;
  final int count;
  final bool expanded;
  final bool hasActiveChild;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  State<_ScopeGroupSection> createState() => _ScopeGroupSectionState();
}

class _ScopeGroupSectionState extends State<_ScopeGroupSection> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final muted = DunesColors.resolve(context, _muted);
    final faint = DunesColors.resolve(context, _faint);
    final ink = DunesColors.resolve(context, _ink);
    final hoverBg = DunesColors.resolve(
      context,
      _hoverBg,
      role: DunesColorRole.surface,
    );
    final hairline = DunesColors.resolve(
      context,
      _line,
      role: DunesColorRole.border,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: InkWell(
              onTap: widget.onToggle,
              borderRadius: BorderRadius.circular(8),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: _hover ? hoverBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.icon,
                      size: 15,
                      color: widget.hasActiveChild && !widget.expanded
                          ? accent
                          : muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: widget.hasActiveChild
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: widget.hasActiveChild && !widget.expanded
                              ? accent
                              : ink,
                        ),
                      ),
                    ),
                    if (widget.hasActiveChild && !widget.expanded) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      '${widget.count}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: faint,
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: widget.expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.expand_more_rounded,
                        size: 16,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(left: 17, top: 2, bottom: 4),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: hairline, width: 1),
                ),
              ),
              padding: const EdgeInsets.only(left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
          crossFadeState: widget.expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 180),
        ),
      ],
    );
  }
}

/// 侧栏单行：选中态采用内嵌胶囊指示条 + 柔和浅底，行尾悬停显示直达原页面入口。
class _SideTile extends StatefulWidget {
  const _SideTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.onOpenPage,
    this.indent = 0,
    this.height = 34,
    this.badge,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onOpenPage;
  final double indent;
  final double height;
  final String? badge;

  @override
  State<_SideTile> createState() => _SideTileState();
}

class _SideTileState extends State<_SideTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final selected = widget.selected;
    final accent = ImVisualTokens.accent(context);
    final muted = DunesColors.resolve(context, _muted);
    final labelColor = selected
        ? accent
        : DunesColors.resolve(
            context,
            enabled ? _ink : _muted.withValues(alpha: 0.6),
          );
    final bg = selected
        ? ImVisualTokens.accentSoftSurface(context)
        : _hover
        ? DunesColors.resolve(context, _hoverBg, role: DunesColorRole.surface)
        : Colors.transparent;
    final showJump =
        widget.onOpenPage != null && (!isDesktopCommOnly || _hover || selected);
    return Padding(
      padding: EdgeInsets.only(left: widget.indent, top: 1, bottom: 1),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: widget.height,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected
                      ? accent.withValues(alpha: 0.22)
                      : Colors.transparent,
                  width: 0.8,
                ),
              ),
              padding: const EdgeInsets.only(left: 6, right: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 3,
                    height: selected ? 14 : 0,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: selected ? accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Icon(
                    widget.icon,
                    size: 15,
                    color: selected
                        ? accent
                        : muted.withValues(alpha: enabled ? 0.9 : 0.45),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.1,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: labelColor,
                      ),
                    ),
                  ),
                  if (widget.badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.14)
                            : ImVisualTokens.cardSurface(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        widget.badge!,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: selected ? accent : muted,
                        ),
                      ),
                    ),
                  if (showJump)
                    Tooltip(
                      message: '打开${widget.label}原页面',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: widget.onOpenPage,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.open_in_new_rounded,
                            size: 13,
                            color: selected
                                ? accent.withValues(alpha: 0.85)
                                : muted.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatefulWidget {
  const _HistoryTile({
    required this.title,
    required this.time,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final String title;
  final String time;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  State<_HistoryTile> createState() => _HistoryTileState();
}

class _HistoryTileState extends State<_HistoryTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final muted = DunesColors.resolve(context, _muted);
    final faint = DunesColors.resolve(context, _faint);
    final coral = DunesColors.resolve(context, _errorRed);
    final selected = widget.selected;
    final showDelete =
        widget.onDelete != null && (!isDesktopCommOnly ? selected : _hover);
    final showTime = widget.time.isNotEmpty && !showDelete;
    final bg = selected
        ? ImVisualTokens.accentSoftSurface(context)
        : _hover
        ? DunesColors.resolve(context, _hoverBg, role: DunesColorRole.surface)
        : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: isDesktopCommOnly ? null : widget.onDelete,
            borderRadius: BorderRadius.circular(8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: 36,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected
                      ? accent.withValues(alpha: 0.22)
                      : Colors.transparent,
                  width: 0.8,
                ),
              ),
              padding: const EdgeInsets.only(left: 6, right: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 3,
                    height: selected ? 14 : 0,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: selected ? accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Icon(
                    selected
                        ? Icons.chat_bubble_rounded
                        : Icons.chat_bubble_outline_rounded,
                    size: 14,
                    color: selected ? accent : muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.15,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: selected
                            ? accent
                            : DunesColors.resolve(context, _ink),
                      ),
                    ),
                  ),
                  if (showTime) ...[
                    const SizedBox(width: 6),
                    Text(
                      widget.time,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.0,
                        color: faint,
                      ),
                    ),
                  ],
                  if (showDelete)
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: Tooltip(
                        message: '删除对话',
                        child: InkWell(
                          onTap: widget.onDelete,
                          borderRadius: BorderRadius.circular(6),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 15,
                            color: _hover ? coral : faint,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeleteAllChatsDialog extends StatelessWidget {
  const _DeleteAllChatsDialog();

  @override
  Widget build(BuildContext context) {
    final coral = DunesColors.resolve(context, _errorRed);
    return Dialog(
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: coral.withValues(alpha: 0.1),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.delete_sweep_outlined,
                  size: 20,
                  color: coral,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '删除全部历史对话？',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, _ink),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '不可恢复，确认后将清空全部历史对话。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: DunesColors.resolve(context, _muted),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DunesColors.resolve(context, _ink),
                        side: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: coral,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('确认清空'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteChatDialog extends StatelessWidget {
  const _DeleteChatDialog();

  @override
  Widget build(BuildContext context) {
    final coral = DunesColors.resolve(context, DunesColors.coral);
    return Dialog(
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.coralSoft,
                    role: DunesColorRole.surface,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: coral,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '删除这个对话？',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, _ink),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '删除后无法恢复，对话中的提问记录会一并清除。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: DunesColors.resolve(context, _muted),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DunesColors.resolve(context, _ink),
                        side: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                        ),
                        minimumSize: const Size.fromHeight(38),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(fontSize: 13),
                      ),
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: coral,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(38),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('删除'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 入场动画：淡入并轻微上移，`delay` 用于同组元素依次出现。
/// 欢迎页顶部「饕」徽标：柔和呼吸氛围光晕（仅在欢迎页挂载，遵循减弱动画）。
class _HeroAmbientMark extends StatefulWidget {
  const _HeroAmbientMark({required this.size});

  final double size;

  @override
  State<_HeroAmbientMark> createState() => _HeroAmbientMarkState();
}

class _HeroAmbientMarkState extends State<_HeroAmbientMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isDark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    if (reduceMotion) return QianjiTaoMark(size: widget.size, glow: true);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = Curves.easeInOutSine.transform(_ctrl.value);
        final haloSize = widget.size * (1.42 + t * 0.16);
        return SizedBox(
          width: widget.size * 1.62,
          height: widget.size * 1.62,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: haloSize,
                height: haloSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(
                        alpha: (isDark ? 0.28 : 0.22) * (0.65 + t * 0.35),
                      ),
                      Colors.transparent,
                    ],
                    stops: const [0.15, 1.0],
                  ),
                ),
              ),
              Transform.scale(scale: 1.0 + t * 0.025, child: child),
            ],
          ),
        );
      },
      child: QianjiTaoMark(size: widget.size, glow: true),
    );
  }
}

/// 输入框外层流光外壳：查询中围绕 22px 圆角胶囊流动柔和品牌紫光带，空闲零帧开销。
class _ComposerGlowShell extends StatefulWidget {
  const _ComposerGlowShell({
    required this.busy,
    required this.focused,
    required this.child,
  });

  final bool busy;
  final bool focused;
  final Widget child;

  @override
  State<_ComposerGlowShell> createState() => _ComposerGlowShellState();
}

class _ComposerGlowShellState extends State<_ComposerGlowShell>
    with TickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    if (widget.busy) _start();
  }

  @override
  void didUpdateWidget(covariant _ComposerGlowShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy && !oldWidget.busy) {
      _start();
    } else if (!widget.busy && oldWidget.busy) {
      _stop();
    }
  }

  void _start() {
    _ctrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!_ctrl!.isAnimating) {
      _ctrl!.repeat();
    }
  }

  void _stop() {
    _ctrl?.stop();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    _ctrl = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final ctrl = _ctrl;
    if (!widget.busy || ctrl == null || reduceMotion) return widget.child;
    final isDark = ImVisualTokens.isDark(context);
    return AnimatedBuilder(
      animation: ctrl,
      child: widget.child,
      builder: (context, child) {
        return CustomPaint(
          foregroundPainter: _ComposerSweepBorderPainter(
            angle: ctrl.value * math.pi * 2,
            isDark: isDark,
          ),
          child: child,
        );
      },
    );
  }
}

class _ComposerSweepBorderPainter extends CustomPainter {
  const _ComposerSweepBorderPainter({
    required this.angle,
    required this.isDark,
  });

  final double angle;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 1.6;
    const inset = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      const Radius.circular(22 - inset),
    );
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: math.pi * 2,
      transform: GradientRotation(angle),
      colors: isDark
          ? const [
              Color(0x00B69BFF),
              Color(0xFF9E82FF),
              Color(0xFFE6DCFF),
              Color(0x00B69BFF),
            ]
          : const [
              Color(0x007B5CD8),
              Color(0xFF7B5CD8),
              Color(0xFFCBB6FF),
              Color(0x007B5CD8),
            ],
      stops: const [0.0, 0.35, 0.52, 1.0],
    ).createShader(Offset.zero & size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = shader;
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _ComposerSweepBorderPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.isDark != isDark;
}

class _Appear extends StatefulWidget {
  const _Appear({
    super.key,
    required this.child,
    this.delay = 0,
    this.skip = false,
  });

  final Widget child;
  final int delay;
  final bool skip;

  @override
  State<_Appear> createState() => _AppearState();
}

class _AppearState extends State<_Appear> with SingleTickerProviderStateMixin {
  static const _base = 320;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _base + widget.delay),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay / (_base + widget.delay),
      1,
      curve: Curves.easeOutCubic,
    ),
  );

  @override
  void initState() {
    super.initState();
    if (widget.skip) {
      _controller.value = 1;
    } else {
      unawaited(_controller.forward());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - _curve.value)),
          child: child,
        ),
      ),
    );
  }
}

/// 按下时轻微缩小，松开回弹。
class _Pressable extends StatefulWidget {
  const _Pressable({required this.child});

  final Widget child;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1,
        duration: Duration(milliseconds: _pressed ? 90 : 180),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// 打开历史对话时的骨架屏，避免空白闪烁。
class _ChatSkeleton extends StatefulWidget {
  const _ChatSkeleton({super.key});

  @override
  State<_ChatSkeleton> createState() => _ChatSkeletonState();
}

class _ChatSkeletonState extends State<_ChatSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = DunesColors.resolve(
      context,
      _soft,
      role: DunesColorRole.surface,
    );
    final card = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final line = DunesColors.resolve(
      context,
      _line,
      role: DunesColorRole.border,
    );
    Widget bar(double width, {double height = 10}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(99),
      ),
    );
    Widget group(double questionWidth, List<double> lines) => Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: questionWidth,
              height: 34,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 300,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const SizedBox(height: 9),
                    bar(lines[i]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return FadeTransition(
      opacity: Tween(begin: 0.55, end: 1.0).animate(_controller),
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          group(150, [90, 240, 200]),
          group(190, [70, 220, 160, 230]),
        ],
      ),
    );
  }
}

/// 饕后台异步回复任务：独立于页面组件生命周期运行，
/// 切换其他页面后再返回时自动无缝续接流式进度或直接展示已完成答案。
class _QianjiBgJob extends ChangeNotifier {
  _QianjiBgJob({
    required this.service,
    required this.scope,
    required this.question,
    int? initialChatId,
  }) : chatId = initialChatId;

  static final Map<String, _QianjiBgJob> _registry = {};

  static _QianjiBgJob? get(String key) => _registry[key];

  static void clear(String key, _QianjiBgJob job) {
    if (_registry[key] == job) {
      _registry.remove(key);
    }
  }

  static _QianjiBgJob start({
    required String key,
    required QianjiChatService service,
    required int? initialChatId,
    required String scope,
    required String question,
  }) {
    final job = _QianjiBgJob(
      service: service,
      initialChatId: initialChatId,
      scope: scope,
      question: question,
    );
    _registry[key] = job;
    job.future = job._run();
    return job;
  }

  final QianjiChatService service;
  final String scope;
  final String question;
  final DateTime startedAt = DateTime.now();
  int? chatId;
  bool running = true;
  bool cancelled = false;
  bool failed = false;
  bool shouldAutoExport = false;
  String streamText = '';
  String streamProgress = '';
  List<dynamic> streamSources = const [];
  Map<String, dynamic>? completedTurn;
  late final Future<void> future;

  void cancel() {
    cancelled = true;
    running = false;
    service.cancelActiveStream();
  }

  Future<void> _run() async {
    try {
      final id = chatId ?? await service.create();
      if (cancelled) return;
      if (chatId == null) {
        chatId = id;
        notifyListeners();
      }
      final turn = await service.sendStreaming(
        id,
        scope,
        question,
        onProgress: (message) {
          if (cancelled) return;
          streamProgress = message;
          notifyListeners();
        },
        onDelta: (text, sources) {
          if (cancelled) return;
          streamText += text;
          streamSources = sources;
          notifyListeners();
        },
      );
      if (cancelled) return;
      final lowerQuestion = question.toLowerCase();
      shouldAutoExport =
          turn['data'] != null &&
          (lowerQuestion.contains('excel') ||
              lowerQuestion.contains('导出') ||
              lowerQuestion.contains('下载') ||
              lowerQuestion.contains('生成表格') ||
              lowerQuestion.contains('生成工作簿')) &&
          '${turn['reply'] ?? ''}'.contains('可导出 Excel');
      completedTurn = turn;
      running = false;
      notifyListeners();
    } catch (_) {
      if (cancelled) return;
      failed = true;
      running = false;
      notifyListeners();
    }
  }
}
