part of 'lighthouse_biz.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 › 业务 › 提案回填（2026-12-21）
//
//   子平台的产品由人工建好，回填人在这里填子平台产品 ID 和编码：填编号 → 检查 → 完成。
//   业务首页最上面一张卡：待填编号 / 同步失败 / 今日完成 + 按提案列出要处理的；
//   点「填编号」进详情页（业务自己的 Navigator 里推）。
//   · 子平台上新建还是已有，由检查自动判断（库里有同 ID + 编码的同步产品 = 已有）；
//   · 子平台已同步回来的产品按名称推荐，点「选这个」就填好；
//   · 支持一次粘贴多行（子平台导出的表），按产品名对上；
//   · 填到一半离开，下次进来还在（存在本机）。
//   权限：灯塔「谁能看到」里的「提案回填」（能填）/「回填记录」（只看进度和记录）。
//   视角切换时不显示（这是写操作）。数据：lighthouse-go /api/v1/lighthouse/biz/backfill*。
// ════════════════════════════════════════════════════════════════════════

const kLhBizBackfillModule = 'biz_backfill';
const kLhBizBackfillLogModule = 'biz_backfill_log';

/// 产品状态 → (文字, 色调)。
(String, _Tone) _backfillStatus(String v) => switch (v) {
  'effective' => ('已生效', _Tone.purple),
  'failed' => ('同步失败', _Tone.coral),
  _ => ('待填编号', _Tone.copper),
};

bool _backfillHidden(Object e) {
  final s = _errText(e);
  return s.contains('暂无权限') || s.contains('还没开通');
}

/// 比名称用：去空格、统一括号和连接符。
String _backfillNorm(String s) => s
    .toLowerCase()
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .replaceAll(RegExp(r'[\s\u3000\-—_·]'), '');

/// 「等了几天」：since = yyyy-MM-dd。
int? _backfillWaitDays(String since) {
  final d = DateTime.tryParse(since);
  if (d == null) return null;
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
}

// ───────────── 首页卡片 ─────────────

class _BizBackfillCard extends StatefulWidget {
  const _BizBackfillCard({super.key, required this.service, required this.onOpen, required this.onOpenLog});

  final LighthouseService service;
  final Future<void> Function(Map<String, dynamic> proposal) onOpen;
  final Future<void> Function() onOpenLog;

  @override
  State<_BizBackfillCard> createState() => _BizBackfillCardState();
}

