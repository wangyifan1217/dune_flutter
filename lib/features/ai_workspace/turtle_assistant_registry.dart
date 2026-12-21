import 'package:flutter/material.dart';

/// 模型速度分层：高频轻任务优先走极速层，复杂归纳/拆解再走主模型。
enum TurtleModelTier { fast, standard, deep }

/// 沙丘轻副驾驶助手定义。
/// 通过场景白名单裁剪工具集，避免每次提问全量注入所有 MCP schema 拖慢首字延迟。
class TurtleAssistantSpec {
  const TurtleAssistantSpec({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.icon,
    required this.defaultTier,
    required this.allowedToolNames,
    required this.systemPrompt,
    this.sourceTag = '通用',
    this.maxContextChars = 12000,
  });

  final String id;
  final String name;
  final String subtitle;
  final IconData icon;
  final TurtleModelTier defaultTier;

  /// 允许挂载的工具名称白名单；为空表示 0 工具直出（最快路径）。
  final List<String> allowedToolNames;

  /// 对应的来源标签（用于会话历史及同步至 Turtle Workspace 时的标记）。
  final String sourceTag;

  /// 发送前的上下文字符预算上限（超出按滑动窗口截断）。
  final int maxContextChars;

  final String systemPrompt;

  bool get usesTools => allowedToolNames.isNotEmpty;

  bool isToolAllowed(String toolName) {
    if (allowedToolNames.isEmpty) return false;
    for (final rule in allowedToolNames) {
      if (rule.endsWith('*')) {
        if (toolName.startsWith(rule.substring(0, rule.length - 1))) {
          return true;
        }
      } else if (toolName == rule) {
        return true;
      }
    }
    return false;
  }
}

/// 统一的轻副驾驶助手注册表（不含灯塔）。
class TurtleAssistantRegistry {
  const TurtleAssistantRegistry._();

  static const String generalId = 'general';
  static const String qianjiAnalystId = 'qianji_analyst';
  static const String imDigestId = 'im_digest';
  static const String meetingHelperId = 'meeting_helper';
  static const String weeklyWriterId = 'weekly_writer';
  static const String approvalReviewId = 'approval_review';
  static const String taskPlannerId = 'task_planner';

  static const List<TurtleAssistantSpec> all = <TurtleAssistantSpec>[
    TurtleAssistantSpec(
      id: generalId,
      name: '通用助手',
      subtitle: '日常问答、总结与跨业务协同',
      icon: Icons.auto_awesome_rounded,
      defaultTier: TurtleModelTier.standard,
      allowedToolNames: <String>[
        'dunes_todos_list',
        'dunes_proposals_list',
        'dunes_meetings_read',
        'dunes_tasks_list',
        'dunes_task_detail',
        'dunes_task_create_draft',
        'dunes_task_batch_create_draft',
        'dunes_task_update_draft',
        'dunes_task_create_subtask_draft',
        'dunes_kb_access',
        'dunes_kb_retrieve',
        'dunes_kb_list_folders',
        'dunes_meetings_search',
        'dunes_kb_search_documents',
        'dunes_kb_read_document',
        'dunes_kb_save_document_draft',
        'dunes_drive_search',
        'dunes_drive_save_note_draft',
        'dunes_proposal_detail',
        'dunes_im_conversations_list',
        'dunes_im_messages_list',
        'dunes_org_directory_search',
        'dunes_im_send_draft',
        'dunes_meetings_access',
        'dunes_meetings_list',
        'dunes_lighthouse_sales',
        'dunes_qianji_*',
      ],
      sourceTag: '通用',
      systemPrompt:
          '你是沙丘内嵌的 Turtle 轻副驾驶。回答直接、结构清晰，优先用简短 Markdown 标题、要点列表或紧凑表格呈现。',
    ),
    TurtleAssistantSpec(
      id: qianjiAnalystId,
      name: '饕分析助手',
      subtitle: '资金、月结、差旅、画像、督导与研发账号分析',
      icon: Icons.insights_rounded,
      defaultTier: TurtleModelTier.standard,
      allowedToolNames: <String>[
        'dunes_qianji_*',
        'dunes_lighthouse_sales',
        'dunes_proposals_list',
        'dunes_proposal_detail',
        'dunes_todos_list',
        'dunes_tasks_list',
        'dunes_meetings_access',
        'dunes_meetings_list',
        'dunes_kb_access',
        'dunes_kb_retrieve',
        'dunes_org_directory_search',
      ],
      sourceTag: '饕',
      maxContextChars: 14000,
      systemPrompt:
          '你是沙丘「饕」板块的专属经营与督导分析助手。必须优先调用 dunes_qianji_query(module=...) 工具获取真实数据，严禁凭空编造数字；无权限或无数据时如实说明。回答先给核心结论，再用紧凑表格或要点列出关键指标与异常项，所有指标名、状态值与单位必须使用通俗中文，禁止直接输出英文接口字段名或枚举码。',
    ),
    TurtleAssistantSpec(
      id: imDigestId,
      name: 'IM 速览',
      subtitle: '群聊要点提炼、风险识别与消息润色',
      icon: Icons.forum_rounded,
      defaultTier: TurtleModelTier.fast,
      allowedToolNames: <String>[],
      sourceTag: 'IM',
      maxContextChars: 10000,
      systemPrompt:
          '你是沙丘 IM 助手。按需要用「核心结论」「与我相关」「待办」分组，保留责任人，不调用多余工具。严禁复述任何被掩码的密码或密钥原文。',
    ),
    TurtleAssistantSpec(
      id: meetingHelperId,
      name: '会议助手',
      subtitle: '纪要总结、结论追问与任务拆解',
      icon: Icons.mic_none_rounded,
      defaultTier: TurtleModelTier.standard,
      allowedToolNames: <String>[
        'dunes_tasks_list',
        'dunes_task_detail',
        'dunes_task_batch_create_draft',
        'dunes_task_create_draft',
        'dunes_kb_access',
        'dunes_kb_retrieve',
        'dunes_meetings_access',
        'dunes_meetings_list',
        'dunes_meetings_search',
        'dunes_meetings_read',
      ],
      sourceTag: '会议',
      maxContextChars: 14000,
      systemPrompt:
          '你是沙丘会议助手。按「会议结论」「行动项」「未决风险」分组。行动项按事项、负责人、期限列出，缺失的标为待确认，未明确的事项不创建。',
    ),
    TurtleAssistantSpec(
      id: weeklyWriterId,
      name: '周报助手',
      subtitle: '周报草拟、表达润色与重点提炼',
      icon: Icons.edit_note_rounded,
      defaultTier: TurtleModelTier.standard,
      allowedToolNames: <String>[
        'dunes_tasks_list',
        'dunes_meetings_access',
        'dunes_meetings_list',
        'dunes_meetings_read',
        'dunes_task_create_draft',
      ],
      sourceTag: '周报',
      maxContextChars: 14000,
      systemPrompt: '你是沙丘周报助手。按「本周完成 / 推进中 / 风险卡点 / 需协调 / 下周计划」组织清晰可回填的周报内容。',
    ),
    TurtleAssistantSpec(
      id: approvalReviewId,
      name: '审批参谋',
      subtitle: '关键金额、缺漏字段与风险速审',
      icon: Icons.verified_user_outlined,
      defaultTier: TurtleModelTier.fast,
      allowedToolNames: <String>[],
      sourceTag: '审批',
      maxContextChars: 8000,
      systemPrompt: '你是沙丘审批参谋。仅基于当前表单内容快速标出关键金额、主体、日期与潜在风险或缺失字段，按「结论」「金额与主体」「风险及依据」「待核实」分组，未提供附件不得声称已核实。',
    ),
    TurtleAssistantSpec(
      id: taskPlannerId,
      name: '任务规划',
      subtitle: '紧急排序、阻塞梳理与子任务拆分',
      icon: Icons.task_alt_rounded,
      defaultTier: TurtleModelTier.fast,
      allowedToolNames: <String>[
        'dunes_tasks_list',
        'dunes_task_detail',
        'dunes_task_create_draft',
        'dunes_task_batch_create_draft',
        'dunes_task_update_draft',
        'dunes_task_create_subtask_draft',
      ],
      sourceTag: '任务',
      maxContextChars: 10000,
      systemPrompt: '你是沙丘任务规划助手。帮助梳理优先级、识别逾期阻塞，并给出可执行的下一步拆解。',
    ),
  ];

