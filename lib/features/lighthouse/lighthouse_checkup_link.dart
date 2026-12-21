part of 'lighthouse_checkup.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 · 体检关联提案 + 推送给负责人（2026-12-21，原型「A 体检 · 关联提案 / B 推送给负责人 / C 推送之后」）
//
//   体检里点开一个要处理的项目：
//     · 关联提案：今天这个项目有动静的渠道产品挂在哪个提案上、产品同步到数商没有；
//       同项目别的提案没同步好也列出来（还没开始核销的先提醒）。
//     · 「推送给负责人」：只有灯塔权限里开了「体检推送」的人看得到。默认勾提案发起人、结算配置 / 审核，
//       有待回填的再加回填的人；消息可以改；发到沙丘 IM（灯塔机器人）。
//     · 推送之后：显示几点、谁推的、发给了谁；产品同步好了这里自动变绿。
//   数据：lighthouse-go /lighthouse/checkup/link|push|people。
// ═════════════════════════════════════════════════════════════════════════════

const Color _kPurple = Color(0xFF6A4FA0);

class _LhLinkPerson {
  _LhLinkPerson({required this.userId, required this.name, required this.role, required this.checked});
  final int userId;
  final String name;
  final String role;
  bool checked;
}

class LhCheckupLinkBlock extends StatefulWidget {
  const LhCheckupLinkBlock({
    super.key,
    required this.service,
    required this.date,
    required this.product,
    required this.project,
    required this.checkupProject,
  });

  final LighthouseService service;
  final String date;
  final String product;
  final String project;
  final LhCheckupProject checkupProject;

  @override
  State<LhCheckupLinkBlock> createState() => _LhCheckupLinkBlockState();
}