class _BizBackfillCardState extends State<_BizBackfillCard> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _hidden = false;
  bool _loading = false;
  String _platform = '';
  String _query = '';
  bool _onlyFailed = false;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    lighthouseViewAs.addListener(_onViewAs);
    unawaited(reload());
  }

  @override
  void dispose() {
    lighthouseViewAs.removeListener(_onViewAs);
    super.dispose();
  }

  void _onViewAs() {
    if (mounted) setState(() {});
  }

  Future<void> reload() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final data = await widget.service.fetchBizBackfill(platform: _platform);
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
        _hidden = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hidden = _backfillHidden(e);
        _error = _errText(e);
        _loading = false;
      });
    }
  }

  void _pick(String platform) {
    if (_platform == platform) return;
    setState(() {
      _platform = platform;
      _showAll = false;
    });
    unawaited(reload());
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden || lighthouseViewAs.value != null) return const SizedBox.shrink();
    final data = _data;
    if (data == null) {
      if (_error == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          decoration: _cardDeco(context),
          padding: const EdgeInsets.all(14),
          child: _inlineError(context, _error!, reload),
        ),
      );
    }
    final canWrite = data['canWrite'] != false;
    final canViewLog = data['canViewLog'] == true;
    final summary = _map(data['summary']);
    final platforms = _list(data['platforms']);
    final all = _list(data['proposals']);
    final pending = _i(summary['pending']) ?? 0;
    final failed = _i(summary['failed']) ?? 0;
    final synced = _i(summary['synced']) ?? 0;
    final q = _backfillNorm(_query);
    final proposals = all.where((p) {
      if (_onlyFailed && (_i(p['failed']) ?? 0) == 0) return false;
      if (q.isEmpty) return true;
      return _backfillNorm('${_s(p['name'])}${_s(p['code'])}').contains(q);
    }).toList()
      // 先处理失败的，再是子平台已同步多的（点几下就能填完），再是等得久的。
      ..sort((a, b) {
        final f = ((_i(b['failed']) ?? 0) > 0 ? 1 : 0).compareTo((_i(a['failed']) ?? 0) > 0 ? 1 : 0);
        if (f != 0) return f;
        final sy = (_i(b['synced']) ?? 0).compareTo(_i(a['synced']) ?? 0);
        if (sy != 0) return sy;
        return (_backfillWaitDays(_s(b['since'])) ?? 0).compareTo(_backfillWaitDays(_s(a['since'])) ?? 0);
      });
    final shown = _showAll || proposals.length <= 10 ? proposals : proposals.take(10).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: _cardDeco(context),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('提案回填', style: _sans(context, size: 15, weight: FontWeight.w700)),
                const SizedBox(width: 8),
                if (_loading)
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: _kPurple)),
                const Spacer(),
                if (canViewLog)
                  TextButton.icon(
                    onPressed: () => unawaited(widget.onOpenLog()),
                    icon: Icon(Icons.history_rounded, size: 17, color: _fg(context, _kDeep)),
                    label: Text('回填记录', style: _sans(context, size: 12.5, weight: FontWeight.w600, color: _kDeep)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _BackfillStat(label: '待填编号', value: pending, fg: _kCopper, bg: _kCopperSoft),
                const SizedBox(width: 8),
                _BackfillStat(label: '子平台已同步', value: synced, fg: _kDeep, bg: _kLavender),
                const SizedBox(width: 8),
                _BackfillStat(
                  label: '同步失败',
                  value: failed,
                  fg: _kCoral,
                  bg: _kCoralSoft,
                  selected: _onlyFailed,
                  onTap: failed > 0 || _onlyFailed ? () => setState(() => _onlyFailed = !_onlyFailed) : null,
                ),
                const SizedBox(width: 8),
                _BackfillStat(label: '今日完成', value: _i(summary['todayDone']) ?? 0, fg: _kGrey, bg: _kGreySoft),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (platforms.length > 1)
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _backfillChip(context, '全部', _platform.isEmpty, () => _pick('')),
                          for (final p in platforms)
                            _backfillChip(
                              context,
                              '${_s(p['name'])} ${_i(p['count']) ?? 0}',
                              _platform == _s(p['code']),
                              () => _pick(_s(p['code'])),
                            ),
                        ],
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (all.length > 6) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 180,
                    child: _backfillSearch(context, '搜提案', (v) => setState(() => _query = v)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (proposals.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(all.isEmpty ? '都填完了' : '没有符合的提案', textAlign: TextAlign.center, style: _sans(context, size: 12.5, color: _kInk2)),
              )
            else
              _bizSpaced([
                for (var i = 0; i < shown.length; i++) _proposalRow(context, shown[i], i, canWrite),
              ]),
            if (shown.length < proposals.length)
              TextButton(
                onPressed: () => setState(() => _showAll = true),
                child: Text('全部 ${proposals.length} 个提案', style: _sans(context, size: 12.5, weight: FontWeight.w600, color: _kDeep)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _proposalRow(BuildContext context, Map<String, dynamic> p, int index, bool canWrite) {
    final pending = _i(p['pending']) ?? 0;
    final failed = _i(p['failed']) ?? 0;
    final total = _i(p['total']) ?? 0;
    final filled = total - pending;
    final synced = _i(p['synced']) ?? 0;
    final wait = _backfillWaitDays(_s(p['since']));
    final failedOnly = failed > 0 && pending == 0;
    final label = !canWrite ? '查看' : (failedOnly ? '处理失败（$failed）' : '填编号（$pending）');
    Future<void> open() async {
      await widget.onOpen({...p, '_readOnly': !canWrite});
      if (mounted) unawaited(reload());
    }

    return _tapCard(
      context,
      label: '${_s(p['name'])}，$label',
      onTap: () => unawaited(open()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _bizIndexBadge(context, (index + 1).toString().padLeft(2, '0')),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_s(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: _sans(context, size: 13.5, weight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _tag(context, _s(p['platformName']), _Tone.purple),
                        if (failed > 0) _tag(context, '同步失败 $failed', _Tone.coral),
                        if (synced > 0) _tag(context, '子平台已同步 $synced', _Tone.purple),
                        if (total > 0) Text('已填 $filled / $total', style: _sans(context, size: 11.5, color: _kInk2)),
                        if (wait != null && wait >= 1 && pending > 0)
                          Text('等了 $wait 天', style: _sans(context, size: 11.5, color: _kInk2)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _bg(context, !canWrite ? _kLavender : (failedOnly ? _kCoralSoft : _kPurple)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  label,
                  style: _sans(context, size: 12.5, weight: FontWeight.w600, color: !canWrite ? _kDeep : (failedOnly ? _kCoral : Colors.white)),
                ),
              ),
            ],
          ),
          if (total > 0 && filled > 0) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: filled / total,
                minHeight: 4,
                backgroundColor: _bg(context, _kLavender),
                color: _fg(context, _kPurple),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BackfillStat extends StatelessWidget {
  const _BackfillStat({required this.label, required this.value, required this.fg, required this.bg, this.selected = false, this.onTap});

  final String label;
  final int value;
  final Color fg;
  final Color bg;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: _bg(context, bg),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _fg(context, fg) : Colors.transparent, width: 1.2),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: _sans(context, size: 11.5, color: fg))),
          Text('$value', style: _num(context, size: 17, color: fg)),
        ],
      ),
    );
    return Expanded(
      child: onTap == null
          ? box
          : Semantics(
              button: true,
              selected: selected,
              child: InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: box),
            ),
    );
  }
}

