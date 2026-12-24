part of 'tag4_dune_board.dart';

/// 聊天使用发送时的范围，不用接收人的「我的团队」替换发送人的团队。
/// 仅写入交互所需的字段，匿名编号仅在本卡片内有效，旧卡片绝不按编号请求员工详情。
class DuneShare {
  const DuneShare(
    this.data,
    this.view,
    this.arrange,
    this.year,
    this.linked, [
    this.scope,
  ]);
  final Tag4MonthSnapshot data;
  final Tag4Perspective view;
  final Tag4DuneArrange arrange;
  final bool year;
  final bool linked;

  /// 只发了一个部门时的部门名；整个团队或全公司为 null。
  final String? scope;
  static const key = 'duneShareCard';

  String get period =>
      year ? '${data.monthKey.substring(0, 4)} 全年' : data.monthKey;
  String get title =>
      scope ??
      switch (view) {
        Tag4Perspective.personal => '个人',
        Tag4Perspective.manager => '团队',
        Tag4Perspective.executive => '全公司',
      };

  static String? _avatarKey(String? key) =>
      key != null &&
          key.isNotEmpty &&
          !key.contains(':') &&
          !key.contains('?') &&
          !key.contains('..') &&
          !key.startsWith('/')
      ? key
      : null;

  static Map<String, dynamic> encode({
    required Tag4MonthSnapshot data,
    required Tag4Perspective view,
    required Tag4DuneArrange arrange,
    required bool year,
    required List<Tag4TeamMember> members,
    required bool named,
    String? scope,
  }) {
    final personal = view == Tag4Perspective.personal;
    Map<String, dynamic> stats(
      String grade,
      double coefficient,
      List<Tag4DimensionScore> scores,
      int? rate,
      int done,
      int total,
      int overdue,
    ) => {
      // 实名卡的考核结果由接收人授权接口补充，消息中不写入成绩。
      'grade': named ? kTag4PendingGrade : grade,
      'coefficient': named ? 0 : coefficient,
      'scores': Tag4DuneEntity.dimensionScores(scores),
      'rate': rate,
      'done': done,
      'total': total,
      'overdue': overdue,
    };
    return {
      key: {
        'version': 2,
        'linked': named && !year,
        'month': data.monthKey,
        'view': view.name,
        'arrange': arrange.name,
        'year': year,
        if (!personal && scope != null) 'scope': scope,
        if (personal) ...{
          if (named && !year) 'uid': data.subjectUserId,
          'name': named ? data.userName : '个人',
          ...stats(
            data.performance?.released == false
                ? kTag4PendingGrade
                : data.grade,
            data.performance?.released == false ? 0 : data.coefficient,
            data.dimensions,
            data.hasTaskOnTimeData ? data.taskOnTimeRate : null,
            data.taskDone,
            data.taskTotal,
            data.taskOverdue,
          ),
          'trend': [
            for (final p in data.trend)
              {
                'month': p.month,
                'taskCompleted': p.taskCompleted,
                'meetings': p.meetings,
                'minutesGenerated': p.minutesGenerated,
                'knowledgeDocuments': p.knowledgeDocuments,
              },
          ],
        } else
          'members': [
            for (final m in members)
              {
                if (named) ...{
                  if (!year) 'uid': m.userId,
                  'name': m.name,
                  'role': m.role,
                  'preset': m.avatarPreset,
                  'avatar': _avatarKey(m.avatarObjectKey),
                },
                'dept': m.department,
                'group': m.departmentId,
                'attention':
                    !named &&
                    m.performance?.released != false &&
                    m.needsAttention,
                ...stats(
                  m.performance?.released == false
                      ? kTag4PendingGrade
                      : m.grade,
                  m.performance?.released == false ? 0 : m.coefficient,
                  m.dimensions,
                  m.hasOnTimeData ? m.onTimeRate : null,
                  m.taskDone,
                  m.taskTotal,
                  m.taskOverdue,
                ),
              },
          ],
      },
    };
  }

