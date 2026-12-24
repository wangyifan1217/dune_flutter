import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const List<String> kQuickReplyCategories = <String>['全部', '通用', '审批', '自定义'];

const List<String> kQuickReplyEditableCategories = <String>['自定义', '通用', '审批'];

class QuickReplyPhrase {
  const QuickReplyPhrase({
    required this.id,
    required this.category,
    required this.text,
    this.isBuiltin = false,
  });

  final String id;
  final String category;
  final String text;
  final bool isBuiltin;

  QuickReplyPhrase copyWith({
    String? id,
    String? category,
    String? text,
    bool? isBuiltin,
  }) {
    return QuickReplyPhrase(
      id: id ?? this.id,
      category: category ?? this.category,
      text: text ?? this.text,
      isBuiltin: isBuiltin ?? this.isBuiltin,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'category': category,
    'text': text,
    'isBuiltin': isBuiltin,
  };

  factory QuickReplyPhrase.fromJson(Map<String, dynamic> json) {
    final rawCat = (json['category'] ?? '自定义').toString().trim();
    final cat = kQuickReplyEditableCategories.contains(rawCat)
        ? rawCat
        : '自定义';
    return QuickReplyPhrase(
      id: (json['id'] ?? '').toString().trim(),
      category: cat,
      text: (json['text'] ?? '').toString().trim(),
      isBuiltin: json['isBuiltin'] == true,
    );
  }
}

List<QuickReplyPhrase> defaultQuickReplyPhrases() => const <QuickReplyPhrase>[
  QuickReplyPhrase(
    id: 'builtin_1',
    category: '通用',
    text: '收到，我马上跟进处理。',
    isBuiltin: true,
  ),
  QuickReplyPhrase(
    id: 'builtin_2',
    category: '通用',
    text: '好的，辛苦了，有问题随时沟通。',
    isBuiltin: true,
  ),
  QuickReplyPhrase(
    id: 'builtin_3',
    category: '审批',
    text: '审批已通过，请查收。',
    isBuiltin: true,
  ),
  QuickReplyPhrase(
    id: 'builtin_4',
    category: '审批',
    text: '请补充相关发票或附件明细，我这边重新核对。',
    isBuiltin: true,
  ),
  QuickReplyPhrase(
    id: 'builtin_5',
    category: '审批',
    text: '已加急处理中，预计今天下班前给您结果。',
    isBuiltin: true,
  ),
  QuickReplyPhrase(
    id: 'builtin_6',
    category: '自定义',
    text: '稍等，我在开会，会后第一时间回复您。',
    isBuiltin: false,
  ),
];

List<QuickReplyPhrase> filterQuickReplies(
  List<QuickReplyPhrase> items, {
  String category = '全部',
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  return items.where((p) {
    if (category != '全部' && p.category != category) return false;
    if (q.isNotEmpty &&
        !p.text.toLowerCase().contains(q) &&
        !p.category.toLowerCase().contains(q)) {
      return false;
    }
    return true;
  }).toList(growable: false);
}

/// Shared local store for IM canned phrases / quick replies, scoped per user ID.
class QuickReplyStore extends ChangeNotifier {
  QuickReplyStore({required this.userId});

  final int userId;
  bool _loaded = false;
  int _mutationSeq = 0;
  Future<void>? _loadFuture;
  List<QuickReplyPhrase> _items = defaultQuickReplyPhrases();

  bool get loaded => _loaded;
  List<QuickReplyPhrase> get items => List.unmodifiable(_items);

  String get _prefsKey => 'im_quick_replies_v1_$userId';

  static final Map<int, QuickReplyStore> _instances = <int, QuickReplyStore>{};

  static QuickReplyStore instanceFor(int userId) {
    return _instances.putIfAbsent(
      userId,
      () => QuickReplyStore(userId: userId)..ensureLoaded(),
    );
  }

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _doLoad();
  }

  Future<void> _doLoad() async {
    final seq = _mutationSeq;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (seq == _mutationSeq && raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map((m) => QuickReplyPhrase.fromJson(Map<String, dynamic>.from(m)))
              .where((p) => p.id.isNotEmpty && p.text.isNotEmpty)
              .toList();
          _items = parsed;
        }
      }
    } catch (_) {
      // Fall back to default built-in phrases if local storage fails.
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_items.map((e) => e.toJson()).toList(growable: false)),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }

  Future<void> addPhrase({
    required String category,
    required String text,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;
    final cleanCat = kQuickReplyEditableCategories.contains(category)
        ? category
        : '自定义';
    final next = QuickReplyPhrase(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      category: cleanCat,
      text: cleanText,
      isBuiltin: false,
    );
    _items = <QuickReplyPhrase>[next, ..._items];
    _mutationSeq++;
    _loaded = true;
    notifyListeners();
    await _persist();
  }

  Future<void> updatePhrase(
    String id, {
    required String category,
    required String text,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;
    final cleanCat = kQuickReplyEditableCategories.contains(category)
        ? category
        : '自定义';
    var changed = false;
    _items = _items.map((p) {
      if (p.id != id) return p;
      changed = true;
      return p.copyWith(category: cleanCat, text: cleanText);
    }).toList();
    if (!changed) return;
    _mutationSeq++;
    _loaded = true;
    notifyListeners();
    await _persist();
  }

  Future<void> deletePhrase(String id) async {
    final next = _items.where((p) => p.id != id).toList();
    if (next.length == _items.length) return;
    _items = next;
    _mutationSeq++;
    _loaded = true;
    notifyListeners();
    await _persist();
  }

  Future<void> resetDefaults() async {
    _items = defaultQuickReplyPhrases();
    _mutationSeq++;
    _loaded = true;
    notifyListeners();
    await _persist();
  }
}
