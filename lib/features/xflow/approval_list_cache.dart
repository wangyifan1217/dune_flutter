import 'xflow_models.dart';

/// 我的审批相关列表（B1/B14/P1/B13）快照：进详情再返回时恢复数据与滚动位置。
class ApprovalListSnapshot {
  const ApprovalListSnapshot({
    required this.rows,
    required this.statusFilter,
    required this.searchQuery,
    this.templateFilter = 'ALL',
    this.dateFilter = 'ALL',
    this.invoiceFilter = 'ALL',
    this.customDateStart,
    this.customDateEnd,
  });

  final List<XflowProposalItem> rows;
  final String statusFilter;
  final String searchQuery;
  final String templateFilter;
  final String dateFilter;
  final String invoiceFilter;
  final DateTime? customDateStart;
  final DateTime? customDateEnd;
}

class ApprovalListCache {
  ApprovalListCache._();

  static final ApprovalListCache instance = ApprovalListCache._();

  final Map<String, ApprovalListSnapshot> _snapshots = {};
  final Map<String, double> _scrollOffsets = {};

  static String _key(int userId, String listType) => '$userId|$listType';

  ApprovalListSnapshot? peek({
    required int userId,
    required String listType,
  }) {
    if (userId <= 0 || listType.isEmpty) return null;
    final snap = _snapshots[_key(userId, listType)];
    if (snap == null) return null;
    final hasQuery = snap.searchQuery.trim().isNotEmpty;
    final hasTemplate =
        snap.templateFilter.isNotEmpty && snap.templateFilter != 'ALL';
    final hasDate = snap.dateFilter.isNotEmpty && snap.dateFilter != 'ALL';
    final hasInvoice =
        snap.invoiceFilter.isNotEmpty && snap.invoiceFilter != 'ALL';
    if (snap.rows.isEmpty && !hasQuery && !hasTemplate && !hasDate && !hasInvoice) {
      return null;
    }
    return ApprovalListSnapshot(
      rows: List<XflowProposalItem>.unmodifiable(snap.rows),
      statusFilter: snap.statusFilter,
      searchQuery: snap.searchQuery,
      templateFilter: snap.templateFilter,
      dateFilter: snap.dateFilter,
      invoiceFilter: snap.invoiceFilter,
      customDateStart: snap.customDateStart,
      customDateEnd: snap.customDateEnd,
    );
  }

  double peekScrollOffset({
    required int userId,
    required String listType,
  }) {
    if (userId <= 0 || listType.isEmpty) return 0;
    return _scrollOffsets[_key(userId, listType)] ?? 0;
  }

  void saveScrollOffset({
    required int userId,
    required String listType,
    required double offset,
  }) {
    if (userId <= 0 || listType.isEmpty) return;
    _scrollOffsets[_key(userId, listType)] = offset < 0 ? 0 : offset;
  }

  void put({
    required int userId,
    required String listType,
    required List<XflowProposalItem> rows,
    required String statusFilter,
    required String searchQuery,
    String templateFilter = 'ALL',
    String dateFilter = 'ALL',
    String invoiceFilter = 'ALL',
    DateTime? customDateStart,
    DateTime? customDateEnd,
  }) {
    if (userId <= 0 || listType.isEmpty) return;
    _snapshots[_key(userId, listType)] = ApprovalListSnapshot(
      rows: List<XflowProposalItem>.unmodifiable(rows),
      statusFilter: statusFilter,
      searchQuery: searchQuery,
      templateFilter: templateFilter,
      dateFilter: dateFilter,
      invoiceFilter: invoiceFilter,
      customDateStart: customDateStart,
      customDateEnd: customDateEnd,
    );
  }

  void invalidate({
    required int userId,
    required String listType,
  }) {
    if (userId <= 0 || listType.isEmpty) return;
    final key = _key(userId, listType);
    _snapshots.remove(key);
    _scrollOffsets.remove(key);
  }

  void invalidateUser(int userId) {
    if (userId <= 0) return;
    final prefix = '$userId|';
    _snapshots.removeWhere((key, _) => key.startsWith(prefix));
  }
}
