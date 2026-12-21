import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_theme.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 › 权限 › 人员页 ·「加放行 / 加屏蔽」（2026-12-21，原型「E 加放行」）
//
//   1 哪个标签（产品 / 供给 / 渠道）→ 2 哪个产品（可细到三级，可不限）→ 3 哪些省（多选，可一键选他规则里的省，
//   不选 = 不限）→ 4 到什么时候 → 先看「放行后 / 屏蔽后」再确认。
//   放行、在标签卡里加的屏蔽只管选的那个标签；「三个标签都屏蔽」只能在人员页的「屏蔽」卡里加。
//   返回要写的例外（/lighthouse/visibility/override 的 items），调用方负责保存。
// ═════════════════════════════════════════════════════════════════════════════

const kLhPermTabs = ['product', 'supply', 'channel'];
const kLhPermTabNo = {'product': '一', 'supply': '二', 'channel': '三'};
const kLhPermTabName = {'product': '产品', 'supply': '供给', 'channel': '渠道'};

String lhPermTabLabel(String key) => '标签${kLhPermTabNo[key] ?? ''} ${kLhPermTabName[key] ?? key}';

/// 打开「加放行 / 加屏蔽」。[tabOn] / [tabScope]：各标签开没开、数据范围（rules / rows / all）。
Future<List<Map<String, dynamic>>?> showLhPermRowEditor(
  BuildContext context, {
  required Map<String, dynamic> user,
  required bool deny,
  required Map<String, bool> tabOn,
  required Map<String, String> tabScope,
  List<Map<String, dynamic>> extraRules = const [],
  String tab = 'product',
  bool allTabs = false,
}) {
  return showModalBottomSheet<List<Map<String, dynamic>>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface),
    builder: (_) => _LhPermRowEditor(
      user: user,
      deny: deny,
      tabOn: tabOn,
      tabScope: tabScope,
      extraRules: extraRules,
      initialTab: tab,
      initialAllTabs: allTabs,
    ),
  );
}

class _LhPermRowEditor extends StatefulWidget {
  const _LhPermRowEditor({
    required this.user,
    required this.deny,
    required this.tabOn,
    required this.tabScope,
    required this.extraRules,
    required this.initialTab,
    required this.initialAllTabs,
  });

  final Map<String, dynamic> user;
  final bool deny;
  final Map<String, bool> tabOn;
  final Map<String, String> tabScope;
  final List<Map<String, dynamic>> extraRules;
  final String initialTab;
  final bool initialAllTabs;

  @override
  State<_LhPermRowEditor> createState() => _LhPermRowEditorState();
}

