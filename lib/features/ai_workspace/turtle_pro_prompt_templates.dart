import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';

const Color _kPromptAccent = Color(0xFF4F46E5);

class TurtleProPromptTemplate {
  const TurtleProPromptTemplate({
    required this.id,
    required this.title,
    required this.category,
    required this.summary,
    required this.prompt,
    this.tags = const <String>[],
    this.isCustom = false,
  });

  final String id;
  final String title;
  final String category;
  final String summary;
  final String prompt;
  final List<String> tags;
  final bool isCustom;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'category': category,
    'summary': summary,
    'prompt': prompt,
    'tags': tags,
    'isCustom': isCustom,
  };

  factory TurtleProPromptTemplate.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tags'];
    return TurtleProPromptTemplate(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      category: '${json['category'] ?? '我的模板'}',
      summary: '${json['summary'] ?? ''}',
      prompt: '${json['prompt'] ?? ''}',
      tags: rawTags is List
          ? rawTags.map((e) => '$e').where((s) => s.isNotEmpty).toList()
          : const <String>[],
      isCustom: json['isCustom'] == true,
    );
  }
}

const List<String> kTurtleProPromptCategories = <String>[
  '推荐',
  '商业融资',
  '经营汇报',
  '客户提案',
  '产品路演',
  '我的模板',
];