  static DuneShare? parse(Map<String, dynamic>? payload) {
    final raw = payload?[key];
    if (raw is! Map || !const {1, 2}.contains(raw['version'])) return null;
    try {
      final month = raw['month'] as String;
      if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) return null;
      final view = Tag4Perspective.values.byName(raw['view'] as String);
      final arrange = Tag4DuneArrange.values.byName(raw['arrange'] as String);
      final personal = view == Tag4Perspective.personal;
      final items = personal
          ? <Map>[raw]
          : (raw['members'] as List).cast<Map>();
      if (items.isEmpty) return null;
      final linked =
          raw['version'] == 2 && raw['linked'] == true && raw['year'] != true;
      if (linked &&
          (items.any((m) => m['uid'] is! int || (m['uid'] as int) <= 0) ||
              items.map((m) => m['uid']).toSet().length != items.length)) {
        return null;
      }
      Tag4TeamMember read(Map m, int index) {
        final scores = (m['scores'] as List).cast<int?>();
        if (scores.length != 4 ||
            scores.any((v) => v != null && (v < 0 || v > 100))) {
          throw const FormatException();
        }
        return Tag4TeamMember(
          id: 'shared-$index',
          userId: linked ? m['uid'] as int : index,
          departmentId: m['group'] as int? ?? 0,
          department: m['dept'] as String? ?? '',
          name: m['name'] as String? ?? '成员$index',
          role: m['role'] as String? ?? '',
          grade: m['grade'] as String,
          coefficient: (m['coefficient'] as num).toDouble(),
          needsAttention: m['attention'] == true,
          hasPayroll: false,
          netSalary: 0,
          rewardPenaltyNet: 0,
          hasOnTimeData: m['rate'] != null,
          onTimeRate: m['rate'] as int? ?? 0,
          taskDone: m['done'] as int,
          taskTotal: m['total'] as int,
          taskOverdue: m['overdue'] as int,
          avatarPreset: m['preset'] as String?,
          avatarObjectKey: _avatarKey(m['avatar'] as String?),
          tags: const [],
          highlight: '',
          recentRecord: '',
          dimensions: [
            for (final (i, score) in scores.indexed)
              Tag4DimensionScore(
                name: kTag4DimensionShortNames[i],
                kind: Tag4DimensionKind.values[i],
                score: score ?? 0,
                hasData: score != null,
                hint: '',
                color: Colors.deepPurple,
              ),
          ],
        );
      }

      final people = [for (final (i, m) in items.indexed) read(m, i + 1)];
      final self = people.first;
      final trend = <WorkProfileTrendPoint>[];
      if (personal) {
        final points = raw['trend'] as List;
        if (points.isEmpty || points.length > 12) return null;
        for (final p in points) {
          final point = WorkProfileTrendPoint.fromJson(
            Map<String, dynamic>.from(p as Map),
          );
          if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(point.month) ||
              [
                point.meetings,
                point.taskCompleted,
                point.minutesGenerated,
                point.knowledgeDocuments,
              ].any((v) => v < 0 || v > 10000000)) {
            return null;
          }
          trend.add(point);
        }
      }
      final date = DateTime.parse('$month-01');
      final days = DateTime(date.year, date.month + 1, 0).day;
      return DuneShare(
        Tag4MonthSnapshot(
          monthKey: month,
          monthLabel: '${date.year}年${date.month}月',
          totalDays: days,
          todayDay: days,
          subjectUserId: personal && linked ? self.userId : 0,
          userName: self.name,
          userTitle: '',
          grade: self.grade,
          coefficient: self.coefficient,
          hasPayrollData: false,
          hasRewardSource: false,
          grossSalary: 0,
          netSalary: 0,
          rewardPenaltyNet: 0,
          payrollStatus: '',
          taskOnTimeRate: self.onTimeRate,
          hasTaskOnTimeData: self.hasOnTimeData,
          taskDone: self.taskDone,
          taskTotal: self.taskTotal,
          taskOverdue: self.taskOverdue,
          personalTags: const [],
          dimensions: self.dimensions,
          trend: trend,
          salaryItems: const [],
          rewardPenaltyRecords: const [],
          personalGantt: const [],
          teamName: '',
          teamBudgetUsage: 0,
          teamMembers: view == Tag4Perspective.manager ? people : const [],
          pendingDecisions: const [],
          teamGantt: const [],
          companyTotalPayroll: 0,
          companyPayrollMom: 0,
          companyHeadcount: people.length,
          companyRewardTotal: 0,
          companyPenaltyTotal: 0,
          companyEfficiencyRatio: '',
          departments: const [],
          gradeDistribution: const [],
          companyAlerts: const [],
          companyGantt: const [],
          companyDirectory: view == Tag4Perspective.executive
              ? people
              : const [],
        ),
        view,
        arrange,
        !personal && raw['year'] == true,
        linked,
        switch (raw['scope']) {
          final String name when !personal && name.trim().isNotEmpty =>
            name.trim(),
          _ => null,
        },
      );
    } catch (_) {
      return null;
    }
  }
}