Widget _backfillChip(BuildContext context, String label, bool on, VoidCallback onTap) {
  return Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Semantics(
      button: true,
      selected: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _bg(context, on ? _kLavender : Colors.white),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _ln(context, on ? _kPurple : _kEdge), width: 0.9),
          ),
          child: Text(label, style: _sans(context, size: 12.5, weight: on ? FontWeight.w600 : FontWeight.w400, color: on ? _kDeep : _kInk2)),
        ),
      ),
    ),
  );
}

Widget _backfillSearch(BuildContext context, String hint, ValueChanged<String> onChanged) {
  return SizedBox(
    height: 36,
    child: TextField(
      onChanged: onChanged,
      style: _sans(context, size: 13),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: _sans(context, size: 12.5, color: _kMute),
        prefixIcon: Icon(Icons.search_rounded, size: 18, color: _fg(context, _kMute)),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _ln(context, _kEdge)),
        ),
      ),
    ),
  );
}

// ───────────── 详情：填编号 → 检查 → 完成 ─────────────

class LighthouseBizBackfillPage extends StatefulWidget {
  const LighthouseBizBackfillPage({super.key, required this.service, required this.proposal, this.readOnly = false});

  final LighthouseService service;
  final Map<String, dynamic> proposal;

  /// 只开了「回填记录」的人：只看进度，不能填。
  final bool readOnly;

  @override
  State<LighthouseBizBackfillPage> createState() => _BizBackfillPageState();
}

class _BizBackfillPageState extends State<LighthouseBizBackfillPage> {
  late Map<String, dynamic> _proposal = widget.proposal;
  int _step = 0; // 0 填编号 / 1 检查 / 2 完成
  bool _busy = false;
  List<Map<String, dynamic>> _checked = const [];
  int _done = 0;
  String _query = '';
  final Map<String, TextEditingController> _ids = {};
  final Map<String, TextEditingController> _codes = {};
  Map<String, List<Map<String, dynamic>>> _candidates = const {};
  /// 结算不一致时选哪一套：keep 保留现有 / proposal 用提案的。
  final Map<String, String> _settle = {};
  Timer? _saveTimer;

  String get _code => _s(_proposal['code']);
  String get _platform => _s(_proposal['platform']);
  String get _draftKey => 'lh_backfill_draft_${_platform}_$_code';
  List<Map<String, dynamic>> get _products => _list(_proposal['products']);
  List<Map<String, dynamic>> get _pending => _products.where((p) => _s(p['status']) == 'pending').toList();