const List<TurtleProPromptTemplate> kBuiltinTurtleProPromptTemplates =
    <TurtleProPromptTemplate>[
      TurtleProPromptTemplate(
        id: 'tpl_ma_bp',
        title: '融资 / 并购商业计划书（BP）',
        category: '商业融资',
        summary: '结论先行：投资亮点、市场空间、商业模式、竞争壁垒、财务与并购协同',
        tags: ['BP', '并购', '融资', '战略'],
        prompt:
            '请按机构投资人/上市公司并购视角组织结构：\n'
            '1）每页采用结论先行（Action Title）标题，避免泛泛而谈；\n'
            '2）核心章节覆盖：项目核心亮点与交易逻辑、行业规模与政策趋势、业务与商业模式、核心壁垒与科技优势、关键财务指标与增长预测、并购协同与估值逻辑；\n'
            '3）所有关键数字须标明口径/期间/来源，无真实数据时留出明确待补占位，禁止编造。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_industry_research',
        title: '行业研究与趋势洞察',
        category: '商业融资',
        summary: '宏观驱动、产业链拆解、竞争格局、标杆玩家与机会判断',
        tags: ['行研', '趋势', '市场规模'],
        prompt:
            '请按专业行业研究报告结构编排：\n'
            '1）覆盖：核心结论摘要、市场规模与增速（标注口径与年份）、政策与技术驱动因素、产业链上下游价值分布、头部竞争格局对比、对我司的机会与切入建议；\n'
            '2）多用对比表、结构图与量化 KPI 卡片，少用大段散文。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_competitor_bench',
        title: '竞品对标与差异化策略',
        category: '商业融资',
        summary: '核心维度矩阵对比、优劣势拆解、差异化打法与防守策略',
        tags: ['竞品', '对标', '差异化'],
        prompt:
            '请按竞品深度对标结构编排：\n'
            '1）围绕产品能力、渠道资源、价格策略、技术壁垒、客户口碑五大维度做结构化矩阵对比；\n'
            '2）提炼我司可放大优势与需补齐短板，并给出可落地的差异化竞争打法。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_quarterly_review',
        title: '季度经营复盘汇报',
        category: '经营汇报',
        summary: '目标达成率、核心指标拆解、差距归因、重点项目进展与下季计划',
        tags: ['复盘', '季度', '经营', 'KPI'],
        prompt:
            '请按高管季度经营复盘口径组织：\n'
            '1）开篇一页总览核心 KPI（收入/利润/毛利/客户数）目标 vs 实际达成率；\n'
            '2）按业务线拆解亮点与未达标项的根因（人/货/场/资源）；\n'
            '3）给出下季度关键战役、责任人、时间节点与所需支持。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_exec_briefing',
        title: '高管战略汇报（金字塔结构）',
        category: '经营汇报',
        summary: '3 分钟看懂：核心结论、3 大支撑论据、风险与决策请求',
        tags: ['高管', '战略', '决策'],
        prompt:
            '面向公司高层决策者，严格遵循金字塔原理：\n'
            '1）第一页内容页直接给出核心结论与待拍板事项；\n'
            '2）每个核心判断配 2–3 条量化证据或真实案例支撑；\n'
            '3）明确列出潜在风险、应对预案及需要管理层协调的资源。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_annual_summary',
        title: '年度总结与来年规划',
        category: '经营汇报',
        summary: '年度里程碑回顾、成果量化、组织沉淀与次年战略目标拆解',
        tags: ['年度', '总结', '规划'],
        prompt:
            '请按年度经营总结与规划逻辑编排：\n'
            '1）回顾年度核心目标达成、关键突破事件与数据亮点；\n'
            '2）客观复盘不足与组织/流程沉淀；\n'
            '3）提出次年核心指标拆解、重点抓手与分季度推进节奏。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_project_status',
        title: '重点项目进度与风险汇报',
        category: '经营汇报',
        summary: '里程碑红黄绿状态、本周交付、卡点清单与协同诉求',
        tags: ['项目', '进度', '周报'],
        prompt:
            '请按 PMO 项目管控口径组织：\n'
            '1）用时间轴/里程碑表格清晰展示各阶段进度与红黄绿健康度；\n'
            '2）突出已完成关键交付物、当前阻塞卡点、责任方与预计解决时间；\n'
            '3）语言简明克制，避免冗余修饰。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_client_proposal',
        title: '客户合作方案提案',
        category: '客户提案',
        summary: '客户痛点洞察、定制解决方案、实施路径、标杆案例与价值回报',
        tags: ['客户', '提案', '运营商', '政企'],
        prompt:
            '请站在客户视角撰写合作方案：\n'
            '1）开篇精准点出客户当前业务痛点与考核指标；\n'
            '2）清晰呈现我司定制方案架构、核心交付物与服务保障机制；\n'
            '3）附上同行业标杆案例、预期 ROI 价值量化与分阶段上线排期。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_bidding_tech',
        title: '招投标技术与服务方案',
        category: '客户提案',
        summary: '需求响应矩阵、总体架构、安全合规、实施团队与 SLA 保障',
        tags: ['投标', '技术方案', 'SLA'],
        prompt:
            '请按政企招投标评审打分逻辑编排：\n'
            '1）紧扣需求点给出逐条响应与技术架构亮点；\n'
            '2）重点覆盖系统高可用、数据安全合规、实施里程碑、运维 SLA 与应急预案；\n'
            '3）表述严谨专业、条理清晰，方便评委快速抓分点。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_product_launch',
        title: '产品发布与对外路演',
        category: '产品路演',
        summary: '行业故事引入、核心痛点、产品 3 大卖点、典型场景与商业价值',
        tags: ['发布', '路演', '产品'],
        prompt:
            '请按对外发布会/路演叙事节奏编排：\n'
            '1）每页只聚焦 1 个核心视觉观点，字数精炼、视觉冲击力强；\n'
            '2）结构依次为：时代背景与用户痛点 → 产品定位与 3 大核心亮点 → 真实使用场景演示 → 客户收益与合作方式。',
      ),
      TurtleProPromptTemplate(
        id: 'tpl_one_pager',
        title: '单页一页纸精做（1P）',
        category: '产品路演',
        summary: 'V6 单页高密度交付：只出 1 页核心结论页，不加封面和尾页',
        tags: ['单页', '1P', '一页纸'],
        prompt:
            '【单页严格交付约束（V6）】仅生成 1 页高信息密度核心页面，不要额外添加封面页、目录页或尾页；\n'
            '页面内部用清晰的 2–3 栏结构化网格呈现：顶部核心结论标题 + 中部核心数据/逻辑拆解 + 底部关键行动或结论收口。',
      ),
    ];

