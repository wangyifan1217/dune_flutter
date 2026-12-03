import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_page_transition.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'native_task_hrbp_pane.dart';
import 'native_task_import_section.dart';
import 'task_api.dart';
import 'task_management_api.dart';
import 'task_models.dart';
import 'task_recurring_create_dialog.dart';
import 'native_task_probation_pane.dart';
import 'task_widgets.dart';

enum TaskManagementSection {
  home,
  pending,
  recurring,
  probation,
  team,
  config,
  calendar,
  import,
  history,
}

class NativeTaskManagementPane extends StatefulWidget {
  const NativeTaskManagementPane({
    super.key,
    required this.session,
    required this.onBack,
    this.onOpenTask,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final ValueChanged<int>? onOpenTask;

  @override
  State<NativeTaskManagementPane> createState() =>
      _NativeTaskManagementPaneState();
}

class _NativeTaskManagementPaneState extends State<NativeTaskManagementPane> {
  late final TaskApi _taskApi = TaskApi(widget.session);
  late final TaskManagementApi _managementApi = TaskManagementApi(
    widget.session,
  );

  TaskManagementSection _section = TaskManagementSection.home;
  List<TaskItem> _pendingTasks = const [];
  List<TaskRecurringRule> _rules = const [];
  List<TaskImportHistoryItem> _history = const [];
  List<TaskCalendarDay> _calendarDays = const [];
  String? _error;
  bool _loading = false;
  bool _saving = false;
  bool _syncingCalendar = false;
  bool _hrbpInSubpage = false;

  bool _reportReminderEnabled = true;
  bool _recurringTaskEnabled = true;
  bool _taskApprovalEnabled = true;
  bool _assignmentConfirmationEnabled = false;
  final _firstReminderController = TextEditingController(text: '18:10');
  final _deadlineController = TextEditingController(text: '22:00');
  final _calendarYearController = TextEditingController(
    text: '${DateTime.now().year}',
  );
  String _calendarFilter = 'all';

  String? _selectedFileName;
  Uint8List? _selectedFileBytes;
  String _importKind = 'task';
  TaskImportPreview? _preview;
  TaskImportCommitResult? _commitResult;
  TaskImportEmployee? _importEmployee;
  bool _previewing = false;
  bool _committing = false;
  bool _importDragging = false;
  bool _downloadingTemplate = false;

  bool get _canPending => widget.session.taskPendingAccess;

  bool get _canTeam => widget.session.taskTeamSummaryAccess;

  bool get _canRecurring => widget.session.taskRecurringAccess;

  bool get _canConfig => widget.session.taskConfigAccess;

  bool get _canCalendar => widget.session.taskCalendarAccess;

  bool get _canImport => widget.session.taskImportAccess;

  bool get _canHistory => widget.session.taskImportHistoryAccess;

  @override
  void dispose() {
    _firstReminderController.dispose();
    _deadlineController.dispose();
    _calendarYearController.dispose();
    super.dispose();
  }

  String get _title => switch (_section) {
    TaskManagementSection.home => '任务功能',
    TaskManagementSection.pending => '待我处理',
    TaskManagementSection.recurring => '周期任务',
    TaskManagementSection.probation => '试用期目标',
    TaskManagementSection.team => '团队任务汇总',
    TaskManagementSection.config => '任务配置',
    TaskManagementSection.calendar => '节假日日历',
    TaskManagementSection.import => '任务导入',
    TaskManagementSection.history => '导入记录',
  };

  void _select(TaskManagementSection section) {
    if (section == TaskManagementSection.pending && !_canPending) return;
    if (section == TaskManagementSection.team && !_canTeam) return;
    if (section == TaskManagementSection.recurring && !_canRecurring) return;
    if (section == TaskManagementSection.config && !_canConfig) return;
    if (section == TaskManagementSection.calendar && !_canCalendar) return;
    if (section == TaskManagementSection.import && !_canImport) return;
    if (section == TaskManagementSection.probation && !_canImport) return;
    if (section == TaskManagementSection.history && !_canHistory) return;
    setState(() {
      _section = section;
      _error = null;
      _preview = null;
      _commitResult = null;
    });
    switch (section) {
      case TaskManagementSection.pending:
        unawaited(_loadPending());
      case TaskManagementSection.recurring:
        unawaited(_loadRules());
      case TaskManagementSection.config:
        unawaited(_loadConfig());
      case TaskManagementSection.calendar:
        unawaited(_loadCalendar());
      case TaskManagementSection.history:
        unawaited(_loadHistory());
      case TaskManagementSection.home:
      case TaskManagementSection.team:
      case TaskManagementSection.import:
      case TaskManagementSection.probation:
        break;
    }
  }

  Future<void> _loadPending() async {
    setState(() => _loading = true);
    try {
      final page = await _taskApi.listTasksPage(
        scope: 'pending_actions',
        size: 100,
      );
      if (!mounted) return;
      setState(() {
        _pendingTasks = page.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadRules() async {
    setState(() => _loading = true);
    try {
      final rules = await _managementApi.listRecurringRules();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadConfig() async {
    setState(() => _loading = true);
    try {
      final config = await _managementApi.getConfig();
      if (!mounted) return;
      _applyConfig(config);
      setState(() {
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _loadCalendar() async {
    setState(() => _loading = true);
    try {
      final year = int.tryParse(_calendarYearController.text.trim());
      final snapshot = await _managementApi.listTaskCalendar(year: year);
      if (!mounted) return;
      setState(() {
        if (snapshot.year > 0) {
          _calendarYearController.text = '${snapshot.year}';
        }
        _calendarDays = snapshot.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _syncCalendar() async {
    final year = int.tryParse(_calendarYearController.text.trim());
    if (year == null || year < 2000 || year > 2200) {
      _showMessage('请输入正确的年份', error: true);
      return;
    }
    setState(() {
      _syncingCalendar = true;
      _error = null;
    });
    try {
      final result = await _managementApi.syncTaskCalendar(year: year);
      if (!mounted) return;
      _showMessage('已同步 ${result.year == 0 ? year : result.year} 年节假日');
      await _loadCalendar();
    } catch (e) {
      if (mounted) _showMessage('同步节假日失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _syncingCalendar = false);
    }
  }

  void _applyConfig(Map<String, dynamic> config) {
    _reportReminderEnabled = config['dailyReportReminderEnabled'] != false;
    _recurringTaskEnabled = config['recurringTaskEnabled'] != false;
    _taskApprovalEnabled = config['taskApprovalEnabled'] != false;
    _assignmentConfirmationEnabled =
        config['assignmentConfirmationEnabled'] == true;
    final first = '${config['firstReminderAt'] ?? '18:10'}';
    final deadline = '${config['reportDeadlineAt'] ?? '22:00'}';
    _firstReminderController.text = first;
    _deadlineController.text = deadline;
  }

  Future<void> _saveConfig() async {
    setState(() => _saving = true);
    try {
      final result = await _managementApi.saveConfig({
        'dailyReportReminderEnabled': _reportReminderEnabled,
        'recurringTaskEnabled': _recurringTaskEnabled,
        'taskApprovalEnabled': _taskApprovalEnabled,
        'assignmentConfirmationEnabled': _assignmentConfirmationEnabled,
        'firstReminderAt': _firstReminderController.text.trim(),
        'reportDeadlineAt': _deadlineController.text.trim(),
      });
      if (!mounted) return;
      _applyConfig(result);
      setState(() {
        _saving = false;
      });
      _showMessage('任务配置已保存');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败：$e', error: true);
    }
  }

  Future<void> _loadHistory() async {
    setState(() => _loading = true);
    try {
      final history = await _managementApi.listImportHistory();
      if (!mounted) return;
      setState(() {
        _history = history;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _pickImportFile() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Excel/CSV', extensions: ['xlsx', 'csv']),
      ],
    );
    if (file == null) return;
    await _acceptImportFile(
      bytes: await file.readAsBytes(),
      fileName: file.name,
    );
  }

  Future<void> _onImportDropped(List<DropItem> files) async {
    setState(() => _importDragging = false);
    XFile? picked;
    for (final item in files) {
      if (item is DropItemDirectory) continue;
      picked = XFile(item.path, name: item.name);
      break;
    }
    if (picked == null) {
      _showMessage('请拖入 Excel 或 CSV 文件', error: true);
      return;
    }
    final name = picked.name.toLowerCase();
    if (!name.endsWith('.xlsx') && !name.endsWith('.csv')) {
      _showMessage('仅支持 .xlsx / .csv 文件', error: true);
      return;
    }
    await _acceptImportFile(
      bytes: await picked.readAsBytes(),
      fileName: picked.name,
    );
  }

  Future<void> _acceptImportFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      if (!mounted) return;
      setState(() {
        _selectedFileName = fileName;
        _selectedFileBytes = bytes;
        _preview = null;
        _commitResult = null;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        _showMessage(
          '读取文件失败：${friendlyErrorText(e, fallback: '无法读取文件')}',
          error: true,
        );
      }
    }
  }

  Future<void> _pickImportEmployee() async {
    final picked = await showTaskImportEmployeePicker(
      context,
      session: widget.session,
      search: _managementApi.searchImportEmployees,
    );
    if (picked == null || !mounted) return;
    try {
      final detail = await _managementApi.lookupImportEmployee(picked.id);
      if (!mounted) return;
      setState(() {
        _importEmployee = detail;
        _preview = null;
        _commitResult = null;
      });
    } catch (e) {
      if (!mounted) return;
      _showMessage(friendlyErrorText(e, fallback: '读取员工试用期信息失败'), error: true);
    }
  }

  Future<void> _downloadImportTemplate() async {
    setState(() => _downloadingTemplate = true);
    try {
      final bytes = await _managementApi.downloadImportTemplate(_importKind);
      final name = switch (_importKind) {
        'probation' => '试用期目标模板.xlsx',
        'probation-batch' => '多人试用期目标模板.xlsx',
        _ => '任务导入模板.xlsx',
      };
      final location = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Excel', extensions: <String>['xlsx']),
        ],
      );
      if (location == null) return;
      final file = XFile.fromData(
        bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        name: name,
      );
      await file.saveTo(location.path);
      if (mounted) _showMessage('模板已保存');
    } catch (e) {
      if (mounted) {
        _showMessage(friendlyErrorText(e, fallback: '下载模板失败'), error: true);
      }
    } finally {
      if (mounted) setState(() => _downloadingTemplate = false);
    }
  }

  Future<void> _previewImport() async {
    final bytes = _selectedFileBytes;
    final fileName = _selectedFileName;
    if (bytes == null || fileName == null) {
      _showMessage('请先选择 Excel 文件', error: true);
      return;
    }
    if (_importKind == 'probation' && (_importEmployee?.id ?? 0) <= 0) {
      _showMessage('请先选择试用期员工', error: true);
      return;
    }
    setState(() {
      _previewing = true;
      _error = null;
      _commitResult = null;
    });
    try {
      final preview = await _managementApi.previewImport(
        bytes: bytes,
        fileName: fileName,
        importKind: _importKind,
        targetUserId: _importEmployee?.id,
      );
      if (!mounted) return;
      setState(() => _preview = preview);
    } catch (e) {
      if (mounted) {
        _showMessage(friendlyErrorText(e, fallback: '预览校验失败'), error: true);
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Future<void> _commitImport() async {
    final importId = _preview?.importId.trim() ?? '';
    if (importId.isEmpty || _preview?.canCommit != true) {
      _showMessage('当前预览结果不可提交', error: true);
      return;
    }
    setState(() => _committing = true);
    try {
      final result = await _managementApi.commitImport(importId);
      if (!mounted) return;
      setState(() {
        _committing = false;
        _selectedFileName = null;
        _selectedFileBytes = null;
        _preview = null;
        _commitResult = result;
      });
      _showMessage(result.summary);
      if (_canHistory) unawaited(_loadHistory());
    } catch (e) {
      if (!mounted) return;
      setState(() => _committing = false);
      _showMessage(friendlyErrorText(e, fallback: '提交导入失败'), error: true);
    }
  }

  Future<void> _createRule() async {
    final draft = await showTaskRecurringCreateDialog(context);
    if (draft == null || !mounted) return;
    try {
      await _managementApi.createRecurringRule({
        'title': draft.title,
        'frequency': draft.frequency,
        'startDate': draft.startDate,
        'endDate': draft.endDate,
      });
      if (mounted) {
        _showMessage('周期任务已创建');
        unawaited(_loadRules());
      }
    } catch (e) {
      if (mounted) _showMessage('创建失败：$e', error: true);
    }
  }

  Future<void> _toggleRule(TaskRecurringRule rule) async {
    try {
      await _managementApi.setRecurringRuleEnabled(rule.id, !rule.enabled);
      if (!mounted) return;
      _showMessage(rule.enabled ? '周期规则已停用' : '周期规则已启用');
      unawaited(_loadRules());
    } catch (e) {
      if (mounted) _showMessage('更新周期规则失败：$e', error: true);
    }
  }

  Future<void> _executeRule(TaskRecurringRule rule) async {
    try {
      final execution = await _managementApi.executeRecurringRule(rule.id);
      if (!mounted) return;
      _showMessage(
        execution.status == 'success' ? '周期任务已生成' : '周期任务执行失败',
        error: execution.status != 'success',
      );
      unawaited(_loadRules());
    } catch (e) {
      if (mounted) _showMessage('执行周期任务失败：$e', error: true);
    }
  }

  Future<void> _showRuleExecutions(TaskRecurringRule rule) async {
    try {
      final executions = await _managementApi.listRecurringExecutions(rule.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${rule.title} · 执行记录'),
          content: SizedBox(
            width: 460,
            child: executions.isEmpty
                ? const Text('暂无执行记录')
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: executions.length,
                    itemBuilder: (context, index) {
                      final item = executions[index];
                      return ListTile(
                        dense: true,
                        title: Text(item.scheduledDate),
                        subtitle: Text(item.errorMessage),
                        trailing: Text(item.status),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _showMessage('读取执行记录失败：$e', error: true);
    }
  }

  void _showMessage(String message, {bool error = false}) {
    showDunesCenterToast(
      context,
      message,
      kind: error ? DunesToastKind.error : DunesToastKind.normal,
    );
  }

  @override
  Widget build(BuildContext context) {
    return TaskCopyableScope(
      child: TaskTheme(
        child: ColoredBox(
          color: DunesColors.resolve(
            context,
            const Color(0xFFF5F5F7),
            role: DunesColorRole.surface,
          ),
          child: Column(
            children: [
              if (!(_section == TaskManagementSection.team && _hrbpInSubpage))
                _buildHeader(),
              Expanded(
                child: DunesBlurExpandSwitcher(
                  isBack: _section == TaskManagementSection.home,
                  child: KeyedSubtree(
                    key: ValueKey(_section),
                    child: _buildBody(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ).withValues(alpha: 0.90),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE5E5EA),
              role: DunesColorRole.border,
            ),
            width: 0.5,
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回任务',
            onPressed: _section == TaskManagementSection.home
                ? widget.onBack
                : () => _select(TaskManagementSection.home),
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 18,
              color: DunesColors.resolve(context, kTaskPurple),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            _title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: DunesColors.resolve(context, const Color(0xFF1D1D1F)),
            ),
          ),
          const Spacer(),
          if (_section == TaskManagementSection.pending)
            IconButton(
              tooltip: '刷新',
              onPressed: () => unawaited(_loadPending()),
              icon: Icon(
                Icons.refresh_rounded,
                color: DunesColors.resolve(context, kTaskPurple),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_section == TaskManagementSection.home) return _buildHome();
    if (_section == TaskManagementSection.team) {
      return NativeTaskHrbpPane(
        session: widget.session,
        onBackToTasks: () => _select(TaskManagementSection.home),
        onChromeChanged: (chrome) {
          final inSub = chrome.hideShellHeader;
          if (inSub != _hrbpInSubpage && mounted) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && inSub != _hrbpInSubpage) {
                setState(() => _hrbpInSubpage = inSub);
              }
            });
          }
        },
      );
    }
    if (_section == TaskManagementSection.probation) {
      return NativeTaskProbationPane(
        api: _managementApi,
        onImport: () {
          setState(() {
            _importKind = 'probation-batch';
            _preview = null;
            _commitResult = null;
            _selectedFileBytes = null;
            _selectedFileName = null;
          });
          _select(TaskManagementSection.import);
        },
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: kTaskPurple));
    }
    if (_error != null) {
      return _buildError(_error!, onRetry: _retryCurrentSection);
    }
    return switch (_section) {
      TaskManagementSection.pending => _buildPending(),
      TaskManagementSection.recurring => _buildRecurring(),
      TaskManagementSection.config => _buildConfig(),
      TaskManagementSection.calendar => _buildCalendar(),
      TaskManagementSection.import => _buildImport(),
      TaskManagementSection.history => _buildHistory(),
      TaskManagementSection.home => _buildHome(),
      TaskManagementSection.team => const SizedBox.shrink(),
      TaskManagementSection.probation => const SizedBox.shrink(),
    };
  }

  void _retryCurrentSection() {
    switch (_section) {
      case TaskManagementSection.pending:
        unawaited(_loadPending());
      case TaskManagementSection.recurring:
        unawaited(_loadRules());
      case TaskManagementSection.config:
        unawaited(_loadConfig());
      case TaskManagementSection.calendar:
        unawaited(_loadCalendar());
      case TaskManagementSection.history:
        unawaited(_loadHistory());
      case TaskManagementSection.home:
      case TaskManagementSection.team:
      case TaskManagementSection.import:
      case TaskManagementSection.probation:
        break;
    }
  }

  Widget _buildHome() {
    final items =
        <({IconData icon, Color accent, String title, String subtitle, VoidCallback onTap})>[];
    if (_canPending) {
      items.add((
        icon: Icons.pending_actions_rounded,
        accent: const Color(0xFFD97706),
        title: '待我处理',
        subtitle: '任务变更审批、指派确认和待办操作',
        onTap: () => _select(TaskManagementSection.pending),
      ));
    }
    if (_canTeam) {
      items.add((
        icon: Icons.groups_rounded,
        accent: const Color(0xFF2563EB),
        title: '团队任务汇总',
        subtitle: '部门任务进度和日报完成情况',
        onTap: () => _select(TaskManagementSection.team),
      ));
    }
    if (_canRecurring) {
      items.add((
        icon: Icons.repeat_rounded,
        accent: kTaskPurple,
        title: '周期任务',
        subtitle: '维护周期规则与自动生成范围',
        onTap: () => _select(TaskManagementSection.recurring),
      ));
    }
    if (_canConfig) {
      items.add((
        icon: Icons.tune_rounded,
        accent: const Color(0xFF4F46E5),
        title: '任务配置',
        subtitle: '日报提醒、审批和周期任务规则',
        onTap: () => _select(TaskManagementSection.config),
      ));
    }
    if (_canCalendar) {
      items.add((
        icon: Icons.event_available_rounded,
        accent: const Color(0xFF1F9D76),
        title: '节假日日历',
        subtitle: '同步法定节假日与调休上班日',
        onTap: () => _select(TaskManagementSection.calendar),
      ));
    }
    if (_canImport) {
      items.add((
        icon: Icons.track_changes_rounded,
        accent: const Color(0xFFE11D48),
        title: '试用期目标',
        subtitle: '查看全员进度、手动指派或批量导入',
        onTap: () => _select(TaskManagementSection.probation),
      ));
      items.add((
        icon: Icons.upload_file_rounded,
        accent: const Color(0xFF0891B2),
        title: '任务导入',
        subtitle: '常规任务或试用期目标批量导入',
        onTap: () => _select(TaskManagementSection.import),
      ));
    }
    if (_canHistory) {
      items.add((
        icon: Icons.history_rounded,
        accent: const Color(0xFF64748B),
        title: '导入记录',
        subtitle: '查看导入文件、校验状态与结果',
        onTap: () => _select(TaskManagementSection.history),
      ));
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final cols = w >= 860 ? 3 : (w >= 540 ? 2 : 1);
            final horiz = w >= 720 ? 24.0 : 16.0;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(horiz, 20, horiz, 14),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 16,
                          decoration: BoxDecoration(
                            color: kTaskPurple,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '任务管理与扩展能力',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '集中管理待办审批、团队汇总、周期规则、日历与批量导入',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(horiz, 0, horiz, 30),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      mainAxisExtent: cols == 1 ? 82 : 108,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = items[index];
                        return _TaskManagementBentoCard(
                          icon: item.icon,
                          accent: item.accent,
                          title: item.title,
                          subtitle: item.subtitle,
                          compact: cols == 1,
                          onTap: item.onTap,
                        );
                      },
                      childCount: items.length,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPending() {
    if (_pendingTasks.isEmpty) {
      return _emptyState(
        Icons.task_alt_outlined,
        '暂无待处理任务',
        '任务审批、修改待审批和指派确认会显示在这里。',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      itemCount: _pendingTasks.length,
      itemBuilder: (context, index) {
        final task = _pendingTasks[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          elevation: 0,
          child: ListTile(
            title: Text(
              task.title.isEmpty ? '未命名任务' : task.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (task.ownerName.isNotEmpty) '负责人 ${task.ownerName}',
                if (task.hasPendingChange)
                  taskPendingChangeLabel(task.pendingChangeKind)
                else
                  taskStatusLabel(task.status),
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onOpenTask == null
                ? null
                : () => widget.onOpenTask!(task.id),
          ),
        );
      },
    );
  }

  Widget _buildRecurring() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '到达周期后自动生成主目标，可随时停用。',
                  style: TextStyle(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    height: 1.35,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _createRule,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新建周期任务'),
                style: FilledButton.styleFrom(
                  backgroundColor: kTaskPurple,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _rules.isEmpty
              ? _emptyState(Icons.repeat_rounded, '暂无周期任务', '创建后将在下一周期生成任务。')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  itemCount: _rules.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _ruleCard(_rules[i]),
                ),
        ),
      ],
    );
  }

  String _ruleRangeLabel(TaskRecurringRule rule) {
    if (rule.startDate.isEmpty && rule.endDate.isEmpty) return '未设置有效期';
    if (rule.startDate.isNotEmpty && rule.endDate.isEmpty) {
      return '${rule.startDate} 起 · 长期有效';
    }
    if (rule.startDate.isEmpty) return '至 ${rule.endDate}';
    return '${rule.startDate}  ~  ${rule.endDate}';
  }

  Widget _ruleMenuItem({
    required IconData icon,
    required String label,
    Color? color,
  }) {
    final tone = color ?? DunesColors.resolve(context, DunesColors.text);
    return Row(
      children: [
        Icon(icon, size: 18, color: DunesColors.resolveNullable(context, tone)),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: DunesColors.resolveNullable(context, tone),
          ),
        ),
      ],
    );
  }

  Widget _ruleCard(TaskRecurringRule rule) {
    final enabled = rule.enabled;
    final accent = enabled
        ? DunesColors.resolve(context, kTaskPurple)
        : DunesColors.resolve(context, const Color(0xFF9AA0A6));
    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE3E5EA),
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 42,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  accent,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rule.title.isEmpty ? '未命名周期任务' : rule.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: DunesColors.resolve(context, DunesColors.text),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      TaskMetaChip(
                        text: taskRecurringFrequencyLabel(rule.frequency),
                        color: kTaskPurple,
                      ),
                      TaskMetaChip(
                        text: _ruleRangeLabel(rule),
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                      if (rule.ownerName.isNotEmpty)
                        TaskMetaChip(
                          text: rule.ownerName,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF3D7A8C),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _statusPill(enabled ? '启用中' : '已停用', enabled),
                const SizedBox(height: 4),
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  offset: const Offset(0, 8),
                  position: PopupMenuPosition.under,
                  color: DunesColors.resolve(context, Colors.white),
                  surfaceTintColor: DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
                  elevation: 6,
                  shadowColor: Colors.black.withValues(alpha: 0.08),
                  constraints: const BoxConstraints(minWidth: 176),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        Color(0xFFE8EAED),
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  onSelected: (value) {
                    if (value == 'toggle') unawaited(_toggleRule(rule));
                    if (value == 'execute') unawaited(_executeRule(rule));
                    if (value == 'history') {
                      unawaited(_showRuleExecutions(rule));
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'execute',
                      height: 44,
                      child: _ruleMenuItem(
                        icon: Icons.play_arrow_rounded,
                        label: '立即生成',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'history',
                      height: 44,
                      child: _ruleMenuItem(
                        icon: Icons.history_rounded,
                        label: '执行记录',
                      ),
                    ),
                    const PopupMenuDivider(height: 8),
                    PopupMenuItem(
                      value: 'toggle',
                      height: 44,
                      child: _ruleMenuItem(
                        icon: enabled
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                        label: enabled ? '停用规则' : '启用规则',
                        color: enabled
                            ? DunesColors.resolve(
                                context,
                                const Color(0xFFBE123C),
                              )
                            : DunesColors.resolve(
                                context,
                                const Color(0xFF15803D),
                              ),
                      ),
                    ),
                  ],
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfig() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      children: [
        _configCard(
          title: '日报提醒',
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('开启日报提醒'),
                value: _reportReminderEnabled,
                onChanged: (value) =>
                    setState(() => _reportReminderEnabled = value),
              ),
              Row(
                children: [
                  Expanded(child: _timeField(_firstReminderController, '首次提醒')),
                  const SizedBox(width: 10),
                  Expanded(child: _timeField(_deadlineController, '日报截止')),
                ],
              ),
            ],
          ),
        ),
        _configCard(
          title: '任务规则',
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('允许使用周期任务'),
                value: _recurringTaskEnabled,
                onChanged: (value) =>
                    setState(() => _recurringTaskEnabled = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用任务变更审批'),
                subtitle: const Text(
                  '修改标题、内容、截止日或负责人时，由发起人任务流上级一级审批；没有任务流上级，或任务流上级是自己时当场生效',
                ),
                value: _taskApprovalEnabled,
                onChanged: (value) =>
                    setState(() => _taskApprovalEnabled = value),
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('跨部门协作接收确认'),
                subtitle: Text('同部门新建分派直接生效；跨部门协作需接收确认。运行中转派仍走任务流上级审批。'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: _saving ? null : _saveConfig,
          icon: _saving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: DunesColors.resolve(context, Colors.white),
                  ),
                )
              : const Icon(Icons.save_outlined),
          label: const Text('保存任务配置'),
        ),
      ],
    );
  }

  Widget _timeField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'HH:mm',
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  Widget _configCard({required String title, required Widget child}) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildCalendar() {
    final holidays = _calendarDays.where((day) => day.isHoliday).length;
    final adjusted = _calendarDays.where((day) => day.isAdjustedWorkday).length;
    final weekends = _calendarDays
        .where((day) => day.dayType == 'weekend')
        .length;
    final visible = _calendarDays
        .where((day) {
          switch (_calendarFilter) {
            case 'holiday':
              return day.isHoliday;
            case 'adjusted':
              return day.isAdjustedWorkday;
            case 'nonWorkday':
              return !day.isWorkday;
            case 'exception':
              return day.isHoliday || day.isAdjustedWorkday;
            default:
              return true;
          }
        })
        .toList(growable: false);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      children: [
        Text(
          '任务日报仅使用这里的任务日历判断法定节假日和调休上班日，不修改考勤、请假或人事数据。',
          style: TextStyle(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text3),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _calendarYearController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '年份',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => unawaited(_loadCalendar()),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : () => unawaited(_loadCalendar()),
                  icon: const Icon(Icons.search_rounded),
                  label: const Text('查询'),
                ),
                FilledButton.icon(
                  onPressed: _syncingCalendar ? null : _syncCalendar,
                  icon: _syncingCalendar
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DunesColors.resolve(context, Colors.white),
                          ),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(_syncingCalendar ? '同步中…' : '同步节假日'),
                ),
              ],
            ),
          ),
        ),
        if (_calendarDays.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _calendarStat(
                '全年日期',
                '${_calendarDays.length}',
                DunesColors.resolve(context, kTaskPurple),
              ),
              _calendarStat(
                '法定节假日',
                '$holidays',
                DunesColors.resolve(context, const Color(0xFFE35D4C)),
              ),
              _calendarStat(
                '调休上班',
                '$adjusted',
                DunesColors.resolve(context, const Color(0xFF2F8F7E)),
              ),
              _calendarStat(
                '普通周末',
                '$weekends',
                DunesColors.resolve(context, const Color(0xFF6B7280)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _calendarFilterChip('exception', '节假日及调休'),
              _calendarFilterChip('holiday', '法定节假日'),
              _calendarFilterChip('adjusted', '调休上班'),
              _calendarFilterChip('nonWorkday', '所有非工作日'),
              _calendarFilterChip('all', '全年日历'),
            ],
          ),
          const SizedBox(height: 10),
          if (visible.isEmpty)
            _emptyState(Icons.event_busy_outlined, '暂无对应日期', '可以切换筛选条件查看全年日历。')
          else
            for (final day in visible) _calendarDayCard(day),
        ] else
          _emptyState(
            Icons.event_available_outlined,
            '尚未同步该年度日历',
            '点击“同步节假日”获取法定节假日和调休安排。',
          ),
      ],
    );
  }

  Widget _calendarStat(String label, String value, Color color) {
    return Container(
      constraints: const BoxConstraints(minWidth: 112),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          color.withValues(alpha: 0.08),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: DunesColors.resolveNullable(context, color),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _calendarFilterChip(String value, String label) {
    final selected = _calendarFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: DunesColors.resolve(
        context,
        kTaskPurple,
      ).withValues(alpha: 0.14),
      checkmarkColor: kTaskPurple,
      labelStyle: TextStyle(
        color: selected
            ? DunesColors.resolve(context, kTaskPurple)
            : DunesColors.resolve(context, DunesColors.text2),
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      side: BorderSide(
        color: selected
            ? DunesColors.resolve(
                context,
                kTaskPurple,
                role: DunesColorRole.border,
              ).withValues(alpha: 0.45)
            : DunesColors.resolve(
                context,
                const Color(0xFFE8EAED),
                role: DunesColorRole.border,
              ),
      ),
      onSelected: (_) => setState(() => _calendarFilter = value),
    );
  }

  Widget _calendarDayCard(TaskCalendarDay day) {
    final date = DateTime.tryParse(day.date);
    final weekday = date == null
        ? ''
        : '星期${const ['一', '二', '三', '四', '五', '六', '日'][date.weekday - 1]}';
    final color = day.isHoliday
        ? DunesColors.resolve(context, const Color(0xFFE35D4C))
        : day.isAdjustedWorkday
        ? DunesColors.resolve(context, const Color(0xFF2F8F7E))
        : DunesColors.resolve(context, const Color(0xFF6B7280));
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          day.isAdjustedWorkday
              ? Icons.work_history_outlined
              : Icons.event_outlined,
          color: DunesColors.resolveNullable(context, color),
        ),
        title: Text('${day.date}  $weekday'),
        subtitle: Text(day.typeLabel),
        trailing: _statusPill(day.isWorkday ? '工作日' : '休息日', day.isWorkday),
      ),
    );
  }

  Widget _buildImport() {
    final preview = _preview;
    final result = _commitResult;
    final busy = _previewing || _committing || _downloadingTemplate;
    return TaskImportDropHost(
      enabled: !busy,
      onDragging: (value) {
        if (_importDragging != value) setState(() => _importDragging = value);
      },
      onDropped: (files) => unawaited(_onImportDropped(files)),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
        children: [
          Text(
            switch (_importKind) {
              'probation' => '先选择试用期员工并下载目标模板，校验通过后再创建主任务和验收子任务。',
              'probation-batch' => '每行填写一个试用期目标，员工编号按组织档案填写。校验通过后统一提交。',
              _ => '选择任务模板后先预览校验，再确认写入任务数据。',
            },
            style: TextStyle(
              fontSize: 13,
              color: DunesColors.resolve(context, DunesColors.text3),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TaskImportKindTabs(
                  kind: _importKind,
                  onChanged: (kind) => setState(() {
                    _importKind = kind;
                    _preview = null;
                    _commitResult = null;
                  }),
                ),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => unawaited(_downloadImportTemplate()),
                icon: _downloadingTemplate
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_outlined, size: 18),
                label: const Text('下载模板'),
                style: TextButton.styleFrom(foregroundColor: kTaskPurple),
              ),
            ],
          ),
          if (_importKind == 'probation') ...[
            const SizedBox(height: 12),
            TaskImportEmployeeCard(
              session: widget.session,
              employee: _importEmployee,
              onPick: () => unawaited(_pickImportEmployee()),
            ),
          ],
          const SizedBox(height: 12),
          TaskImportDropZone(
            fileName: _selectedFileName,
            dragging: _importDragging,
            busy: busy,
            onPick: () => unawaited(_pickImportFile()),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: taskImportFilledStyle(),
            onPressed: busy ? null : () => unawaited(_previewImport()),
            icon: _previewing
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DunesColors.resolve(context, Colors.white),
                    ),
                  )
                : const Icon(Icons.fact_check_outlined),
            label: const Text('预览并校验'),
          ),
          if (preview != null) ...[
            const SizedBox(height: 16),
            TaskImportPreviewStats(preview: preview),
            if (preview.parentCount > 0 || preview.childCount > 0) ...[
              const SizedBox(height: 8),
              Text(
                '将创建 ${preview.parentCount} 项主任务、${preview.childCount} 项验收目标'
                '${preview.targetUserName.isEmpty ? '' : '，负责人 ${preview.targetUserName}'}'
                '${preview.periodLabel.isEmpty ? '' : ' · ${preview.periodLabel}'}',
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
            ],
            if (preview.warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final warning in preview.warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    warning,
                    style: TextStyle(
                      fontSize: 12,
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
            ],
            if (preview.errors.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final error in preview.errors.take(12))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $error',
                    style: TextStyle(
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFFBE123C),
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              style: taskImportFilledStyle(),
              onPressed: busy || !preview.canCommit
                  ? null
                  : () => unawaited(_commitImport()),
              child: Text(_committing ? '提交中…' : '确认导入'),
            ),
          ],
          if (result != null) ...[
            const SizedBox(height: 16),
            _configCard(
              title: '导入结果',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(result.summary),
                  if (result.errors.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final error in result.errors.take(8))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• $error',
                          style: TextStyle(
                            color: DunesColors.resolveNullable(
                              context,
                              Color(0xFFBE123C),
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistory() {
    if (_history.isEmpty) {
      return _emptyState(Icons.history_rounded, '暂无导入记录', '确认导入后会在这里保留记录。');
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
      itemCount: _history.length,
      itemBuilder: (context, index) {
        final item = _history[index];
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: Icon(
              Icons.description_outlined,
              color: DunesColors.resolveNullable(context, kTaskPurple),
            ),
            title: Text(item.fileName.isEmpty ? '未命名文件' : item.fileName),
            subtitle: Text(
              [
                item.kindLabel,
                if (item.targetUserName.isNotEmpty) item.targetUserName,
                if (item.createdAt.isNotEmpty) item.createdAt,
                if (item.parentCount > 0)
                  '${item.parentCount} 主任务'
                else if (item.total > 0)
                  '${item.total} 行',
              ].join(' · '),
            ),
            trailing: _statusPill(
              item.status.isEmpty ? '未知' : item.status,
              item.status == 'success',
            ),
          ),
        );
      },
    );
  }

  Widget _statusPill(String text, bool positive) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: positive
            ? DunesColors.resolve(
                context,
                const Color(0xFFE8F7F0),
                role: DunesColorRole.surface,
              )
            : DunesColors.resolve(
                context,
                const Color(0xFFFFF1F2),
                role: DunesColorRole.surface,
              ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: positive
              ? DunesColors.resolve(context, const Color(0xFF15803D))
              : DunesColors.resolve(context, const Color(0xFFBE123C)),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildError(String message, {required VoidCallback onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 38,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(height: 10),
            const Text(
              '任务管理服务暂不可用',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String subtitle) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = (1 / MediaQuery.devicePixelRatioOf(context)).clamp(
      0.33,
      0.6,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 34),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F1D2C) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.055),
              width: hairline,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: kTaskPurple.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  icon,
                  size: 28,
                  color: DunesColors.resolveNullable(context, kTaskPurple),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskManagementBentoCard extends StatefulWidget {
  const _TaskManagementBentoCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.compact,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_TaskManagementBentoCard> createState() =>
      _TaskManagementBentoCardState();
}

class _TaskManagementBentoCardState extends State<_TaskManagementBentoCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final hairline = (1 / MediaQuery.devicePixelRatioOf(context)).clamp(
      0.33,
      0.6,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (mounted) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _hovered = false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedSlide(
          offset: _hovered && !_pressed && !disableAnim
              ? const Offset(0, -0.025)
              : Offset.zero,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: _pressed && !disableAnim ? 0.985 : 1.0,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: EdgeInsets.all(widget.compact ? 14 : 16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1F1D2C) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _hovered
                      ? widget.accent.withValues(alpha: isDark ? 0.45 : 0.35)
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.055)),
                  width: _hovered ? 1.0 : hairline,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _hovered
                        ? widget.accent.withValues(
                            alpha: isDark ? 0.16 : 0.10,
                          )
                        : (isDark
                              ? const Color(0x1C000000)
                              : const Color(0x083D2C7A)),
                    blurRadius: _hovered ? 18 : 10,
                    offset: Offset(0, _hovered ? 6 : 3),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          widget.accent.withValues(
                            alpha: isDark ? 0.24 : 0.15,
                          ),
                          widget.accent.withValues(
                            alpha: isDark ? 0.10 : 0.06,
                          ),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 22,
                      color: DunesColors.resolve(context, widget.accent),
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedSlide(
                    offset: _hovered && !disableAnim
                        ? const Offset(0.18, 0)
                        : Offset.zero,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: _hovered
                          ? DunesColors.resolve(context, widget.accent)
                          : DunesColors.resolve(context, DunesColors.text3),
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