  @override
  void initState() {
    super.initState();
    if (!widget.readOnly) {
      unawaited(_loadDraft());
      unawaited(_loadCandidates());
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    for (final c in [..._ids.values, ..._codes.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Map<String, TextEditingController> m, String id) => m.putIfAbsent(id, () {
    final c = TextEditingController();
    c.addListener(_scheduleSave);
    return c;
  });

  void _toast(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  int get _filledCount => _pending.where((p) {
    final id = _s(p['id']);
    return (_ids[id]?.text.trim().isNotEmpty ?? false) || (_codes[id]?.text.trim().isNotEmpty ?? false);
  }).length;

  // ── 草稿：存在本机，离开再回来还在 ──

  Future<void> _loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftKey);
      if (raw == null || !mounted) return;
      final saved = jsonDecode(raw);
      if (saved is! Map) return;
      final pendingIds = _pending.map((p) => _s(p['id'])).toSet();
      saved.forEach((key, value) {
        final id = key.toString();
        if (!pendingIds.contains(id) || value is! List || value.length < 2) return;
        if (_ctl(_ids, id).text.isEmpty) _ctl(_ids, id).text = value[0].toString();
        if (_ctl(_codes, id).text.isEmpty) _ctl(_codes, id).text = value[1].toString();
      });
      setState(() {});
    } catch (_) {
      // 草稿只是方便，读不到就当没有。
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () => unawaited(_saveDraft()));
    if (mounted) setState(() {});
  }

  Future<void> _saveDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final out = <String, List<String>>{};
      for (final p in _pending) {
        final id = _s(p['id']);
        final a = _ids[id]?.text.trim() ?? '';
        final b = _codes[id]?.text.trim() ?? '';
        if (a.isNotEmpty || b.isNotEmpty) out[id] = [a, b];
      }
      if (out.isEmpty) {
        await prefs.remove(_draftKey);
      } else {
        await prefs.setString(_draftKey, jsonEncode(out));
      }
    } catch (_) {}
  }

  Future<void> _loadCandidates() async {
    try {
      final data = await widget.service.fetchBizBackfillCandidates(_code, _platform);
      if (!mounted) return;
      final items = _map(data['items']);
      setState(() => _candidates = {for (final e in items.entries) e.key: _list(e.value)});
    } catch (_) {
      // 推荐拿不到不影响手填。
    }
  }

  /// 重新拉这个提案的最新状态（提交、撤销、重新同步之后）。
  Future<void> _reload() async {
    try {
      final data = await widget.service.fetchBizBackfill(platform: _platform);
      if (!mounted) return;
      final match = _list(data['proposals']).where((p) => _s(p['code']) == _code && _s(p['platform']) == _platform);
      setState(() {
        if (match.isNotEmpty) {
          _proposal = match.first;
        } else {
          // 全部填完的提案不再出现在列表里：把剩下的都当作已生效。
          _proposal = {
            ..._proposal,
            'pending': 0,
            'failed': 0,
            'products': [
              for (final p in _products) {...p, if (_s(p['status']) == 'pending') 'status': 'effective'},
            ],
          };
        }
      });
      if (!widget.readOnly) unawaited(_loadCandidates());
    } catch (e) {
      if (mounted) _toast(_errText(e));
    }
  }

  List<Map<String, dynamic>> _rows({bool withExpected = false}) {
    final byId = {for (final r in _checked) _s(r['productId']): r};
    return [
      for (final p in _pending)
        {
          'productId': _s(p['id']),
          'externalId': _ctl(_ids, _s(p['id'])).text.trim(),
          'externalCode': _ctl(_codes, _s(p['id'])).text.trim(),
          if (withExpected) 'expected': _s(byId[_s(p['id'])]?['expected']),
          if (_settle[_s(p['id'])] != null) 'settle': _settle[_s(p['id'])],
        },
    ];
  }

  /// 有同名同步产品、还没填的：一下全填上。
  List<(String, Map<String, dynamic>)> get _exactPicks => [
    for (final p in _pending)
      if ((_ids[_s(p['id'])]?.text.trim().isEmpty ?? true) && (_codes[_s(p['id'])]?.text.trim().isEmpty ?? true))
        for (final c in (_candidates[_s(p['id'])] ?? const <Map<String, dynamic>>[]).take(1))
          if ((c['score'] is num ? (c['score'] as num).toDouble() : 0) >= 1) (_s(p['id']), c),
  ];

  void _fillExact() {
    final picks = _exactPicks;
    for (final (id, c) in picks) {
      _ctl(_ids, id).text = _s(c['externalId']);
      _ctl(_codes, id).text = _s(c['externalCode']);
    }
    _toast('填入 ${picks.length} 个');
  }

  Future<void> _check() async {
    if (_busy) return;
    if (_filledCount == 0) {
      _toast('还没有填编号');
      return;
    }
    setState(() => _busy = true);
    try {
      final data = await widget.service.bizBackfillAction('check', {'proposalCode': _code, 'platform': _platform, 'rows': _rows()});
      if (!mounted) return;
      setState(() {
        _checked = _list(data['rows']).where((r) => _s(r['result']) != 'skip').toList();
        _settle.removeWhere((id, _) => !_checked.any((r) => _s(r['productId']) == id && _s(r['result']) == 'choose'));
        _step = 1;
      });
    } catch (e) {
      if (mounted) _toast(_errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final unchosen = {
        for (final r in _checked)
          if (_s(r['result']) == 'choose' && _settle[_s(r['productId'])] == null) _s(r['productId']),
      };
      final rows = _rows(withExpected: true).where((r) => _s(r['expected']).isNotEmpty && !unchosen.contains(_s(r['productId']))).toList();
      final data = await widget.service.bizBackfillAction('submit', {'proposalCode': _code, 'platform': _platform, 'rows': rows});
      if (!mounted) return;
      final result = _list(data['rows']);
      setState(() {
        _done = _i(data['done']) ?? 0;
        _checked = result.where((r) => _s(r['result']) == 'error').toList();
        _step = 2;
      });
      await _reload();
      await _saveDraft();
    } catch (e) {
      if (mounted) _toast(_errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('撤销编号？', style: _sans(ctx, size: 16, weight: FontWeight.w700)),
        content: Text('撤销后要重新填编号', style: _sans(ctx, size: 13.5, color: _kInk2)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text('撤销', style: _sans(ctx, size: 14, weight: FontWeight.w600, color: _kCoral))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _act('undo', p, '已撤销');
  }

  Future<void> _act(String action, Map<String, dynamic> p, String okText) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.service.bizBackfillAction(action, {'productId': _s(p['id'])});
      if (!mounted) return;
      _toast(okText);
      await _reload();
    } catch (e) {
      if (mounted) _toast(_errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── 粘贴多行：子平台导出的表，一行一个产品（名称、产品 ID、编码，顺序不限）──

  Future<void> _paste() async {
    final input = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('粘贴多行', style: _sans(ctx, size: 16, weight: FontWeight.w700)),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: input,
            autofocus: true,
            minLines: 6,
            maxLines: 12,
            style: _sans(ctx, size: 13),
            decoration: InputDecoration(
              hintText: '一行一个：产品名称　产品 ID　编码',
              hintStyle: _sans(ctx, size: 12.5, color: _kMute),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(input.text), child: Text('填入', style: _sans(ctx, size: 14, weight: FontWeight.w600, color: _kDeep))),
        ],
      ),
    );
    input.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    final (hit, miss) = _applyPaste(text);
    _toast(miss == 0 ? '对上 $hit 个' : '对上 $hit 个，没对上 $miss 行');
  }

  (int, int) _applyPaste(String text) {
    final pending = _pending;
    final byNorm = <String, String>{for (final p in pending) _backfillNorm(_s(p['name'])): _s(p['id'])};
    final cjk = RegExp(r'[\u4e00-\u9fff]');
    final digits = RegExp(r'^\d+$');
    var hit = 0, miss = 0;
    for (final line in const LineSplitter().convert(text)) {
      final cells = line.split(RegExp(r'\t|,|，|\s{2,}')).map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
      if (cells.isEmpty) continue;
      final names = cells.where((c) => cjk.hasMatch(c)).toList()..sort((a, b) => b.length.compareTo(a.length));
      if (names.isEmpty || cells.length < 2) {
        miss++;
        continue;
      }
      final name = names.first;
      final rest = cells.where((c) => c != name).toList();
      final extId = rest.firstWhere((c) => digits.hasMatch(c), orElse: () => '');
      var extCode = rest.firstWhere((c) => c != extId, orElse: () => '');
      if (rest.length == 1 && extId.isNotEmpty) extCode = '';
      final key = _backfillNorm(name);
      var id = byNorm[key];
      if (id == null) {
        final loose = byNorm.entries.where((e) => e.key.contains(key) || key.contains(e.key)).toList();
        if (loose.length == 1) id = loose.first.value;
      }
      if (id == null || (extId.isEmpty && extCode.isEmpty)) {
        miss++;
        continue;
      }
      if (extId.isNotEmpty) _ctl(_ids, id).text = extId;
      if (extCode.isNotEmpty) _ctl(_codes, id).text = extCode;
      hit++;
    }
    setState(() {});
    return (hit, miss);
  }

  @override
  Widget build(BuildContext context) {
    final title = _s(_proposal['name']).isEmpty ? _code : _s(_proposal['name']);
    final body = widget.readOnly
        ? _readOnlyView(context)
        : switch (_step) {
            0 => _fillStep(context),
            1 => _checkStep(context),
            _ => _doneStep(context),
          };
    return _bizSubPage(
      context,
      title: '提案回填',
      onRefresh: _reload,
      children: [
        Text('$title · ${_s(_proposal['platformName'])}', style: _sans(context, size: 17, weight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (!widget.readOnly) ...[
          _steps(context),
          const SizedBox(height: 12),
        ],
        ...body,
      ],
    );
  }

  Widget _steps(BuildContext context) {
    const names = ['填编号', '检查', '完成'];
    return Row(
      children: [
        for (var i = 0; i < names.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: _bg(context, i == _step ? _kPurple : _kLavender),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text('${i + 1} ${names[i]}', style: _sans(context, size: 12, weight: FontWeight.w600, color: i == _step ? Colors.white : _kDeep)),
          ),
        ],
      ],
    );
  }

  // ── 只读：进度和状态 ──

  List<Widget> _readOnlyView(BuildContext context) {
    final total = _products.length;
    final filled = total - _pending.length;
    return [
      Text('已填 $filled / $total', style: _sans(context, size: 13, color: _kInk2)),
      const SizedBox(height: 8),
      _bizSpaced([for (final p in _products) _statusRow(context, p, readOnly: true)]),
    ];
  }

  // ── 1 填编号 ──

  List<Widget> _fillStep(BuildContext context) {
    final pending = _pending;
    final q = _backfillNorm(_query);
    final shown = q.isEmpty ? pending : pending.where((p) => _backfillNorm(_s(p['name'])).contains(q)).toList();
    final submitted = _products.where((p) => _s(p['status']) != 'pending').toList();
    return [
      if (pending.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text('都填完了', textAlign: TextAlign.center, style: _sans(context, size: 13, color: _kInk2)),
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('已填 $_filledCount / ${pending.length}', style: _sans(context, size: 13, weight: FontWeight.w600, color: _kInk2)),
            if (pending.length > 8)
              SizedBox(width: 200, child: _backfillSearch(context, '搜产品', (v) => setState(() => _query = v))),
            if (_exactPicks.isNotEmpty)
              _secondaryButton(context, '填入同名的同步产品（${_exactPicks.length}）', _busy ? null : _fillExact, height: 36),
            _secondaryButton(context, '粘贴多行', _busy ? null : () => unawaited(_paste()), height: 36),
            _primaryButton(context, '下一步：检查', _busy ? null : _check, height: 36),
          ],
        ),
        const SizedBox(height: 10),
        _bizSpaced([for (final p in shown) _fillRow(context, p)], gap: 8),
        const SizedBox(height: 14),
        _primaryButton(context, '下一步：检查', _busy ? null : _check),
      ],
      if (submitted.isNotEmpty) ...[
        _bizSection(context, '已提交', count: submitted.length),
        _bizSpaced([for (final p in submitted) _statusRow(context, p)]),
      ],
    ];
  }

  Widget _fillRow(BuildContext context, Map<String, dynamic> p) {
    final id = _s(p['id']);
    final idCtl = _ctl(_ids, id);
    final codeCtl = _ctl(_codes, id);
    final options = _candidates[id] ?? const <Map<String, dynamic>>[];
    final picked = options.where((c) => _s(c['externalId']) == idCtl.text.trim() && _s(c['externalCode']) == codeCtl.text.trim()).isNotEmpty;
    final name = Text(_s(p['name']), style: _sans(context, size: 13.5, weight: FontWeight.w600));
    final fields = Row(
      children: [
        Expanded(child: _field(context, idCtl, '子平台产品 ID')),
        const SizedBox(width: 8),
        Expanded(child: _field(context, codeCtl, '子平台编码')),
      ],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _bg(context, Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _ln(context, _kEdge), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 640
                ? Row(children: [Expanded(flex: 4, child: name), const SizedBox(width: 12), Expanded(flex: 6, child: fields)])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [name, const SizedBox(height: 8), fields]),
          ),
          if (options.isNotEmpty && !picked) ...[
            const SizedBox(height: 8),
            for (final c in options)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '子平台已同步：${_s(c['name'])} · ${_s(c['externalCode'])}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _sans(context, size: 12, color: _kInk2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _smallButton(context, '选这个', () {
                      idCtl.text = _s(c['externalId']);
                      codeCtl.text = _s(c['externalCode']);
                    }),
                  ],
                ),
              ),
          ],
          if (picked) ...[
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft, child: _tag(context, '已选子平台同步的产品', _Tone.purple)),
          ],
        ],
      ),
    );
  }

  Widget _field(BuildContext context, TextEditingController c, String label) {
    return TextField(
      controller: c,
      style: _sans(context, size: 13.5),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: _sans(context, size: 12.5, color: _kInk2),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: _ln(context, _kEdge)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: _fg(context, _kPurple), width: 1.4),
        ),
      ),
    );
  }

  // ── 2 检查 ──

  List<Widget> _checkStep(BuildContext context) {
    final ready = _checked.where((r) {
      final res = _s(r['result']);
      return res == 'ok' || res == 'merge' || (res == 'choose' && _settle[_s(r['productId'])] != null);
    }).length;
    final choosing = _checked.where((r) => _s(r['result']) == 'choose' && _settle[_s(r['productId'])] == null).length;
    final blocked = _checked.length - ready - choosing;
    return [
      Text(
        [
          '可提交 $ready 个',
          if (choosing > 0) '$choosing 个要选结算',
          if (blocked > 0) '$blocked 个要改',
        ].join('，'),
        style: _sans(context, size: 13, weight: FontWeight.w600, color: _kInk2),
      ),
      const SizedBox(height: 8),
      _bizSpaced([for (final r in _checked) _resultRow(context, r)]),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: _secondaryButton(context, '返回修改', _busy ? null : () => setState(() => _step = 0))),
          const SizedBox(width: 10),
          Expanded(child: _primaryButton(context, '提交 $ready 个', _busy || ready == 0 ? null : _submit)),
        ],
      ),
    ];
  }

  Widget _resultRow(BuildContext context, Map<String, dynamic> r) {
    final id = _s(r['productId']);
    final choice = _settle[id];
    final (text, tone) = switch (_s(r['result'])) {
      'ok' => ('可提交 · 新建', _Tone.purple),
      'merge' when _s(r['settle']) == 'same' => ('可提交 · 关联已有产品（结算一致）', _Tone.purple),
      'merge' => ('可提交 · 关联已有产品', _Tone.purple),
      'choose' when choice == 'keep' => ('可提交 · 关联已有产品，保留现有结算', _Tone.purple),
      'choose' when choice == 'proposal' => ('可提交 · 关联已有产品，用提案的结算', _Tone.purple),
      'choose' => ('已有产品的结算和提案不一样，选用哪一套', _Tone.copper),
      'done' => ('已提交', _Tone.purple),
      _ => (_s(r['message']).isEmpty ? '不能提交' : _s(r['message']), _Tone.coral),
    };
    final diff = _list(r['diff']);
    final code = _s(r['externalCode']);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: _bg(context, _kPanel), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_s(r['name']), style: _sans(context, size: 13.5, weight: FontWeight.w600))),
              if (code.isNotEmpty) Text(code, style: LhTypography.mono(context: context, size: 12, color: _fg(context, _kInk2))),
            ],
          ),
          const SizedBox(height: 6),
          _tag(context, text, tone),
          if (_s(r['result']) == 'choose' && diff.isNotEmpty) ...[
            const SizedBox(height: 8),
            _settleDiffTable(context, diff),
            const SizedBox(height: 8),
            Row(
              children: [
                _backfillChip(context, '保留现有', choice == 'keep', () => setState(() => _settle[id] = 'keep')),
                _backfillChip(context, '用提案的', choice == 'proposal', () => setState(() => _settle[id] = 'proposal')),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _settleDiffTable(BuildContext context, List<Map<String, dynamic>> diff) {
    TextStyle head() => _sans(context, size: 11.5, weight: FontWeight.w600, color: _kInk2);
    TextStyle cell() => _sans(context, size: 12.5);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: _bg(context, Colors.white),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _ln(context, _kEdge), width: 0.8),
      ),
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(3), 2: FlexColumnWidth(3)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(children: [
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('结算项', style: head())),
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('现有', style: head())),
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('提案', style: head())),
          ]),
          for (final d in diff)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(_s(d['item']), style: cell())),
              Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(_s(d['current']), style: cell())),
              Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(_s(d['proposal']), style: cell())),
            ]),
        ],
      ),
    );
  }

  // ── 3 完成 ──

  List<Widget> _doneStep(BuildContext context) {
    final failedRows = _checked;
    return [
      Text('提交成功 $_done 个', style: _sans(context, size: 15, weight: FontWeight.w700)),
      if (failedRows.isNotEmpty) ...[
        _bizSection(context, '没提交成功', count: failedRows.length),
        _bizSpaced([for (final r in failedRows) _resultRow(context, r)]),
      ],
      if (_pending.isNotEmpty) ...[
        const SizedBox(height: 14),
        _primaryButton(
          context,
          '继续填编号（${_pending.length}）',
          _busy
              ? null
              : () => setState(() {
                  _checked = const [];
                  _step = 0;
                }),
        ),
      ],
      _bizSection(context, '已提交', count: _products.length - _pending.length),
      _bizSpaced([for (final p in _products.where((p) => _s(p['status']) != 'pending')) _statusRow(context, p)]),
    ];
  }

  Widget _statusRow(BuildContext context, Map<String, dynamic> p, {bool readOnly = false}) {
    final status = _s(p['status']);
    final (text, tone) = _backfillStatus(status);
    final code = _s(p['externalCode']);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: _bg(context, status == 'failed' ? _kCoralSoft : _kPanel),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              code.isEmpty ? _s(p['name']) : '${_s(p['name'])} · $code',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _sans(context, size: 13.5, weight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 8),
          _tag(context, text, tone),
          if (!readOnly && status == 'effective') ...[
            const SizedBox(width: 6),
            _smallButton(context, '撤销编号', _busy ? null : () => unawaited(_undo(p))),
          ] else if (!readOnly && status == 'failed') ...[
            const SizedBox(width: 6),
            _smallButton(context, '重新同步', _busy ? null : () => unawaited(_act('resync', p, '已重新同步')), danger: true),
          ],
        ],
      ),
    );
  }

  Widget _primaryButton(BuildContext context, String text, VoidCallback? onPressed, {double height = 46}) {
    return SizedBox(
      height: height,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _fg(context, _kPurple),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onPressed,
        child: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(text, style: _sans(context, size: 14, weight: FontWeight.w600, color: Colors.white)),
      ),
    );
  }

  Widget _secondaryButton(BuildContext context, String text, VoidCallback? onPressed, {double height = 46}) {
    return SizedBox(
      height: height,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          side: BorderSide(color: _ln(context, _kEdge)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onPressed,
        child: Text(text, style: _sans(context, size: 13.5, weight: FontWeight.w600, color: _kInk2)),
      ),
    );
  }

  Widget _smallButton(BuildContext context, String text, VoidCallback? onPressed, {bool danger = false}) {
    return SizedBox(
      height: 34,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          side: BorderSide(color: _ln(context, danger ? _kCoral : _kEdge)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: onPressed,
        child: Text(text, style: _sans(context, size: 12.5, weight: FontWeight.w600, color: danger ? _kCoral : _kInk2)),
      ),
    );
  }
}