  static TurtleAssistantSpec byId(String? id) {
    final target = (id ?? '').trim();
    for (final spec in all) {
      if (spec.id == target) return spec;
    }
    return all.first;
  }

  // Instant summaries never require tools. Explicit actions opt into drafts only.
  static TurtleAssistantSpec forTurn(
    TurtleAssistantSpec spec,
    String question, {
    bool direct = false,
    bool batch = false,
    String source = "",
  }) {
    final action = RegExp(r'(创建|生成|新建|拆解|拆分|拆成|批量|建立).{0,12}(任务|待办)|建任务|创建千机')
        .hasMatch(question);
    final im = spec.id == imDigestId;
    final deep = RegExp(r'深度分析|深入分析|跨部门分析|跨文档|深度研究').hasMatch(question);
    final tools = spec.id == approvalReviewId && source == 'proposal'
        ? const ['dunes_proposal_detail', 'dunes_kb_retrieve']
        : batch && spec.id == meetingHelperId
        ? const ['dunes_task_batch_create_draft']
        : direct
        ? const <String>[]
        : im && action
        ? const ['dunes_task_create_draft', 'dunes_task_batch_create_draft']
        : im && RegExp(r'发送到|发到群|发送消息|发给').hasMatch(question)
        ? const ['dunes_im_send_draft']
        : (spec.id == meetingHelperId &&
              question.length >= 200 &&
              RegExp('核心结论|未决风险|会议总结|总结会议').hasMatch(question) &&
              !action)
        ? const <String>[]
        : spec.allowedToolNames;
    return TurtleAssistantSpec(
      id: spec.id,
      name: spec.name,
      subtitle: spec.subtitle,
      icon: spec.icon,
      defaultTier: deep
          ? TurtleModelTier.deep
          : (tools.isEmpty || direct
                ? TurtleModelTier.fast
                : TurtleModelTier.standard),
      allowedToolNames: tools,
      maxContextChars: spec.maxContextChars,
      sourceTag: spec.sourceTag,
      systemPrompt: spec.systemPrompt,
    );
  }

  /// 根据业务来源标识自动映射最合适的默认助手。
  static TurtleAssistantSpec forSource(String? source) {
    final s = (source ?? '').trim().toLowerCase();
    return switch (s) {
      'qianji' => byId(qianjiAnalystId),
      'im' || 'chat' || 'conversation' => byId(imDigestId),
      'meeting' || 'meetings' => byId(meetingHelperId),
      'weekly_report' || 'weekly' => byId(weeklyWriterId),
      'proposal' ||
      'approval' ||
      'xflow' ||
      'payment_invoice' => byId(approvalReviewId),
      'task' || 'tasks' => byId(taskPlannerId),
      _ => byId(generalId),
    };
  }
}