class DuneChatCard extends StatefulWidget {
  const DuneChatCard({
    super.key,
    required this.share,
    required this.service,
    this.onArrangeChanged,
    this.loadCards,
    this.loadHistory,
    this.preview = false,
  });
  final DuneShare share;

  /// 转发弹窗里的预览：不给搜人和选部门，免得以为发出去的会跟着变。
  final bool preview;
  final Tag4CardsLoader? loadCards;
  final Tag4HistoryLoader? loadHistory;
  final ValueChanged<Tag4DuneArrange>? onArrangeChanged;
  final ConversationService service;
  @override
  State<DuneChatCard> createState() => _DuneChatCardState();
}

class _DuneChatCardState extends State<DuneChatCard> {
  late Tag4Service reader = Tag4Service(widget.service.session);
  final Tag4Finder _finder = Tag4Finder();
  DuneShare get share => widget.share;
  // 聊天列表会因已读、输入状态等反复重建。相同范围只取一次明细。
  Future<Tag4PersonCards>? _details;
  String get _scopeKey {
    final data = share.data;
    return '${share.period}:${share.view.name}:${share.linked}:${data.subjectUserId}:'
        '${[...data.teamMembers, ...data.companyDirectory].map((m) => m.userId).join(",")}';
  }

  String? _requested;
  Future<Tag4PersonCards> _load(Tag4Perspective view, Tag4MonthSnapshot data) {
    final key = _scopeKey;
    if (_requested != key) {
      _requested = key;
      _details = null;
    }
    return _details ??= (widget.loadCards ?? reader.loadSharedCards)(view, data)
        .then(
          (cards) => Tag4PersonCards(
            status: cards.status,
            lighthouse: cards.lighthouse,
            // 即使读者在人事页面可看草稿，聊天中的未公布结果也只保留步骤。
            performance: cards.performance.map(
              (id, p) => MapEntry(
                id,
                p.released
                    ? p
                    : Tag4Performance(stage: p.stage, released: false),
              ),
            ),
          ),
        );
  }

  @override
  void didUpdateWidget(DuneChatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service.session != widget.service.session) {
      reader = Tag4Service(widget.service.session);
      _details = null;
    }
  }

  @override
  void dispose() {
    _finder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 360,
    child: Material(
      type: MaterialType.transparency,
      child: Tag4DuneBoard(
        key: ValueKey((widget.service.session, _scopeKey)),
        chatPeriod: share.period,
        chatScope: share.scope,
        finder: widget.preview ? null : _finder,
        loadCards: share.linked ? _load : null,
        loadHistory: share.linked
            ? widget.loadHistory ?? reader.loadPersonHistory
            : null,
        perspective: share.view,
        data: share.data,
        loading: false,
        masked: true,
        embedded: true,
        selfUserId: 0,
        avatarService: widget.service,
        chatArrange: share.arrange,
        onArrangeChanged: widget.onArrangeChanged,
      ),
    ),
  );
}