class _LhCheckupLinkBlockState extends State<LhCheckupLinkBlock> {
  Map<String, dynamic>? _data;
  String _error = '';
  bool _loading = true;
  final Set<String> _showProducts = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final losingProvinces = [
        for (final pt in widget.checkupProject.parts)
          if (pt.dim == 'province' && pt.diff < 0 && pt.name.trim().isNotEmpty) pt.name.trim(),
      ];
      final d = await widget.service.fetchCheckupLink(
        widget.date,
        widget.product,
        widget.project,
        provinces: losingProvinces,
      );
      if (!mounted) return;
      setState(() => _data = d);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: color, weight: w, height: height);

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) => DunesColors.resolve(context, x, role: role);

  void _toast(String msg) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));

  List<Map<String, dynamic>> _list(Object? raw) => [
    for (final e in (raw is List ? raw : const [])) if (e is Map) Map<String, dynamic>.from(e),
  ];

  @override
  Widget build(BuildContext context) {
    final divider = Container(height: 1, margin: const EdgeInsets.only(top: 9, bottom: 8), color: _c(const Color(0xFFEEEBF4), role: DunesColorRole.border));
    if (_loading && _data == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [divider, Text('正在找关联提案…', style: _s(11, LhColors.mute2))],
      );
    }
    if (_data == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          divider,
          Row(
            children: [
              Expanded(child: Text(_error.isEmpty ? '关联提案没加载出来' : _error, style: _s(11, _kAmber))),
              _textButton('重试', _load),
            ],
          ),
        ],
      );
    }
    final d = _data!;
    final proposals = _list(d['proposals']);
    final loose = _list(d['loose']);
    final projectPeople = _list(d['people']);
    final projectPushes = _list(d['pushes']);
    final canPush = d['canPush'] == true;
    final err = (d['error'] ?? '').toString();
    final hitCount = proposals.where((p) => p['hit'] == true).length;
    final hasProposalPush = proposals.any((p) => ((p['problem'] as num?)?.toInt() ?? 0) > 0 || _num(p['fakeLoss']) < 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        divider,
        Row(
          children: [
            Text('关联提案', style: _s(12, LhColors.ink, w: FontWeight.w700)),
            const SizedBox(width: 6),
            if (proposals.isNotEmpty)
              Text(hitCount > 0 ? '今天有核销的 $hitCount 个' : '共 ${proposals.length} 个', style: _s(10.5, LhColors.mute2)),
            const Spacer(),
            if (_loading)
              const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6))
            else
              _textButton('刷新', _load),
          ],
        ),
        const SizedBox(height: 5),
        if (err.isNotEmpty) Text(err, style: _s(11, _kAmber)),
        if (proposals.isEmpty && loose.isEmpty && err.isEmpty) Text('今天这个项目没找到关联提案', style: _s(11, LhColors.mute2)),
        for (final p in proposals) ...[
          _proposalCard(p, canPush),
          const SizedBox(height: 6),
        ],
        if (loose.isNotEmpty) ...[
          _looseCard(loose),
          const SizedBox(height: 6),
        ],
        if (projectPushes.isNotEmpty) ...[
          const SizedBox(height: 6),
          _pushRecord(projectPushes.first, projectPushes.length),
        ],
        if (canPush && !hasProposalPush) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: projectPushes.isEmpty
                ? FilledButton(
                    onPressed: () => _openProjectPush(projectPeople),
                    style: FilledButton.styleFrom(
                      backgroundColor: _c(LhColors.purple),
                      textStyle: _s(12.5, Colors.white, w: FontWeight.w600),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('推送给负责人'),
                  )
                : OutlinedButton(
                    onPressed: () => _openProjectPush(projectPeople),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _c(LhColors.purple),
                      side: BorderSide(color: _c(LhColors.purple), width: 1.1),
                      textStyle: _s(12.5, LhColors.purple, w: FontWeight.w600),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('再提醒一次'),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _textButton(String text, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(text, style: _s(11, LhColors.purple, w: FontWeight.w600)),
    ),
  );

  Widget _chip(String text, Color fg, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(color: _c(bg, role: DunesColorRole.surface), borderRadius: BorderRadius.circular(5)),
    child: Text(text, style: _s(10.5, fg, w: FontWeight.w600)),
  );

  Widget _proposalCard(Map<String, dynamic> p, bool canPush) {
    final code = (p['code'] ?? '').toString();
    final name = (p['name'] ?? code).toString();
    final problem = (p['problem'] as num?)?.toInt() ?? 0;
    final fakeLoss = _num(p['fakeLoss']);
    final hit = p['hit'] == true;
    final pushes = _list(p['pushes']);
    final products = _list(p['products']);
    final stage = (p['stageLabel'] ?? '').toString();
    final creator = (p['createdByName'] ?? '').toString();
    final createdAt = (p['createdAt'] ?? '').toString();
    final bad = problem > 0 || fakeLoss < 0;
    // 红：在亏 / 有问题且今天有核销；黄：还没核销但没同步好；绿：都好了。
    final Color fg = !bad ? _kGreen : (hit ? _kRed : _kAmber);
    final Color bg = !bad ? const Color(0xFFE9F5EE) : (hit ? const Color(0xFFFDF1EC) : const Color(0xFFFBF3E2));
    final meta = [code, if (creator.isNotEmpty) '发起人 $creator', if (createdAt.isNotEmpty) createdAt].join(' · ');
    final open = _showProducts.contains(code);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFFBF9FE), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _c(bad && hit ? const Color(0xFFC2AEE7) : const Color(0xFFE7E2F0), role: DunesColorRole.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(name, style: _s(12.5, LhColors.ink, w: FontWeight.w700))),
              if (stage.isNotEmpty) ...[const SizedBox(width: 6), _chip(stage, _kPurple, const Color(0xFFF0ECF6))],
            ],
          ),
          const SizedBox(height: 2),
          Text(meta, style: _s(10.5, LhColors.mute2)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(color: _c(bg, role: DunesColorRole.surface), borderRadius: BorderRadius.circular(7)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((p['issue'] ?? '').toString(), style: _s(12, fg, w: FontWeight.w700)),
                if ((p['detail'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text((p['detail'] ?? '').toString(), style: _s(11.5, LhColors.ink2, height: 1.4)),
                ],
                if (fakeLoss < 0) ...[
                  const SizedBox(height: 2),
                  Text('账面利润少算 ${lhCheckupWan(-fakeLoss)}', style: _s(11.5, _kRed, w: FontWeight.w600)),
                ],
              ],
            ),
          ),
          if (pushes.isNotEmpty) ...[
            const SizedBox(height: 6),
            _pushRecord(pushes.first, pushes.length),
          ],
          if (products.isNotEmpty) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: _textButton(open ? '收起产品' : '看产品（${products.length}）', () {
                setState(() => open ? _showProducts.remove(code) : _showProducts.add(code));
              }),
            ),
            if (open)
              for (final x in products) _productRow(x),
          ],
          if (canPush && bad) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: pushes.isEmpty
                  ? FilledButton(
                      onPressed: () => _openPush(p),
                      style: FilledButton.styleFrom(
                        backgroundColor: _c(LhColors.purple),
                        textStyle: _s(12.5, Colors.white, w: FontWeight.w600),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('推送给负责人'),
                    )
                  : OutlinedButton(
                      onPressed: () => _openPush(p),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _c(LhColors.purple),
                        side: BorderSide(color: _c(LhColors.purple), width: 1.1),
                        textStyle: _s(12.5, LhColors.purple, w: FontWeight.w600),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('再提醒一次'),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pushRecord(Map<String, dynamic> push, int times) {
    final rs = _list(push['recipients']);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(color: _c(const Color(0xFFF0ECF6), role: DunesColorRole.surface), borderRadius: BorderRadius.circular(7)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(times > 1 ? '已推送 $times 次' : '已推送', style: _s(11.5, _kPurple, w: FontWeight.w700)),
              const SizedBox(width: 6),
              Text('${push['at'] ?? ''} · ${push['byName'] ?? ''}', style: _s(10.5, LhColors.mute2)),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final r in rs)
                r['ok'] == true
                    ? _chip('${r['name']}', _kGreen, const Color(0xFFE7F0E1))
                    : _chip('${r['name']} 没发出去', _kRed, const Color(0xFFFBE3DC)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _productRow(Map<String, dynamic> x) {
    final state = (x['state'] ?? '').toString();
    final ok = state == 'ok';
    final noIncome = x['noIncome'] == true;
    final verify = _num(x['verify']);
    final sub = [
      (x['code'] ?? '').toString(),
      if ((x['province'] ?? '').toString().isNotEmpty) (x['province'] ?? '').toString(),
      if (verify > 0) '核销 ${lhCheckupWan(verify)}',
    ].where((e) => e.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((x['name'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: _s(11.5, LhColors.ink)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(10.5, LhColors.mute2)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          noIncome
              ? _chip('没收入', _kRed, const Color(0xFFFBE3DC))
              : _chip((x['stateText'] ?? '').toString(), ok ? _kGreen : _kAmber, ok ? const Color(0xFFE7F0E1) : const Color(0xFFF8EEDD)),
        ],
      ),
    );
  }

  Widget _looseCard(List<Map<String, dynamic>> loose) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _c(const Color(0xFFE2D8F0), role: DunesColorRole.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('没挂提案的产品 ${loose.length} 个', style: _s(12, LhColors.ink, w: FontWeight.w700)),
          for (final x in loose) _productRow(x),
        ],
      ),
    );
  }

  String _projectPushMessage() {
    final x = widget.checkupProject;
    final b = StringBuffer('【灯塔体检】${widget.product} · ${widget.project}\n');
    b.writeln('异常：${x.issue}（今日利润 ${lhCheckupWan(x.today)}，近 7 天同一时刻 ${lhCheckupWan(x.base)}）');
    if (x.why.trim().isNotEmpty) b.writeln('原因：${x.why.trim()}');
    if (x.tip.trim().isNotEmpty) b.writeln('建议：${x.tip.trim()}');
    b.write('请看一下今天的情况，有进展在沙丘回复一下。');
    return b.toString();
  }

  Future<void> _openProjectPush(List<Map<String, dynamic>> rawPeople) async {
    await _openPush({
      'code': '',
      'name': widget.project,
      'people': rawPeople,
      'message': _projectPushMessage(),
    });
  }

  // ── 推送弹窗 ─────────────────────────────────────────────────────────────

  Future<void> _openPush(Map<String, dynamic> p) async {
    final people = [
      for (final x in _list(p['people']))
        _LhLinkPerson(
          userId: (x['userId'] as num?)?.toInt() ?? 0,
          name: (x['name'] ?? '').toString(),
          role: (x['role'] ?? '').toString(),
          checked: x['checked'] != false,
        ),
    ].where((x) => x.userId > 0).toList();
    final msg = TextEditingController(text: (p['message'] ?? '').toString());
    final sent = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _c(Colors.white, role: DunesColorRole.surface),
      builder: (ctx) => _LhCheckupPushSheet(
        service: widget.service,
        date: widget.date,
        product: widget.product,
        project: widget.project,
        proposal: p,
        people: people,
        message: msg,
      ),
    );
    msg.dispose();
    if (sent == null || !mounted) return;
    final rs = _list(sent['recipients']);
    final ok = rs.where((r) => r['ok'] == true).length;
    _toast(ok == rs.length ? '已发给 $ok 人' : '已发给 $ok 人，${rs.length - ok} 人没发出去');
    _load();
  }
}