// ───────────── 回填记录：谁在什么时候做了什么 ─────────────

class LighthouseBizBackfillLogPage extends StatefulWidget {
  const LighthouseBizBackfillLogPage({super.key, required this.service});

  final LighthouseService service;

  @override
  State<LighthouseBizBackfillLogPage> createState() => _BizBackfillLogState();
}

class _BizBackfillLogState extends State<LighthouseBizBackfillLogPage> {
  final List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _operators = const [];
  String _operator = '';
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) _error = null;
    });
    try {
      final page = reset ? 1 : _page + 1;
      final data = await widget.service.fetchBizBackfillLog(operator: _operator, page: page);
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(_list(data['items']));
        _operators = _list(data['operators']);
        _total = _i(data['total']) ?? _items.length;
        _page = page;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errText(e);
        _loading = false;
      });
    }
  }

  void _pick(String op) {
    if (_operator == op) return;
    setState(() => _operator = op);
    unawaited(_load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    return _bizSubPage(
      context,
      title: '回填记录',
      onRefresh: () => _load(reset: true),
      children: [
        if (_operators.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _backfillChip(context, '全部', _operator.isEmpty, () => _pick('')),
                for (final o in _operators)
                  _backfillChip(context, '${_s(o['name'])} ${_i(o['count']) ?? 0}', _operator == _s(o['key']), () => _pick(_s(o['key']))),
              ],
            ),
          ),
        const SizedBox(height: 10),
        if (_error != null && _items.isEmpty)
          _inlineError(context, _error!, () => _load(reset: true))
        else if (_items.isEmpty && _loading)
          _bizLoading()
        else if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('近 90 天没有记录', textAlign: TextAlign.center, style: _sans(context, size: 13, color: _kInk2)),
          )
        else ...[
          _bizSpaced([for (final it in _items) _logRow(context, it)]),
          if (_items.length < _total)
            TextButton(
              onPressed: _loading ? null : () => unawaited(_load()),
              child: Text(_loading ? '加载中…' : '更多', style: _sans(context, size: 13, weight: FontWeight.w600, color: _kDeep)),
            ),
        ],
      ],
    );
  }

  Widget _logRow(BuildContext context, Map<String, dynamic> it) {
    final action = _s(it['action']);
    final how = _s(it['how']);
    final tone = switch (action) {
      '撤销编号' => _Tone.coral,
      '重新同步' => _Tone.copper,
      _ => _Tone.purple,
    };
    final code = _s(it['code']);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _bg(context, Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _ln(context, _kEdge), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(_s(it['operator']), style: _sans(context, size: 13.5, weight: FontWeight.w700)),
              const SizedBox(width: 8),
              _tag(context, how.isEmpty ? action : '$action · $how', tone),
              const Spacer(),
              Text(_s(it['time']), style: LhTypography.mono(context: context, size: 11.5, color: _fg(context, _kMute))),
            ],
          ),
          const SizedBox(height: 6),
          Text(code.isEmpty ? _s(it['product']) : '${_s(it['product'])} · $code', style: _sans(context, size: 13)),
          const SizedBox(height: 2),
          Text('${_s(it['proposal'])} · ${_s(it['platformName'])}', style: _sans(context, size: 11.5, color: _kInk2)),
        ],
      ),
    );
  }
}
