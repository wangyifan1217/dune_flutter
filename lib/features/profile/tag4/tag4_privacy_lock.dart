import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/http/session_http.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../auth/auth_session.dart';

enum Tag4LockMethod { biometric, pattern, pin }

class Tag4PrivacyLockStore {
  static const _prefix = 'tag4_privacy_lock_v1_';
  static const _unlockTtl = Duration(minutes: 5);
  static final Map<int, DateTime> _unlockedUntil = <int, DateTime>{};

  static const MethodChannel _biometricChannel = MethodChannel(
    'com.dunes.app/biometric',
  );

  static String _prefsKey(int userId) => '$_prefix$userId';

  static String _hashSecret(String secret, String salt) {
    final bytes = utf8.encode('$salt:$secret');
    return sha256.convert(bytes).toString();
  }

  static String _generateSalt() {
    final rng = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static bool isSessionUnlocked(int userId) =>
      remainingUnlockTime(userId) > Duration.zero;

  static Duration remainingUnlockTime(int userId) {
    final until = _unlockedUntil[userId];
    if (until == null) return Duration.zero;
    final remaining = until.difference(DateTime.now());
    if (remaining > Duration.zero) return remaining;
    _unlockedUntil.remove(userId);
    return Duration.zero;
  }

  static void markUnlocked(int userId) {
    _unlockedUntil[userId] = DateTime.now().add(_unlockTtl);
  }

  static void lock(int userId) {
    _unlockedUntil.remove(userId);
  }

  static Tag4LockMethod? _parseMethod(String raw) {
    final m = raw.trim().toLowerCase();
    if (m == 'biometric') return Tag4LockMethod.biometric;
    if (m == 'pin') return Tag4LockMethod.pin;
    if (m == 'pattern') return Tag4LockMethod.pattern;
    return null;
  }

  static Future<Tag4LockMethod?> configuredMethod(
    int userId, {
    AuthSession? session,
  }) async {
    if (session != null && session.token.trim().isNotEmpty) {
      try {
        final resp = await dunesHttpGet(session, '/tag4/privacy-lock/status');
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final decoded = jsonDecode(resp.body);
          final data = decoded is Map && decoded.containsKey('data')
              ? decoded['data']
              : decoded;
          if (data is Map) {
            if (data['configured'] != true) return null;
            return _parseMethod('${data['method'] ?? ''}');
          }
        }
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _parseMethod('${map['method'] ?? ''}');
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveSecret({
    required int userId,
    required Tag4LockMethod method,
    required String secret,
    AuthSession? session,
  }) async {
    if (session != null && session.token.trim().isNotEmpty) {
      try {
        await dunesHttpPost(
          session,
          '/tag4/privacy-lock/setup',
          body: jsonEncode({'method': method.name, 'secret': secret}),
        );
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final salt = _generateSalt();
    final hash = _hashSecret(secret, salt);
    await prefs.setString(
      _prefsKey(userId),
      jsonEncode(<String, String>{
        'method': method.name,
        'salt': salt,
        'hash': hash,
      }),
    );
    markUnlocked(userId);
  }

  static Future<bool> verifySecret({
    required int userId,
    required String secret,
    AuthSession? session,
  }) async {
    if (session != null && session.token.trim().isNotEmpty) {
      try {
        final resp = await dunesHttpPost(
          session,
          '/tag4/privacy-lock/verify',
          body: jsonEncode({'secret': secret}),
        );
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          markUnlocked(userId);
          return true;
        }
        if (resp.statusCode == 403 || resp.statusCode == 429) {
          return false;
        }
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey(userId));
    if (raw == null || raw.isEmpty) return false;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final salt = '${map['salt'] ?? ''}';
      final expected = '${map['hash'] ?? ''}';
      if (salt.isEmpty || expected.isEmpty) return false;
      final ok = _hashSecret(secret, salt) == expected;
      if (ok) markUnlocked(userId);
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearSecret(
    int userId, {
    AuthSession? session,
    String phoneLast4 = '',
  }) async {
    if (session != null &&
        session.token.trim().isNotEmpty &&
        phoneLast4.trim().length == 4) {
      try {
        await dunesHttpPost(
          session,
          '/tag4/privacy-lock/reset',
          body: jsonEncode({'phoneLast4': phoneLast4.trim()}),
        );
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey(userId));
    lock(userId);
  }

  static bool get _isMobileBiometricPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  /// 仅在 iOS / Android 尝试调用系统生物识别（扫脸 / 指纹）；
  /// PC（macOS / Windows / Web）不走桌面生物识别，直接走手势或 6 位安全码。
  static Future<bool> tryMobileBiometric() async {
    if (!_isMobileBiometricPlatform) return false;
    try {
      final available =
          await _biometricChannel.invokeMethod<bool>('canAuthenticate') ??
          false;
      if (!available) return false;
      final passed =
          await _biometricChannel.invokeMethod<bool>('authenticate', {
            'reason': '验证身份以查看薪资明细',
          }) ??
          false;
      return passed;
    } catch (_) {
      return false;
    }
  }
}

/// 解锁或首次设置标签四薪酬安全锁（九宫格手势 / 6 位安全码）。
Future<bool> verifyOrSetupTag4PrivacyLock(
  BuildContext context, {
  required AuthSession session,
  bool forceManage = false,
}) async {
  final userId = session.userId;
  if (!forceManage && Tag4PrivacyLockStore.isSessionUnlocked(userId)) {
    return true;
  }

  final existingMethod = await Tag4PrivacyLockStore.configuredMethod(
    userId,
    session: session,
  );
  if (!forceManage && existingMethod == Tag4LockMethod.biometric) {
    final bioPassed = await Tag4PrivacyLockStore.tryMobileBiometric();
    if (bioPassed) {
      Tag4PrivacyLockStore.markUnlocked(userId);
      return true;
    }
  }

  if (forceManage &&
      existingMethod != null &&
      !Tag4PrivacyLockStore.isSessionUnlocked(userId)) {
    if (existingMethod == Tag4LockMethod.biometric) {
      final bioPassed = await Tag4PrivacyLockStore.tryMobileBiometric();
      if (bioPassed) {
        Tag4PrivacyLockStore.markUnlocked(userId);
      } else {
        if (!context.mounted) return false;
        final verified = await showDialog<bool>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => _Tag4PrivacyLockDialog(
            session: session,
            initialMethod: Tag4LockMethod.pin,
            isSetup: false,
          ),
        );
        if (verified != true) return false;
      }
    } else {
      if (!context.mounted) return false;
      final verified = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => _Tag4PrivacyLockDialog(
          session: session,
          initialMethod: existingMethod,
          isSetup: false,
        ),
      );
      if (verified != true) return false;
    }
  }

  if (!context.mounted) return false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _Tag4PrivacyLockDialog(
      session: session,
      initialMethod: existingMethod,
      isSetup: existingMethod == null || forceManage,
    ),
  );
  return result == true;
}

class _Tag4PrivacyLockDialog extends StatefulWidget {
  const _Tag4PrivacyLockDialog({
    required this.session,
    required this.initialMethod,
    required this.isSetup,
  });

  final AuthSession session;
  final Tag4LockMethod? initialMethod;
  final bool isSetup;

  @override
  State<_Tag4PrivacyLockDialog> createState() => _Tag4PrivacyLockDialogState();
}

class _Tag4PrivacyLockDialogState extends State<_Tag4PrivacyLockDialog> {
  late Tag4LockMethod _method =
      (widget.initialMethod == Tag4LockMethod.biometric &&
          !Tag4PrivacyLockStore._isMobileBiometricPlatform)
      ? Tag4LockMethod.pattern
      : (widget.initialMethod ?? Tag4LockMethod.pattern);
  late bool _isSetup = widget.isSetup;
  String? _firstSetupSecret;
  String _pin = '';
  String _errorText = '';
  bool _hasPatternError = false;
  bool _submitting = false;

  final FocusNode _keyboardFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (_method == Tag4LockMethod.pin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _keyboardFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _keyboardFocus.dispose();
    super.dispose();
  }

  void _switchMethod(Tag4LockMethod next) {
    if (_method == next) return;
    setState(() {
      _method = next;
      _firstSetupSecret = null;
      _pin = '';
      _errorText = '';
      _hasPatternError = false;
    });
    if (next == Tag4LockMethod.pin) {
      _keyboardFocus.requestFocus();
    }
  }

  Future<void> _handleSecretInput(String secret) async {
    if (_submitting) return;
    if (_isSetup) {
      if (_firstSetupSecret == null) {
        setState(() {
          _firstSetupSecret = secret;
          _pin = '';
          _errorText = '';
          _hasPatternError = false;
        });
        return;
      }
      if (_firstSetupSecret != secret) {
        HapticFeedback.heavyImpact();
        setState(() {
          _firstSetupSecret = null;
          _pin = '';
          _hasPatternError = _method == Tag4LockMethod.pattern;
          _errorText = _method == Tag4LockMethod.pattern
              ? '两次手势不一致，请重新绘制'
              : '两次安全码不一致，请重新输入';
        });
        return;
      }
      setState(() => _submitting = true);
      await Tag4PrivacyLockStore.saveSecret(
        userId: widget.session.userId,
        method: _method,
        secret: secret,
        session: widget.session,
      );
      if (mounted) Navigator.of(context).pop(true);
      return;
    }

    setState(() => _submitting = true);
    final ok = await Tag4PrivacyLockStore.verifySecret(
      userId: widget.session.userId,
      secret: secret,
      session: widget.session,
    );
    if (!mounted) return;
    if (ok) {
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(true);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _submitting = false;
      _pin = '';
      _hasPatternError = _method == Tag4LockMethod.pattern;
      _errorText = _method == Tag4LockMethod.pattern
          ? '手势密码不正确，请重试'
          : '安全码不正确，请重试';
    });
  }

  void _appendPinDigit(String d) {
    if (_pin.length >= 6 || _submitting) return;
    HapticFeedback.selectionClick();
    final next = '$_pin$d';
    setState(() {
      _pin = next;
      _errorText = '';
    });
    if (next.length == 6) {
      unawaited(_handleSecretInput(next));
    }
  }

  void _backspacePin() {
    if (_pin.isEmpty || _submitting) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _errorText = '';
    });
  }

  Future<void> _forgotSecret() async {
    final phone = widget.session.phone.trim();
    final last4 = phone.length >= 4 ? phone.substring(phone.length - 4) : '';
    if (last4.isEmpty) {
      await Tag4PrivacyLockStore.clearSecret(widget.session.userId);
      if (!mounted) return;
      setState(() {
        _isSetup = true;
        _firstSetupSecret = null;
        _pin = '';
        _errorText = '';
      });
      return;
    }
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置薪酬安全锁'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('请输入当前登录手机号后 4 位以重置：'),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 4,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: '手机号后 4 位',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim() == last4),
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.brandPurple,
            ),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted) return;
    if (confirmed == true) {
      await Tag4PrivacyLockStore.clearSecret(
        widget.session.userId,
        session: widget.session,
        phoneLast4: last4,
      );
      if (!mounted) return;
      setState(() {
        _isSetup = true;
        _firstSetupSecret = null;
        _pin = '';
        _errorText = '';
        _hasPatternError = false;
      });
    } else if (confirmed == false) {
      setState(() => _errorText = '手机号后 4 位不匹配');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF1C1A29) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF6B6680);

    final title = _isSetup
        ? (_firstSetupSecret == null ? '选择并设置薪酬安全锁' : '再次确认')
        : '验证以查看薪资';
    final subtitle = _isSetup
        ? (_method == Tag4LockMethod.biometric
              ? '开启后将优先使用手机扫脸或指纹解锁'
              : _method == Tag4LockMethod.pattern
              ? (_firstSetupSecret == null
                    ? '请绘制至少连接 4 个点的手势密码'
                    : '请再次绘制相同手势完成设置')
              : (_firstSetupSecret == null ? '请输入 6 位数字安全码' : '请再次输入 6 位安全码确认'))
        : (_method == Tag4LockMethod.biometric
              ? '请通过手机扫脸或指纹验证身份'
              : _method == Tag4LockMethod.pattern
              ? '请绘制九宫格手势解锁（支持鼠标拖动）'
              : '请输入 6 位数字安全码解锁');

    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: DunesColors.brandPurple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: sub),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: Icon(Icons.close_rounded, size: 20, color: sub),
                  ),
                ],
              ),
              if (_isSetup) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : const Color(0xFFF1EEF8),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      if (Tag4PrivacyLockStore._isMobileBiometricPlatform)
                        _modeTab(
                          label: '扫脸/指纹',
                          active: _method == Tag4LockMethod.biometric,
                          onTap: () => _switchMethod(Tag4LockMethod.biometric),
                        ),
                      _modeTab(
                        label: '九宫格手势',
                        active: _method == Tag4LockMethod.pattern,
                        onTap: () => _switchMethod(Tag4LockMethod.pattern),
                      ),
                      _modeTab(
                        label: '6 位安全码',
                        active: _method == Tag4LockMethod.pin,
                        onTap: () => _switchMethod(Tag4LockMethod.pin),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (_method == Tag4LockMethod.biometric)
                Column(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: DunesColors.brandPurple.withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.face_retouching_natural_rounded,
                        size: 34,
                        color: DunesColors.brandPurple,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _submitting
                          ? null
                          : () async {
                              setState(() {
                                _submitting = true;
                                _errorText = '';
                              });
                              final navigator = Navigator.of(context);
                              final ok =
                                  await Tag4PrivacyLockStore.tryMobileBiometric();
                              if (!mounted) return;
                              if (ok) {
                                await Tag4PrivacyLockStore.saveSecret(
                                  userId: widget.session.userId,
                                  method: Tag4LockMethod.biometric,
                                  secret: 'biometric-enrolled',
                                  session: widget.session,
                                );
                                if (mounted) navigator.pop(true);
                                return;
                              }
                              setState(() {
                                _submitting = false;
                                _errorText = '当前设备暂不支持或生物识别未通过，请选择手势或安全码';
                              });
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: DunesColors.brandPurple,
                      ),
                      icon: const Icon(Icons.fingerprint_rounded, size: 18),
                      label: Text(_isSetup ? '验证并启用扫脸/指纹' : '立即扫脸/指纹验证'),
                    ),
                  ],
                )
              else if (_method == Tag4LockMethod.pattern)
                _PatternGridPad(
                  hasError: _hasPatternError,
                  onPatternCompleted: (nodes) {
                    if (nodes.length < 4) {
                      HapticFeedback.heavyImpact();
                      setState(() {
                        _hasPatternError = true;
                        _errorText = '至少需要连接 4 个点';
                      });
                      return;
                    }
                    unawaited(_handleSecretInput(nodes.join('-')));
                  },
                )
              else
                KeyboardListener(
                  focusNode: _keyboardFocus,
                  onKeyEvent: (event) {
                    if (event is! KeyDownEvent) return;
                    final label = event.logicalKey.keyLabel;
                    if (label.length == 1 &&
                        label.codeUnitAt(0) >= 48 &&
                        label.codeUnitAt(0) <= 57) {
                      _appendPinDigit(label);
                    } else if (event.logicalKey ==
                        LogicalKeyboardKey.backspace) {
                      _backspacePin();
                    }
                  },
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 6; i++)
                            Container(
                              width: 14,
                              height: 14,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i < _pin.length
                                    ? DunesColors.brandPurple
                                    : Colors.transparent,
                                border: Border.all(
                                  color: i < _pin.length
                                      ? DunesColors.brandPurple
                                      : sub.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _PinKeypad(
                        onDigit: _appendPinDigit,
                        onBackspace: _backspacePin,
                      ),
                    ],
                  ),
                ),
              if (_errorText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD14343),
                  ),
                ),
              ],
              if (!_isSetup) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _forgotSecret,
                  child: Text(
                    '忘记密码 / 切换解锁方式',
                    style: TextStyle(fontSize: 12, color: sub),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeTab({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: active ? DunesColors.brandPurple : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : DunesColors.text2,
            ),
          ),
        ),
      ),
    );
  }
}