class _LhCheckupPushSheet extends StatefulWidget {
  const _LhCheckupPushSheet({
    required this.service,
    required this.date,
    required this.product,
    required this.project,
    required this.proposal,
    required this.people,
    required this.message,
  });

  final LighthouseService service;
  final String date;
  final String product;
  final String project;
  final Map<String, dynamic> proposal;
  final List<_LhLinkPerson> people;
  final TextEditingController message;

  @override
  State<_LhCheckupPushSheet> createState() => _LhCheckupPushSheetState();
}

class _LhCheckupPushSheetState extends State<_LhCheckupPushSheet> {
  late final List<_LhLinkPerson> _people = widget.people;
  bool _sending = false;
  String _error = '';

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: color, weight: w, height: height);

  int get _count => _people.where((p) => p.checked).length;

  Future<void> _add() async {
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _LhCheckupPeopleSearch(service: widget.service),
    );
    if (picked == null || !mounted) return;
    final id = (picked['userId'] as num?)?.toInt() ?? 0;
    if (id <= 0) return;
    setState(() {
      final at = _people.indexWhere((p) => p.userId == id);
      if (at >= 0) {
        _people[at].checked = true;
      } else {
        _people.add(_LhLinkPerson(userId: id, name: (picked['name'] ?? '').toString(), role: (picked['department'] ?? '').toString(), checked: true));
      }
    });
  }

  Future<void> _send() async {
    if (_sending || _count == 0) return;
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      final res = await widget.service.pushCheckup(
        date: widget.date,
        product: widget.product,
        project: widget.project,
        proposalCode: (widget.proposal['code'] ?? '').toString(),
        people: [
          for (final p in _people.where((p) => p.checked)) {'userId': p.userId, 'name': p.name},
        ],
        message: widget.message.text,
      );
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.proposal;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('推送给负责人', style: _s(16, LhColors.ink, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                (p['code'] ?? '').toString().isNotEmpty
                    ? '${p['name'] ?? ''} · ${p['code'] ?? ''}'
                    : '${widget.product} · ${widget.project}',
                style: _s(12, LhColors.mute2),
              ),
              const SizedBox(height: 12),
              Text('发给谁', style: _s(13, LhColors.ink, w: FontWeight.w700)),
              const SizedBox(height: 4),
              if (_people.isEmpty) Text('没找到负责人，请添加', style: _s(12, _kAmber)),
              for (final x in _people)
                CheckboxListTile(
                  value: x.checked,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: LhColors.purple,
                  onChanged: _sending ? null : (v) => setState(() => x.checked = v == true),
                  title: Text(x.name, style: _s(13.5, LhColors.ink, w: FontWeight.w600)),
                  subtitle: x.role.isEmpty ? null : Text(x.role, style: _s(11.5, LhColors.mute2)),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _sending ? null : _add,
                  child: Text('+ 添加人', style: _s(13, LhColors.purple, w: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 6),
              Text('消息', style: _s(13, LhColors.ink, w: FontWeight.w700)),
              const SizedBox(height: 6),
              TextField(
                controller: widget.message,
                enabled: !_sending,
                minLines: 4,
                maxLines: 10,
                maxLength: 1000,
                style: _s(13, LhColors.ink, height: 1.5),
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  contentPadding: const EdgeInsets.all(10),
                ),
              ),
              if (_error.isNotEmpty) Text(_error, style: _s(12, _kRed)),
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _sending || _count == 0 ? null : _send,
                  style: FilledButton.styleFrom(
                    backgroundColor: LhColors.purple,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(_sending ? '发送中…' : '发送给 $_count 人', style: _s(14, Colors.white, w: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LhCheckupPeopleSearch extends StatefulWidget {
  const _LhCheckupPeopleSearch({required this.service});
  final LighthouseService service;

  @override
  State<_LhCheckupPeopleSearch> createState() => _LhCheckupPeopleSearchState();
}

class _LhCheckupPeopleSearchState extends State<_LhCheckupPeopleSearch> {
  final TextEditingController _q = TextEditingController();
  List<Map<String, dynamic>> _found = const [];
  bool _busy = false;
  String _error = '';
  int _seq = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final mine = ++_seq;
    q = q.trim();
    if (q.isEmpty) {
      setState(() => _found = const []);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final list = await widget.service.searchCheckupPeople(q);
      if (mounted && mine == _seq) setState(() => _found = list);
    } catch (e) {
      if (mounted && mine == _seq) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted && mine == _seq) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    TextStyle s(double size, Color color, {FontWeight w = FontWeight.w400}) =>
        LhTypography.sans(context: context, size: size, color: color, weight: w);
    return AlertDialog(
      title: Text('添加人', style: s(16, LhColors.ink, w: FontWeight.w700)),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: '姓名或账号',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                suffixIcon: _busy ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6))) : null,
              ),
            ),
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error, style: s(12, _kRed))),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final u in _found)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text((u['name'] ?? '').toString(), style: s(13.5, LhColors.ink, w: FontWeight.w600)),
                      subtitle: (u['department'] ?? '').toString().isEmpty ? null : Text((u['department'] ?? '').toString(), style: s(11.5, LhColors.mute2)),
                      onTap: () => Navigator.of(context).pop(u),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消'))],
    );
  }
}