/// Per-account prompt template store (custom templates + recently used ordering).
class TurtleProPromptTemplateStore extends ChangeNotifier {
  TurtleProPromptTemplateStore._();

  static final TurtleProPromptTemplateStore instance =
      TurtleProPromptTemplateStore._();

  static const String _keyPrefix = 'turtle_pro_prompt_templates_v1_';
  static final Random _rng = Random();

  String _scope = '';
  bool _loaded = false;
  final List<TurtleProPromptTemplate> _customTemplates =
      <TurtleProPromptTemplate>[];
  final List<String> _recentIds = <String>[];

  List<TurtleProPromptTemplate> get customTemplates =>
      List<TurtleProPromptTemplate>.unmodifiable(_customTemplates);

  List<TurtleProPromptTemplate> get allTemplates => <TurtleProPromptTemplate>[
    ..._customTemplates,
    ...kBuiltinTurtleProPromptTemplates,
  ];

  List<String> get recentIds => List<String>.unmodifiable(_recentIds);

  Future<void> ensureLoadedForSession(AuthSession session) async {
    final nextScope = '${session.apiBase.trim()}|${session.userId}';
    if (_loaded && _scope == nextScope) return;
    _scope = nextScope;
    _customTemplates.clear();
    _recentIds.clear();
    _loaded = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_keyPrefix$_scope');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final list = decoded['custom'];
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                final t = TurtleProPromptTemplate.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (t.id.isNotEmpty && t.title.isNotEmpty) {
                  _customTemplates.add(t);
                }
              }
            }
          }
          final rec = decoded['recent'];
          if (rec is List) {
            for (final id in rec) {
              final s = '$id'.trim();
              if (s.isNotEmpty && !_recentIds.contains(s)) {
                _recentIds.add(s);
              }
            }
          }
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    if (_scope.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_keyPrefix$_scope',
        jsonEncode(<String, dynamic>{
          'custom': _customTemplates.map((e) => e.toJson()).toList(),
          'recent': _recentIds,
        }),
      );
    } catch (_) {}
  }

  Future<TurtleProPromptTemplate> addCustom({
    required String title,
    required String prompt,
    String summary = '',
    List<String> tags = const <String>[],
  }) async {
    final id =
        'custom_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_${_rng.nextInt(9999)}';
    final cleanSummary = summary.trim().isNotEmpty
        ? summary.trim()
        : prompt.replaceAll(RegExp(r'\s+'), ' ').trim();
    final tpl = TurtleProPromptTemplate(
      id: id,
      title: title.trim(),
      category: '我的模板',
      summary: cleanSummary.length > 48
          ? '${cleanSummary.substring(0, 48)}…'
          : cleanSummary,
      prompt: prompt.trim(),
      tags: tags.isEmpty ? const <String>['自定义'] : tags,
      isCustom: true,
    );
    _customTemplates.insert(0, tpl);
    notifyListeners();
    await _persist();
    return tpl;
  }

  Future<void> deleteCustom(String id) async {
    _customTemplates.removeWhere((e) => e.id == id);
    _recentIds.remove(id);
    notifyListeners();
    await _persist();
  }

  Future<void> recordUsed(String id) async {
    if (id.isEmpty) return;
    _recentIds.remove(id);
    _recentIds.insert(0, id);
    if (_recentIds.length > 8) {
      _recentIds.removeRange(8, _recentIds.length);
    }
    notifyListeners();
    await _persist();
  }
}

