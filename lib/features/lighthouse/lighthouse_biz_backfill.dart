part of 'lighthouse_biz.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 › 业务 › 提案回填（2026-12-21）
//
//   子平台的产品由人工建好，回填人在这里填子平台产品 ID 和编码：填编号 → 检查 → 完成。
//   业务首页最上面一张卡：待填编号 / 同步失败 / 今日完成 + 按提案列出要处理的；
//   点「填编号」进详情页（业务自己的 Navigator 里推）。
//   只有灯塔「谁能看到」里明确开了「提案回填」的人看得到；视角切换时不显示（这是写操作）。
//   数据：lighthouse-go /api/v1/lighthouse/biz/backfill* → business-go。
// ════════════════════════════════════════════════════════════════════════

const kLhBizBackfillModule = 'biz_backfill';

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

// ───────────── 首页卡片 ─────────────

class _BizBackfillCard extends StatefulWidget {
  const _BizBackfillCard({super.key, required this.service, required this.onOpen});

  final LighthouseService service;
  final Future<void> Function(Map<String, dynamic> proposal) onOpen;

  @override
  State<_BizBackfillCard> createState() => _BizBackfillCardState();
}

class _BizBackfillCardState extends State<_BizBackfillCard> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _hidden = false;
  bool _loading = false;
  String _platform = '';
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
      if (_error != null) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            decoration: _cardDeco(context),
            padding: const EdgeInsets.all(14),
            child: _inlineError(context, _error!, reload),
          ),
        );
      }
      return const SizedBox.shrink();
    }
    final summary = _map(data['summary']);
    final platforms = _list(data['platforms']);
    final proposals = _list(data['proposals']);
    final pending = _i(summary['pending']) ?? 0;
    final failed = _i(summary['failed']) ?? 0;
    final shown = _showAll ? proposals : proposals.take(5).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
      decoration: _cardDeco(context),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('提案回填', style: _sans(context, size: 15, weight: FontWeight.w700)),
              const Spacer(),
              if (_loading)
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: _kPurple)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _BackfillStat(label: '待填编号', value: pending, fg: _kCopper, bg: _kCopperSoft),
              const SizedBox(width: 8),
              _BackfillStat(label: '同步失败', value: failed, fg: _kCoral, bg: _kCoralSoft),
              const SizedBox(width: 8),
              _BackfillStat(label: '今日完成', value: _i(summary['todayDone']) ?? 0, fg: _kDeep, bg: _kLavender),
            ],
          ),
          if (platforms.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _backfillChip(context, '全部', _platform.isEmpty, () => _pick('')),
                  for (final p in platforms)
                    _backfillChip(context, _s(p['name']), _platform == _s(p['code']), () => _pick(_s(p['code']))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (proposals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('都填完了', textAlign: TextAlign.center, style: _sans(context, size: 12.5, color: _kInk2)),
            )
          else
            _bizSpaced([
              for (var i = 0; i < shown.length; i++) _proposalRow(context, shown[i], i),
            ]),
          if (!_showAll && proposals.length > shown.length)
            TextButton(
              onPressed: () => setState(() => _showAll = true),
              child: Text('全部 ${proposals.length} 个提案', style: _sans(context, size: 12.5, weight: FontWeight.w600, color: _kDeep)),
            ),
        ],
      ),
      ),
    );
  }

  Widget _proposalRow(BuildContext context, Map<String, dynamic> p, int index) {
    final pending = _i(p['pending']) ?? 0;
    final failed = _i(p['failed']) ?? 0;
    final label = failed > 0 && pending == 0 ? '处理失败（$failed）' : '填编号（$pending）';
    Future<void> open() async {
      await widget.onOpen(p);
      if (mounted) unawaited(reload());
    }

    return _tapCard(
      context,
      label: '${_s(p['name'])}，$label',
      onTap: () => unawaited(open()),
      child: Row(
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
                  children: [
                    _tag(context, _s(p['platformName']), _Tone.purple),
                    if (failed > 0) _tag(context, '同步失败 $failed', _Tone.coral),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _bg(context, failed > 0 && pending == 0 ? _kCoralSoft : _kPurple),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style: _sans(context, size: 12.5, weight: FontWeight.w600, color: failed > 0 && pending == 0 ? _kCoral : Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackfillStat extends StatelessWidget {
  const _BackfillStat({required this.label, required this.value, required this.fg, required this.bg});

  final String label;
  final int value;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
        decoration: BoxDecoration(color: _bg(context, bg), borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _sans(context, size: 11, color: fg)),
            const SizedBox(height: 2),
            Text('$value', style: _num(context, size: 20, color: fg)),
          ],
        ),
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

// ───────────── 详情：填编号 → 检查 → 完成 ─────────────

class LighthouseBizBackfillPage extends StatefulWidget {
  const LighthouseBizBackfillPage({super.key, required this.service, required this.proposal});

  final LighthouseService service;
  final Map<String, dynamic> proposal;

  @override
  State<LighthouseBizBackfillPage> createState() => _BizBackfillPageState();
}

class _BizBackfillPageState extends State<LighthouseBizBackfillPage> {
  late Map<String, dynamic> _proposal = widget.proposal;
  int _step = 0; // 0 填编号 / 1 检查 / 2 完成
  bool _busy = false;
  List<Map<String, dynamic>> _checked = const [];
  int _done = 0;
  final Map<String, TextEditingController> _ids = {};
  final Map<String, TextEditingController> _codes = {};
  final Map<String, String> _kinds = {};

  String get _code => _s(_proposal['code']);
  String get _platform => _s(_proposal['platform']);
  List<Map<String, dynamic>> get _products => _list(_proposal['products']);
  List<Map<String, dynamic>> get _pending => _products.where((p) => _s(p['status']) == 'pending').toList();

  @override
  void dispose() {
    for (final c in [..._ids.values, ..._codes.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Map<String, TextEditingController> m, String id) => m.putIfAbsent(id, TextEditingController.new);

  void _toast(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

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
          'kind': _kinds[_s(p['id'])] ?? 'new',
          if (withExpected) 'expected': _s(byId[_s(p['id'])]?['expected']),
        },
    ];
  }

  Future<void> _check() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = await widget.service.bizBackfillAction('check', {'proposalCode': _code, 'platform': _platform, 'rows': _rows()});
      if (!mounted) return;
      setState(() {
        _checked = _list(data['rows']);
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
      final rows = _rows(withExpected: true).where((r) => _s(r['expected']).isNotEmpty).toList();
      final data = await widget.service.bizBackfillAction('submit', {'proposalCode': _code, 'platform': _platform, 'rows': rows});
      if (!mounted) return;
      final result = _list(data['rows']);
      setState(() {
        _done = _i(data['done']) ?? 0;
        _checked = result.where((r) => _s(r['result']) != 'done').toList();
        _step = 2;
      });
      await _reload();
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

  @override
  Widget build(BuildContext context) {
    final title = _s(_proposal['name']).isEmpty ? _code : _s(_proposal['name']);
    final body = switch (_step) {
      0 => _fillStep(context),
      1 => _checkStep(context),
      _ => _doneStep(context),
    };
    return _bizSubPage(
      context,
      title: '提案回填',
      onRefresh: _reload,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text('$title · ${_s(_proposal['platformName'])}', style: _sans(context, size: 17, weight: FontWeight.w700)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _steps(context),
        const SizedBox(height: 14),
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

  // ── 1 填编号 ──

  List<Widget> _fillStep(BuildContext context) {
    final pending = _pending;
    final submitted = _products.where((p) => _s(p['status']) != 'pending').toList();
    return [
      if (pending.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text('都填完了', textAlign: TextAlign.center, style: _sans(context, size: 13, color: _kInk2)),
        )
      else
        _bizSpaced([for (final p in pending) _fillCard(context, p)], gap: 10),
      if (pending.isNotEmpty) ...[
        const SizedBox(height: 14),
        _primaryButton(context, '下一步：检查', _busy ? null : _check),
      ],
      if (submitted.isNotEmpty) ...[
        _bizSection(context, '已提交', count: submitted.length),
        _bizSpaced([for (final p in submitted) _statusRow(context, p)]),
      ],
    ];
  }

  Widget _fillCard(BuildContext context, Map<String, dynamic> p) {
    final id = _s(p['id']);
    final kind = _kinds[id] ?? 'new';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _bg(context, Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _ln(context, _kEdge), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_s(p['name']), style: _sans(context, size: 14, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          _field(context, _ctl(_ids, id), '子平台产品 ID'),
          const SizedBox(height: 8),
          _field(context, _ctl(_codes, id), '子平台编码'),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('子平台上是', style: _sans(context, size: 12.5, color: _kInk2)),
              const SizedBox(width: 10),
              _backfillChip(context, '新建', kind == 'new', () => setState(() => _kinds[id] = 'new')),
              _backfillChip(context, '已有', kind == 'existing', () => setState(() => _kinds[id] = 'existing')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, TextEditingController c, String label) {
    return TextField(
      controller: c,
      style: _sans(context, size: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: _sans(context, size: 13, color: _kInk2),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _ln(context, _kEdge)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _fg(context, _kPurple), width: 1.4),
        ),
      ),
    );
  }

  // ── 2 检查 ──

  List<Widget> _checkStep(BuildContext context) {
    final ready = _checked.where((r) => const {'ok', 'merge'}.contains(_s(r['result']))).length;
    return [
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
    final (text, tone) = switch (_s(r['result'])) {
      'ok' => ('可提交', _Tone.purple),
      'merge' => ('可提交 · 关联原产品', _Tone.purple),
      'skip' => ('未填，不提交', _Tone.grey),
      'done' => ('已提交', _Tone.purple),
      _ => (_s(r['message']).isEmpty ? '不能提交' : _s(r['message']), _Tone.coral),
    };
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
        ],
      ),
    );
  }

  // ── 3 完成 ──

  List<Widget> _doneStep(BuildContext context) {
    final failedRows = _checked.where((r) => _s(r['result']) == 'error').toList();
    return [
      Text('提交成功 $_done 个', style: _sans(context, size: 15, weight: FontWeight.w700)),
      if (failedRows.isNotEmpty) ...[
        _bizSection(context, '没提交成功', count: failedRows.length),
        _bizSpaced([for (final r in failedRows) _resultRow(context, r)]),
      ],
      _bizSection(context, '产品', count: _products.length),
      _bizSpaced([for (final p in _products) _statusRow(context, p)]),
      if (_pending.isNotEmpty) ...[
        const SizedBox(height: 14),
        _primaryButton(context, '继续填编号', _busy
            ? null
            : () => setState(() {
                  _checked = const [];
                  _step = 0;
                })),
      ],
    ];
  }

  Widget _statusRow(BuildContext context, Map<String, dynamic> p) {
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
          const SizedBox(width: 6),
          if (status == 'effective')
            _smallButton(context, '撤销编号', _busy ? null : () => unawaited(_undo(p)))
          else if (status == 'failed')
            _smallButton(context, '重新同步', _busy ? null : () => unawaited(_act('resync', p, '已重新同步')), danger: true)
          else if (_step == 2)
            _smallButton(context, '填编号', _busy
                ? null
                : () => setState(() {
                      _checked = const [];
                      _step = 0;
                    })),
        ],
      ),
    );
  }

  Widget _primaryButton(BuildContext context, String text, VoidCallback? onPressed) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _fg(context, _kPurple),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onPressed,
        child: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(text, style: _sans(context, size: 14.5, weight: FontWeight.w600, color: Colors.white)),
      ),
    );
  }

  Widget _secondaryButton(BuildContext context, String text, VoidCallback? onPressed) {
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: _ln(context, _kEdge)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onPressed,
        child: Text(text, style: _sans(context, size: 14, weight: FontWeight.w600, color: _kInk2)),
      ),
    );
  }

  Widget _smallButton(BuildContext context, String text, VoidCallback? onPressed, {bool danger = false}) {
    return SizedBox(
      height: 36,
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