class _PatternGridPad extends StatefulWidget {
  const _PatternGridPad({
    required this.hasError,
    required this.onPatternCompleted,
  });

  final bool hasError;
  final ValueChanged<List<int>> onPatternCompleted;

  @override
  State<_PatternGridPad> createState() => _PatternGridPadState();
}

class _PatternGridPadState extends State<_PatternGridPad> {
  static const double _size = 228;
  final List<int> _selected = <int>[];
  Offset? _dragPos;

  Offset _nodeCenter(int index) {
    const padding = 34.0;
    const step = (_size - padding * 2) / 2;
    final row = index ~/ 3;
    final col = index % 3;
    return Offset(padding + col * step, padding + row * step);
  }

  void _hitTest(Offset pos) {
    for (var i = 0; i < 9; i++) {
      if ((pos - _nodeCenter(i)).distance <= 24) {
        if (!_selected.contains(i)) {
          HapticFeedback.selectionClick();
          _selected.add(i);
        }
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onPanStart: (details) {
          setState(() {
            _selected.clear();
            _dragPos = details.localPosition;
            _hitTest(details.localPosition);
          });
        },
        onPanUpdate: (details) {
          setState(() {
            _dragPos = details.localPosition;
            _hitTest(details.localPosition);
          });
        },
        onPanEnd: (_) {
          final result = List<int>.from(_selected);
          setState(() {
            _dragPos = null;
            _selected.clear();
          });
          if (result.isNotEmpty) {
            widget.onPatternCompleted(result);
          }
        },
        child: SizedBox(
          width: _size,
          height: _size,
          child: CustomPaint(
            painter: _PatternPainter(
              selected: _selected,
              dragPos: _dragPos,
              hasError: widget.hasError,
              nodeCenter: _nodeCenter,
              isDark: Theme.of(context).brightness == Brightness.dark,
            ),
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  const _PatternPainter({
    required this.selected,
    required this.dragPos,
    required this.hasError,
    required this.nodeCenter,
    required this.isDark,
  });

  final List<int> selected;
  final Offset? dragPos;
  final bool hasError;
  final Offset Function(int) nodeCenter;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final activeColor = hasError
        ? const Color(0xFFD14343)
        : DunesColors.brandPurple;

    if (selected.isNotEmpty) {
      final linePaint = Paint()
        ..color = activeColor.withValues(alpha: 0.72)
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(nodeCenter(selected.first).dx, nodeCenter(selected.first).dy);
      for (var i = 1; i < selected.length; i++) {
        final p = nodeCenter(selected[i]);
        path.lineTo(p.dx, p.dy);
      }
      if (dragPos != null) {
        path.lineTo(dragPos!.dx, dragPos!.dy);
      }
      canvas.drawPath(path, linePaint);
    }

    for (var i = 0; i < 9; i++) {
      final center = nodeCenter(i);
      final isHit = selected.contains(i);
      canvas.drawCircle(
        center,
        isHit ? 20 : 16,
        Paint()
          ..color = isHit
              ? activeColor.withValues(alpha: 0.14)
              : (isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFF3F1FA)),
      );
      canvas.drawCircle(
        center,
        isHit ? 7 : 5,
        Paint()
          ..color = isHit
              ? activeColor
              : (isDark
                    ? Colors.white.withValues(alpha: 0.35)
                    : const Color(0xFFB5AECB)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) => true;
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({required this.onDigit, required this.onBackspace});

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF5F3FC);
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);

    Widget btn(String label, VoidCallback onTap, {IconData? icon}) {
      return Material(
        color: keyBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 72,
            height: 44,
            child: Center(
              child: icon != null
                  ? Icon(icon, size: 18, color: ink)
                  : Text(
                      label,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ]) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < row.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                btn(row[i], () => onDigit(row[i])),
              ],
            ],
          ),
          const SizedBox(height: 8),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 72, height: 44),
            const SizedBox(width: 10),
            btn('0', () => onDigit('0')),
            const SizedBox(width: 10),
            btn('', onBackspace, icon: Icons.backspace_outlined),
          ],
        ),
      ],
    );
  }
}