class _LhPermRowEditorState extends State<_LhPermRowEditor> {
  late String _tab = kLhPermTabs.contains(widget.initialTab) ? widget.initialTab : 'product';
  late final bool _allTabs = widget.deny && widget.initialAllTabs;
  String? _product; // null = 不限产品
  String _l3 = ''; // '' = 整个产品
  final Set<String> _provinces = <String>{};
  String _term = 'forever'; // forever | 1m | 3m | date
  String _date = '';
  final TextEditingController _q = TextEditingController();
  bool _pickingProduct = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: DunesColors.resolve(context, color), weight: w, height: height);

  Color _bg(Color c) => DunesColors.resolve(context, c, role: DunesColorRole.surface);

  List<Map<String, dynamic>> _list(Object? raw) =>
      raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get _products => _list(widget.user['products']);

  List<String> get _l3s {
    for (final p in _products) {
      if (p['product'] == _product) return [for (final x in (p['l3s'] as List? ?? const [])) '$x'];
    }
    return const [];
  }

  /// 他规则里出现过的省（规则里一个格子可能写了多个省）。
  List<String> get _ruleProvinces {
    final out = <String>[];
    for (final r in [..._list(widget.user['rules']), ...widget.extraRules]) {
      if (r['active'] == false || r['enabled'] == false) continue;
      final raw = (r['province'] ?? '').toString();
      for (final p in raw.split(RegExp(r'[,，、;；\s]+'))) {
        final v = p.trim();
        if (v.isNotEmpty && !out.contains(v)) out.add(v);
      }
    }
    return out;
  }

  List<String> get _allProvinces {
    final out = [..._ruleProvinces];
    for (final p in _list(widget.user['provinces'])) {
      final v = (p['province'] ?? '').toString().trim();
      if (v.isNotEmpty && !out.contains(v)) out.add(v);
    }
    return out;
  }

  String _short(String raw) {
    var s = raw.trim();
    for (final suf in const ['壮族自治区', '回族自治区', '维吾尔自治区', '自治区', '省', '市']) {
      if (s.endsWith(suf) && s.length > suf.length) return s.substring(0, s.length - suf.length);
    }
    return s;
  }

  String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get _validTo {
    final now = DateTime.now();
    return switch (_term) {
      '1m' => _ymd(DateTime(now.year, now.month + 1, now.day)),
      '3m' => _ymd(DateTime(now.year, now.month + 3, now.day)),
      'date' => _date,
      _ => '',
    };
  }

  String get _what {
    final prod = _product == null ? '全部产品' : (_l3.isEmpty ? _product! : '${_product!} › $_l3');
    if (_provinces.isEmpty) return '全部省的$prod';
    final names = _provinces.map(_short).toList();
    final provs = names.length > 4 ? '${names.take(4).join('、')} 等 ${names.length} 个省' : names.join('、');
    return '$provs的$prod';
  }

  int get _count => _provinces.isEmpty ? 1 : _provinces.length;

  bool get _blocked => (_product == null && _provinces.isEmpty) || (!widget.deny && widget.tabOn[_tab] != true) || (_term == 'date' && _date.isEmpty);

  List<Map<String, dynamic>> _items() {
    final uid = (widget.user['userId'] as num?)?.toInt() ?? 0;
    final module = widget.deny && _allTabs ? (_product == null ? 'supply' : 'product') : _tab;
    return [
      for (final prov in _provinces.isEmpty ? const [''] : _provinces.toList())
        {
          'userId': uid,
          'module': module,
          'product': _product ?? '',
          'productL3': _product == null ? '' : _l3,
          'province': prov,
          'enabled': !widget.deny,
          'validTo': _validTo,
          'reset': false,
          // 屏蔽：只屏蔽本标签带 tabOnly；三个标签都屏蔽写一个空的细项（覆盖掉以前的「只屏蔽本标签」）。
          if (widget.deny) 'access': _allTabs ? <String, dynamic>{} : <String, dynamic>{'tabOnly': true},
        },
    ];
  }

  Widget _seg<T>(List<(T, String)> opts, T current, ValueChanged<T> onPick) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(color: _bg(const Color(0xFFF1EEF6)), borderRadius: BorderRadius.circular(8)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final o in opts)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onPick(o.$1),
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: current == o.$1 ? _bg(Colors.white) : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(o.$2,
                  style: _s(12.5, current == o.$1 ? const Color(0xFF4B3580) : const Color(0xFF4A4360),
                      w: current == o.$1 ? FontWeight.w700 : FontWeight.w400)),
            ),
          ),
      ],
    ),
  );

  Widget _pill(String text, bool on, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 30),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _bg(on ? const Color(0xFFECE6F8) : const Color(0xFFF4F2F7)),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(on ? '✓ $text' : text,
          style: _s(12.5, on ? const Color(0xFF4B3580) : const Color(0xFF4A4360), w: on ? FontWeight.w600 : FontWeight.w400)),
    ),
  );

  Widget _step(String title, Widget body, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text(title, style: _s(13.5, LhColors.ink, w: FontWeight.w700))),
          ?trailing,
        ]),
        const SizedBox(height: 7),
        body,
      ],
    ),
  );

  Widget _productStep() {
    if (_product != null && !_pickingProduct) {
      final l3s = _l3s;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: DunesColors.resolve(context, const Color(0xFFE7E3EF), role: DunesColorRole.border)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              Expanded(child: Text(_product!, style: _s(13.5, LhColors.ink, w: FontWeight.w600))),
              GestureDetector(
                onTap: () => setState(() => _pickingProduct = true),
                child: Text('换', style: _s(13, LhColors.purple, w: FontWeight.w600)),
              ),
            ]),
          ),
          if (l3s.isNotEmpty) ...[
            const SizedBox(height: 7),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _pill('整个产品', _l3.isEmpty, () => setState(() => _l3 = '')),
              for (final x in l3s) _pill(x, _l3 == x, () => setState(() => _l3 = x)),
            ]),
          ],
        ],
      );
    }
    final q = _q.text.trim();
    final matches = _products.where((p) => q.isEmpty || (p['product'] ?? '').toString().contains(q)).take(40).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 6, children: [
          _pill('不限产品', _product == null, () => setState(() {
            _product = null;
            _l3 = '';
            _pickingProduct = false;
          })),
        ]),
        const SizedBox(height: 7),
        TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: '搜产品',
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final p in matches)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text((p['product'] ?? '').toString(), style: _s(13.5, LhColors.ink)),
                  subtitle: (p['group'] ?? '').toString().isEmpty ? null : Text((p['group'] ?? '').toString(), style: _s(11.5, LhColors.mute2)),
                  onTap: () => setState(() {
                    _product = (p['product'] ?? '').toString();
                    _l3 = '';
                    _pickingProduct = false;
                    _q.clear();
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? DateTime(now.year, now.month + 1, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 3),
    );
    if (d != null && mounted) {
      setState(() {
        _term = 'date';
        _date = _ymd(d);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.user['userName'] ?? '').toString();
    final ruleProvs = _ruleProvinces;
    final provs = _allProvinces;
    final scope = widget.tabScope[_tab] ?? 'rules';
    final tabNo = kLhPermTabNo[_tab] ?? '';
    final others = [for (final k in kLhPermTabs) if (k != _tab) '标签${kLhPermTabNo[k]}'].join('、');
    final lines = <(String, Color)>[];
    if (!widget.deny) {
      lines.add(('标签$tabNo能看到$_what', LhColors.ink));
      lines.add(('$others不变', LhColors.ink2));
      if (widget.tabOn[_tab] != true) lines.add(('标签$tabNo现在没开，先在人员页打开标签$tabNo', const Color(0xFF9A3B22)));
      if (scope == 'all') lines.add(('标签$tabNo已经看全部数据，这条放行暂时不起作用', const Color(0xFFB5651D)));
    } else if (_allTabs) {
      lines.add(('三个标签都看不到$_what', LhColors.ink));
      lines.add(('主 Hero、AI、导出也看不到', LhColors.ink2));
    } else {
      lines.add(('标签$tabNo看不到$_what', LhColors.ink));
      lines.add(('$others不变；主 Hero、AI、导出按最严，也看不到', LhColors.ink2));
    }
    final verb = widget.deny ? '屏蔽' : '放行';
    var n = 0;
    String no(String t) => '${++n} $t';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                    widget.deny ? (_allTabs ? '三个标签都屏蔽 · $name' : '只屏蔽本标签 · $name') : '加放行 · $name',
                    style: _s(16, LhColors.ink, w: FontWeight.w700),
                  ),
                ),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
              ]),
              if (!_allTabs)
                _step(no('哪个标签'),
                    _seg<String>([for (final k in kLhPermTabs) (k, lhPermTabLabel(k))], _tab, (v) => setState(() => _tab = v))),
              _step(no('哪个产品'), _productStep()),
              _step(
                no('哪些省'),
                provs.isEmpty
                    ? Text('没有省份目录', style: _s(12.5, LhColors.mute2))
                    : Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final p in provs)
                          _pill(_short(p), _provinces.contains(p), () => setState(() {
                            if (!_provinces.remove(p)) _provinces.add(p);
                          })),
                      ]),
                trailing: ruleProvs.isEmpty
                    ? null
                    : GestureDetector(
                        onTap: () => setState(() {
                          _provinces
                            ..clear()
                            ..addAll(ruleProvs);
                        }),
                        child: Text('选他规则里的 ${ruleProvs.length} 个省', style: _s(12.5, LhColors.purple, w: FontWeight.w600)),
                      ),
              ),
              if (_provinces.isEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('不选 = 全部省', style: _s(11.5, LhColors.mute2))),
              _step(
                no('到什么时候'),
                Row(children: [
                  _seg<String>(const [('forever', '永久'), ('1m', '1 个月'), ('3m', '3 个月')], _term, (v) => setState(() => _term = v)),
                  const SizedBox(width: 8),
                  _pill(_term == 'date' && _date.isNotEmpty ? '至 $_date' : '选日期', _term == 'date', _pickDate),
                ]),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _bg(widget.deny ? const Color(0xFFFBEDE8) : const Color(0xFFF0ECF6)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$verb后', style: _s(13, widget.deny ? const Color(0xFF9A3B22) : const Color(0xFF4B3580), w: FontWeight.w700)),
                    const SizedBox(height: 4),
                    for (final l in lines)
                      Padding(padding: const EdgeInsets.only(top: 2), child: Text(l.$1, style: _s(13, l.$2, height: 1.4))),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: _blocked ? null : () => Navigator.of(context).pop(_items()),
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.deny ? const Color(0xFF9A3B22) : LhColors.purple,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('加 $_count 条$verb', style: _s(14.5, Colors.white, w: FontWeight.w600)),
                ),
              ),
              if (_product == null && _provinces.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('至少选一个产品或一个省', textAlign: TextAlign.center, style: _s(12, LhColors.mute2)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