Future<void> shareDuneToChat({
  required BuildContext context,
  required ConversationService service,
  required Tag4MonthSnapshot data,
  required Tag4Perspective view,
  required List<Tag4TeamMember> members,
  required Tag4DuneArrange arrange,
  required bool year,
  String? scope,
}) async {
  // 弹窗和发送使用同一份快照，预览重建不再读取首页的月份和人员数据。
  Map<String, dynamic> snapshot(bool named) => DuneShare.encode(
    data: data,
    view: view,
    members: members,
    arrange: arrange,
    year: year,
    named: named,
    scope: scope,
  );
  final hidden = snapshot(false);
  final visible = snapshot(true);
  final hiddenCard = DuneShare.parse(hidden);
  final visibleCard = DuneShare.parse(visible);
  if (hiddenCard == null) {
    showDunesToast(context, '当前沙丘数据不完整，请刷新后重试', kind: DunesToastKind.error);
    return;
  }
  var named =
      visibleCard != null && !year && arrange == Tag4DuneArrange.lighthouse;
  var selected = arrange;
  final payload = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (ctx, update) {
        final card = named && visibleCard != null ? visibleCard : hiddenCard;
        final dark = Theme.of(ctx).brightness == Brightness.dark;
        final sub = dark ? Colors.white70 : const Color(0xFF5D5674);
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          backgroundColor: dark ? const Color(0xFF1E1B2B) : Colors.white,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SizedBox(
            width: 392,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '转发沙丘',
                              style: TextStyle(
                                fontSize: 17,
                                height: 1.35,
                                fontWeight: FontWeight.w700,
                                color: dark
                                    ? Colors.white
                                    : const Color(0xFF1D1B29),
                              ),
                            ),
                            Text(
                              [
                                card.title,
                                if (view != Tag4Perspective.personal)
                                  '${members.length} 人',
                                card.period,
                              ].join('，'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: sub,
                                fontFeatures: _kTnum,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '取消',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 21),
                        color: sub,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        style: const ButtonStyle(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          DuneChatCard(
                            key: ValueKey(named),
                            onArrangeChanged: (value) => selected = value,
                            share: card,
                            service: service,
                            preview: true,
                          ),
                          const SizedBox(height: 12),
                          if (visibleCard != null)
                            Tag4OpponentTabs(
                              labels: const ['匿名分享', '实名分享'],
                              selected: named ? 1 : 0,
                              dark: dark,
                              onSelect: (index) =>
                                  update(() => named = index == 1),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 9, 2, 2),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                named
                                    ? (year
                                          ? '显示姓名和头像，仅分享全年汇总。'
                                          : '显示姓名和头像。灯塔项目和绩效明细按接收人的权限加载。')
                                    : visibleCard == null
                                    ? '员工信息不完整，仅支持匿名分享。'
                                    : '隐藏姓名和头像，保留分组、档位和任务评分。实名分享可按权限查看月度明细。',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.55,
                                  color: sub,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () {
                      final message = named ? visible : hidden;
                      final fields =
                          message[DuneShare.key] as Map<String, dynamic>;
                      fields['arrange'] = selected.name;
                      Navigator.pop(ctx, message);
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: const Color(0xFF6A4FC9),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('选择会话'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  if (payload == null || !context.mounted) return;
  final share = named && visibleCard != null ? visibleCard : hiddenCard;
  try {
    final id = await showConversationPickerSheet(
      context: context,
      service: service,
      title: '选择会话并发送互动沙丘',
    );
    if (id == null || id <= 0 || !context.mounted) return;
    final sent = await service.sendText(
      id,
      '[堆沙丘] ${share.title} · ${share.period}',
      payload: payload,
    );
    if (sent == null || sent.id <= 0) throw StateError('未收到消息记录');
    if (context.mounted) showDunesToast(context, '互动沙丘已发送');
  } catch (_) {
    if (context.mounted) {
      showDunesToast(context, '互动沙丘发送失败，请重试', kind: DunesToastKind.error);
    }
  }
}