/// Opens the searchable, categorized prompt template picker:
/// centered 2-column dialog on desktop, bottom sheet on mobile.
Future<void> showTurtleProPromptPicker({
  required BuildContext context,
  required AuthSession session,
  required TurtleProPromptTemplate? current,
  required ValueChanged<TurtleProPromptTemplate?> onSelect,
}) async {
  FocusScope.of(context).unfocus();
  unawaited(TurtleProPromptTemplateStore.instance.ensureLoadedForSession(session));
  final isDesktop = MediaQuery.sizeOf(context).width >= 680;

  if (!isDesktop) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final mq = MediaQuery.of(sheetCtx);
        final availH = (mq.size.height - mq.viewInsets.bottom - mq.padding.top)
            .clamp(280.0, mq.size.height * 0.88);
        return AnimatedPadding(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: availH),
            child: _TurtleProPromptPickerBody(
              isDesktop: false,
              current: current,
              onSelect: (tpl) {
                onSelect(tpl);
                Navigator.of(sheetCtx).pop();
              },
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
          ),
        );
      },
    );
    return;
  }

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭提示词模板',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (dialogCtx, _, _) {
      final maxH = (MediaQuery.sizeOf(dialogCtx).height * 0.82).clamp(
        420.0,
        640.0,
      );
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 720, maxHeight: maxH),
            child: Material(
              color: Colors.transparent,
              child: _TurtleProPromptPickerBody(
                isDesktop: true,
                current: current,
                onSelect: (tpl) {
                  onSelect(tpl);
                  Navigator.of(dialogCtx).pop();
                },
                onClose: () => Navigator.of(dialogCtx).pop(),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _TurtleProPromptPickerBody extends StatefulWidget {
  const _TurtleProPromptPickerBody({
    required this.isDesktop,
    required this.current,
    required this.onSelect,
    required this.onClose,
  });

  final bool isDesktop;
  final TurtleProPromptTemplate? current;
  final ValueChanged<TurtleProPromptTemplate?> onSelect;
  final VoidCallback onClose;

  @override
  State<_TurtleProPromptPickerBody> createState() =>
      _TurtleProPromptPickerBodyState();
}

class _TurtleProPromptPickerBodyState
    extends State<_TurtleProPromptPickerBody> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();

  String _selectedCategory = '推荐';
  String _query = '';
  bool _creatingCustom = false;
  bool _savingCustom = false;
  String? _formError;

  static const List<({String label, String snippet})> _quickSnippets = [
    (label: '+ 结论先行', snippet: '每页采用结论先行（Action Title）标题，避免泛泛而谈；'),
    (label: '+ 数据口径', snippet: '所有关键数字须标明口径、期间与来源，无真实数据时留待补占位，禁止编造；'),
    (label: '+ 风险与对策', snippet: '明确列出核心风险点、应对预案与所需协同资源；'),
    (label: '+ 行动项清单', snippet: '结尾给出可执行行动项清单（明确负责人与时间节点）；'),
    (label: '+ 单页 1P', snippet: '【单页严格交付约束（V6）】仅生成 1 页核心页面，不加封面和尾页；'),
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    _titleCtrl.dispose();
    _promptCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  void _enterCreateMode() {
    _titleCtrl.clear();
    _promptCtrl.clear();
    _tagsCtrl.clear();
    setState(() {
      _creatingCustom = true;
      _formError = null;
    });
  }

  void _appendSnippet(String snippet) {
    final cur = _promptCtrl.text.trimRight();
    final next = cur.isEmpty ? snippet : '$cur\n$snippet';
    _promptCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() => _formError = null);
  }

  Future<void> _saveCustomTemplate({required bool useImmediately}) async {
    if (_savingCustom) return;
    final title = _titleCtrl.text.trim();
    final prompt = _promptCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = '请先填写模板名称');
      return;
    }
    if (prompt.isEmpty) {
      setState(() => _formError = '请填写提示词内容（结构、受众或口径要求）');
      return;
    }
    final tags = _tagsCtrl.text
        .split(RegExp(r'[,，、\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(4)
        .toList(growable: false);

    setState(() {
      _savingCustom = true;
      _formError = null;
    });
    try {
      final saved = await TurtleProPromptTemplateStore.instance.addCustom(
        title: title,
        prompt: prompt,
        tags: tags,
      );
      if (!mounted) return;
      if (useImmediately) {
        widget.onSelect(saved);
      } else {
        setState(() {
          _savingCustom = false;
          _creatingCustom = false;
          _selectedCategory = '我的模板';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingCustom = false;
        _formError = '保存失败：$e';
      });
    }
  }

  List<TurtleProPromptTemplate> _filteredTemplates(
    TurtleProPromptTemplateStore store,
  ) {
    final all = store.allTemplates;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      return all
          .where((t) {
            return t.title.toLowerCase().contains(q) ||
                t.summary.toLowerCase().contains(q) ||
                t.prompt.toLowerCase().contains(q) ||
                t.category.toLowerCase().contains(q) ||
                t.tags.any((tag) => tag.toLowerCase().contains(q));
          })
          .toList(growable: false);
    }

    if (_selectedCategory == '推荐') {
      // Put recently used first, then top curated presets
      final byId = <String, TurtleProPromptTemplate>{
        for (final t in all) t.id: t,
      };
      final ordered = <TurtleProPromptTemplate>[];
      final seen = <String>{};
      for (final id in store.recentIds) {
        final t = byId[id];
        if (t != null && seen.add(t.id)) ordered.add(t);
      }
      for (final t in kBuiltinTurtleProPromptTemplates) {
        if (seen.add(t.id)) ordered.add(t);
      }
      return ordered;
    }

    if (_selectedCategory == '我的模板') {
      return store.customTemplates;
    }

    return all
        .where((t) => t.category == _selectedCategory)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF161922) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1D2230) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2B3140) : const Color(0xFFE5EAF2);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final isDesktop = widget.isDesktop;

    return ListenableBuilder(
      listenable: TurtleProPromptTemplateStore.instance,
      builder: (context, _) {
        final store = TurtleProPromptTemplateStore.instance;
        final items = _filteredTemplates(store);

        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: isDesktop
                ? BorderRadius.circular(18)
                : const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: border),
            boxShadow: isDesktop
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.45 : 0.14,
                      ),
                      blurRadius: 32,
                      offset: const Offset(0, 14),
                    ),
                  ]
                : null,
          ),
          child: SafeArea(
            top: false,
            bottom: !isDesktop,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isDesktop)
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 4),
                      decoration: BoxDecoration(
                        color: border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    isDesktop ? 16 : 8,
                    12,
                    10,
                  ),
                  child: Row(
                    children: [
                      if (_creatingCustom) ...[
                        IconButton(
                          tooltip: '返回模板列表',
                          onPressed: _savingCustom
                              ? null
                              : () => setState(() {
                                  _creatingCustom = false;
                                  _formError = null;
                                }),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            size: 19,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ] else ...[
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: _kPromptAccent.withValues(
                              alpha: isDark ? 0.22 : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.auto_fix_high_rounded,
                            size: 17,
                            color: _kPromptAccent,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _creatingCustom ? '新建我的提示词模板' : '选择场景提示词模板',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isDesktop ? 15 : 14,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            Text(
                              _creatingCustom
                                  ? '沉淀你的常用结构、受众与数据口径，后续一键复用'
                                  : '只定结构与口径，与视觉风格自由组合',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                      if (!_creatingCustom)
                        TextButton.icon(
                          onPressed: _enterCreateMode,
                          style: TextButton.styleFrom(
                            foregroundColor: _kPromptAccent,
                            padding: EdgeInsets.symmetric(
                              horizontal: isDesktop ? 10 : 6,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 15),
                          label: Text(
                            isDesktop ? '新建模板' : '新建',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: widget.onClose,
                        icon: Icon(Icons.close_rounded, size: 19, color: muted),
                      ),
                    ],
                  ),
                ),
                if (_creatingCustom)
                  Flexible(
                    child: _buildCreateCustomForm(
                      isDark: isDark,
                      cardBg: cardBg,
                      border: border,
                      textPrimary: textPrimary,
                      muted: muted,
                    ),
                  )
                else ...[
                // Search box + category tabs
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 13, color: textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索场景关键词（如：并购、复盘、投标、路演、单页…）',
                      hintStyle: TextStyle(fontSize: 12, color: muted),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: muted,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: muted,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: cardBg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                    ),
                  ),
                ),
                if (_query.trim().isEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    child: Row(
                      children: [
                        for (final cat in kTurtleProPromptCategories) ...[
                          _categoryPill(
                            label: cat == '我的模板' && store.customTemplates.isNotEmpty
                                ? '$cat (${store.customTemplates.length})'
                                : cat,
                            selected: _selectedCategory == cat,
                            isDark: isDark,
                            border: border,
                            cardBg: cardBg,
                            textPrimary: textPrimary,
                            onTap: () => setState(() => _selectedCategory = cat),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                Divider(height: 1, color: border),
                Flexible(
                  child: items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.inbox_outlined,
                                  size: 32,
                                  color: muted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _selectedCategory == '我的模板'
                                      ? '还没有自定义模板，点右上角「新建模板」保存常用提示词'
                                      : '没有匹配的模板，换个关键词试试',
                                  style: TextStyle(fontSize: 12.5, color: muted),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Scrollbar(
                          thumbVisibility: isDesktop,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                            child: isDesktop
                                ? LayoutBuilder(
                                    builder: (_, constraints) {
                                      const spacing = 10.0;
                                      final itemW =
                                          (constraints.maxWidth - spacing) / 2;
                                      return Wrap(
                                        spacing: spacing,
                                        runSpacing: spacing,
                                        children: [
                                          for (final tpl in items)
                                            SizedBox(
                                              width: itemW,
                                              child: _buildTemplateCard(
                                                tpl,
                                                isDark: isDark,
                                                cardBg: cardBg,
                                                border: border,
                                                textPrimary: textPrimary,
                                                muted: muted,
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  )
                                : Column(
                                    children: [
                                      for (int i = 0; i < items.length; i++) ...[
                                        if (i > 0) const SizedBox(height: 8),
                                        _buildTemplateCard(
                                          items[i],
                                          isDark: isDark,
                                          cardBg: cardBg,
                                          border: border,
                                          textPrimary: textPrimary,
                                          muted: muted,
                                        ),
                                      ],
                                    ],
                                  ),
                          ),
                        ),
                ),
                if (widget.current != null) ...[
                  Divider(height: 1, color: border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '当前已选：${widget.current!.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ),
                        TextButton(
                          onPressed: () => widget.onSelect(null),
                          child: const Text('清除模板（自由输入）'),
                        ),
                      ],
                    ),
                  ),
                ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCreateCustomForm({
    required bool isDark,
    required Color cardBg,
    required Color border,
    required Color textPrimary,
    required Color muted,
  }) {
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: border),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _kPromptAccent, width: 1.4),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, color: border),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '模板名称 *',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _titleCtrl,
                  autofocus: true,
                  enabled: !_savingCustom,
                  onChanged: (_) {
                    if (_formError != null) setState(() => _formError = null);
                  },
                  style: TextStyle(fontSize: 13, color: textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '例如：陕西移动政企汇报口径 / 能源并购 BP 模板',
                    hintStyle: TextStyle(fontSize: 12, color: muted),
                    filled: true,
                    fillColor: cardBg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: inputBorder,
                    enabledBorder: inputBorder,
                    focusedBorder: focusedBorder,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '提示词内容 *',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '点击下方标签可快速插入常用口径',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in _quickSnippets)
                      Material(
                        color: _kPromptAccent.withValues(
                          alpha: isDark ? 0.18 : 0.08,
                        ),
                        borderRadius: BorderRadius.circular(99),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: _savingCustom
                              ? null
                              : () => _appendSnippet(s.snippet),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Text(
                              s.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? const Color(0xFFC7D2FE)
                                    : _kPromptAccent,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _promptCtrl,
                  enabled: !_savingCustom,
                  maxLines: 6,
                  minLines: 4,
                  onChanged: (_) {
                    if (_formError != null) setState(() => _formError = null);
                  },
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText:
                        '写明结构、目标受众与口径要求，例如：\n1）第一页直接给结论；\n2）必须列明收入、毛利率与回款周期…',
                    hintStyle: TextStyle(fontSize: 12, color: muted),
                    filled: true,
                    fillColor: cardBg,
                    contentPadding: const EdgeInsets.all(12),
                    border: inputBorder,
                    enabledBorder: inputBorder,
                    focusedBorder: focusedBorder,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '标签（可选，空格或逗号分隔）',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _tagsCtrl,
                  enabled: !_savingCustom,
                  style: TextStyle(fontSize: 13, color: textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '例如：政企, 复盘, 财务口径',
                    hintStyle: TextStyle(fontSize: 12, color: muted),
                    filled: true,
                    fillColor: cardBg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: inputBorder,
                    enabledBorder: inputBorder,
                    focusedBorder: focusedBorder,
                  ),
                ),
                if (_formError != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: Color(0xFFDC2626),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _formError!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, color: border),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: Size.zero,
                ),
                onPressed: _savingCustom
                    ? null
                    : () => setState(() {
                        _creatingCustom = false;
                        _formError = null;
                      }),
                child: const Text('取消'),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: _savingCustom
                    ? null
                    : () => _saveCustomTemplate(useImmediately: false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('仅保存', style: TextStyle(fontSize: 12.5)),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _savingCustom
                    ? null
                    : () => _saveCustomTemplate(useImmediately: true),
                style: FilledButton.styleFrom(
                  backgroundColor: _kPromptAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.check_rounded, size: 15),
                label: Text(
                  widget.isDesktop ? '保存并立即使用' : '保存并使用',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _categoryPill({
    required String label,
    required bool selected,
    required bool isDark,
    required Color border,
    required Color cardBg,
    required Color textPrimary,
    required VoidCallback onTap,
  }) {
    final selFg = isDark ? const Color(0xFFC7D2FE) : _kPromptAccent;
    return Material(
      color: selected
          ? _kPromptAccent.withValues(alpha: isDark ? 0.24 : 0.11)
          : cardBg,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected
                  ? _kPromptAccent.withValues(alpha: 0.65)
                  : border,
              width: 0.9,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? selFg : textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTemplateCard(
    TurtleProPromptTemplate tpl, {
    required bool isDark,
    required Color cardBg,
    required Color border,
    required Color textPrimary,
    required Color muted,
  }) {
    final selected = widget.current?.id == tpl.id;
    return Material(
      color: selected
          ? _kPromptAccent.withValues(alpha: isDark ? 0.18 : 0.07)
          : cardBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        hoverColor: _kPromptAccent.withValues(alpha: isDark ? 0.12 : 0.05),
        onTap: () {
          unawaited(TurtleProPromptTemplateStore.instance.recordUsed(tpl.id));
          widget.onSelect(tpl);
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? _kPromptAccent.withValues(alpha: 0.7)
                  : border,
              width: selected ? 1.4 : 0.9,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tpl.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  if (tpl.isCustom)
                    GestureDetector(
                      onTap: () => unawaited(
                        TurtleProPromptTemplateStore.instance.deleteCustom(
                          tpl.id,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 15,
                          color: muted,
                        ),
                      ),
                    ),
                  if (selected) ...[
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: _kPromptAccent,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Text(
                tpl.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, height: 1.4, color: muted),
              ),
              if (tpl.tags.isNotEmpty) ...[
                const SizedBox(height: 7),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    for (final tag in tpl.tags.take(3))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: _kPromptAccent.withValues(
                            alpha: isDark ? 0.18 : 0.08,
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? const Color(0xFFC7D2FE)
                                : _kPromptAccent,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
