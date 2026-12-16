import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform, exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/layout/chat_layout.dart';
import 'windows_frame_binding.dart';
import 'windows_tray_unread_item.dart';
import 'tray_icon_writer.dart';

/// [ExitProcess] 会执行所有 DLL_PROCESS_DETACH，某个 Flutter 原生插件
/// 卡在卸载回调时，进程会变成无窗口却无法再启动的“半退出”状态。
/// [TerminateProcess] 不调用 DLL 卸载回调，用于 Windows 托盘退出的最后一步。
void _hardTerminateProcess([int code = 0]) {
  if (Platform.isWindows) {
    try {
      final k32 = DynamicLibrary.open('kernel32.dll');
      final getCurrentProcess = k32.lookupFunction<
        Pointer<Void> Function(),
        Pointer<Void> Function()
      >('GetCurrentProcess');
      final terminateProcess = k32.lookupFunction<
        Int32 Function(Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int)
      >('TerminateProcess');
      final terminated = terminateProcess(getCurrentProcess(), code);
      if (terminated == 0) exit(code);
      return;
    } catch (_) {}
  }
  exit(code);
}

const _trayIconWin = 'assets/images/tray_icon.ico';
const _trayIconWinBlank = 'assets/images/tray_icon_blank.ico';
const _trayIconMac = 'assets/images/tray_icon.png';
const _trayIconMacBlank = 'assets/images/tray_icon_blank.png';
const _peekChannel = MethodChannel('nova.dunes/tray_peek');

Future<void> initWindowsDesktopTray() => WindowsDesktopTray.instance.init();

void windowsTrayUpdateUnread(int total) {
  WindowsDesktopTray.instance.updateUnread(total);
}

void windowsTrayUpdateUnreadItems(List<WindowsTrayUnreadItem> items) {
  WindowsDesktopTray.instance.updateUnreadItems(items);
}

void setWindowsTrayOnPeekOpen(void Function(int conversationId)? callback) {
  WindowsDesktopTray.instance.onPeekOpen = callback;
}

void windowsTraySetUserLabel(String name) {
  WindowsDesktopTray.instance.setUserLabel(name);
}

void windowsTrayNotifyIncomingMessage() {
  WindowsDesktopTray.instance.notifyIncomingMessage();
}

/// 窗口未处于用户可见且聚焦的前台状态。
bool windowsTrayIsWindowInactive() =>
    WindowsDesktopTray.instance.isWindowInactive;

/// 窗口已隐藏到托盘或最小化。失焦不算——双屏上窗口可能仍看得见。
bool windowsTrayIsWindowObscured() =>
    WindowsDesktopTray.instance.isWindowObscured;

ValueListenable<bool> windowsTrayWindowObscuredListenable() =>
    WindowsDesktopTray.instance.windowObscuredListenable;

void windowsTrayReveal() {
  unawaited(WindowsDesktopTray.instance.reveal());
}

DateTime? _lastWorkingSetTrimAt;
const Duration _workingSetTrimCooldown = Duration(minutes: 5);

/// 通知 Windows 回收进程闲置物理内存页（与微信/飞书 PC 收进托盘瘦身策略一致）。
/// 增加冷却时间，避免频繁最小化/恢复时反复换出内存页导致缺页中断卡顿。
void windowsTrayTrimWorkingSet() {
  if (!Platform.isWindows) return;
  final now = DateTime.now();
  if (_lastWorkingSetTrimAt != null &&
      now.difference(_lastWorkingSetTrimAt!) < _workingSetTrimCooldown) {
    return;
  }
  _lastWorkingSetTrimAt = now;
  try {
    final k32 = DynamicLibrary.open('kernel32.dll');
    final getCurrentProcess = k32.lookupFunction<
      Pointer<Void> Function(),
      Pointer<Void> Function()
    >('GetCurrentProcess');
    final setWorkingSetSize = k32.lookupFunction<
      Int32 Function(Pointer<Void>, IntPtr, IntPtr),
      int Function(Pointer<Void>, int, int)
    >('SetProcessWorkingSetSize');
    setWorkingSetSize(getCurrentProcess(), -1, -1);
  } catch (_) {}
}

Future<void> windowsTrayMinimize() => WindowsDesktopTray.instance.minimize();

void setWindowsTrayOnBeforeQuit(Future<void> Function()? callback) {
  WindowsDesktopTray.instance.onBeforeQuit = callback;
}

void setWindowsTrayOnInactiveChanged(void Function(bool inactive)? callback) {
  WindowsDesktopTray.instance.onInactiveChanged = callback;
}

/// 应用更新前解除「关窗进托盘」拦截，使 Sparkle / 安装器能正常终止进程。
/// [exitProcess] 为 true 时走完整退出（DMG 兜底等需立刻腾出 .app 占用）。
Future<void> windowsTrayPrepareQuitForAppUpdate({bool exitProcess = false}) =>
    WindowsDesktopTray.instance.prepareQuitForAppUpdate(
      exitProcess: exitProcess,
    );

/// Sparkle 未真正安装（取消/无更新/失败）时恢复托盘防关闭。
Future<void> windowsTrayRearmPreventCloseAfterUpdateCancelled() =>
    WindowsDesktopTray.instance.rearmPreventCloseAfterUpdateCancelled();

// Focus events can arrive out of order when minimizing via the taskbar.
// Only throttle when Win32 confirms that this main window is actually hidden.
void _watchWindowsFrames(ValueListenable<bool> obscured) {
  final binding = WidgetsBinding.instance;
  if (binding is! WindowsFrameBinding) return;
  try {
    final hwnd = appWindow.handle;
    if (hwnd == null || hwnd == 0) return;
    final user = DynamicLibrary.open('user32.dll');
    final valid = user.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'IsWindow',
    );
    final iconic = user.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'IsIconic',
    );
    final visible = user.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'IsWindowVisible',
    );
    binding.watchWindow(
      () => (iconic(hwnd) != 0 || visible(hwnd) == 0) && valid(hwnd) != 0,
      obscured,
    );
  } catch (error) {
    debugPrint('[Tray] Native frame throttling unavailable: $error');
  }
}

void _watchMacFrames(ValueListenable<bool> obscured) {
  final binding = WidgetsBinding.instance;
  if (binding is! WindowsFrameBinding) return;
  binding.watchWindow(() => obscured.value, obscured);
}

/// 关闭进托盘；最小化/收起到托盘且有未读时托盘图标闪烁。
/// 注意：仅「失焦」不闪烁——Windows 上切窗/弹层会频繁 blur，闪烁会像图标自己狂抖。
class WindowsDesktopTray with WindowListener, TrayListener {
  WindowsDesktopTray._();
  static final WindowsDesktopTray instance = WindowsDesktopTray._();

  bool _ready = false;
  bool _hidden = false;
  bool _minimized = false;
  bool _focused = true;
  bool _occluded = false;
  bool _appHidden = false;
  bool _allowQuit = false;
  bool _quitting = false;
  bool _flashing = false;
  bool _flashVisible = true;
  bool _pendingAlert = false;
  bool _flashSuppressed = false;
  int _unread = 0;
  String _userLabel = '';
  bool? _lastInactiveNotified;
  final ValueNotifier<bool> _windowObscured = ValueNotifier<bool>(false);
  Timer? _flashTimer;
  late final _iconWriter = TrayIconWriter(
    (path) async { await trayManager.setIcon(path); },
    () {
      _flashTimer?.cancel();
      _flashTimer = null;
      _flashing = false;
      _flashVisible = true;
      unawaited(_setTrayIcon(_trayIcon));
    },
  );
  bool get _iconBusy => _iconWriter.busy;
  bool _syncFlashQueued = false;
  String _trayIcon = _trayIconWin;
  String _trayIconBlank = _trayIconWinBlank;
  Future<void> Function()? onBeforeQuit;
  void Function(bool inactive)? onInactiveChanged;
  void Function(int conversationId)? onPeekOpen;
  List<WindowsTrayUnreadItem> _peekItems = const <WindowsTrayUnreadItem>[];

  /// 最小化、失焦和关闭到托盘时，当前会话不应被视为“正在查看”。
  bool get isWindowInactive =>
      _hidden || _minimized || !_focused || _occluded || _appHidden;

  /// 用户已经看不见窗口。仅此时才能冻 Ticker，避免双屏失焦把可见动画停掉。
  /// Mac：Cmd+H、切 Space、被其它全屏挡住也会 occlusion。
  bool get isWindowObscured =>
      _hidden || _minimized || _occluded || _appHidden;

  ValueListenable<bool> get windowObscuredListenable => _windowObscured;

  bool get _supportsPeek => Platform.isWindows || Platform.isMacOS;

  bool get _shouldFlashTray =>
      !_flashSuppressed && (_unread > 0 || _pendingAlert);

  void _emitInactiveChanged() {
    _emitObscuredChanged();
    final inactive = isWindowInactive;
    if (_lastInactiveNotified == inactive) return;
    _lastInactiveNotified = inactive;
    try {
      onInactiveChanged?.call(inactive);
    } catch (_) {}
  }

  void _emitObscuredChanged() {
    _windowObscured.value = isWindowObscured;
  }

  Future<void> init() async {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS) || _ready) return;

    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    if (Platform.isWindows) {
      _watchWindowsFrames(_windowObscured);
    } else if (Platform.isMacOS) {
      _watchMacFrames(_windowObscured);
    }

    // 默认普通窗口（非最大化），可拖拽缩放；最小尺寸高于双栏断点，避免缩成 APP 布局。
    const windowOptions = WindowOptions(
      size: kDesktopWindowDefaultSize,
      minimumSize: kDesktopWindowMinSize,
      center: true,
      skipTaskbar: false,
      title: '沙丘',
    );

    // 窗口就绪后再拦截关闭，避免插件尚未挂上 HWND 时点 X 直接退出。
    // 标题只设一次：macOS 26 把 title 再写一遍会叠出副标题，标题栏出现两个「沙丘」。
    // Windows 不传 size / center：原生窗口已按默认尺寸显示，再改尺寸会拆掉渲染表面。
    // 仍要走 waitUntilReadyToShow，否则任务栏对象是空的，点关闭进托盘或最小化会把进程打崩。
    if (Platform.isWindows) {
      await windowManager.waitUntilReadyToShow(
        const WindowOptions(
          minimumSize: kDesktopWindowMinSize,
          skipTaskbar: false,
          title: '沙丘',
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: false,
        ),
        () async {
          // bitsdojo handles WM_GETMINMAXINFO before window_manager on Windows.
          appWindow.minSize = kDesktopWindowMinSize;
          await windowManager.setMinimumSize(kDesktopWindowMinSize);
          await windowManager.setPreventClose(true);
          await windowManager.show();
          await windowManager.focus();
        },
      );
    } else {
      windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.setPreventClose(true);
        try {
          // WindowOptions 的 minimumSize 在部分系统上不可靠，显式再设一次。
          await windowManager.setMinimumSize(kDesktopWindowMinSize);
          if (await windowManager.isFullScreen()) {
            await windowManager.setFullScreen(false);
          }
          if (await windowManager.isMaximized()) {
            await windowManager.unmaximize();
          }
          await windowManager.setSize(kDesktopWindowDefaultSize);
          await windowManager.center();
        } catch (_) {}
        await windowManager.show();
        await windowManager.focus();
      });
    }

    await windowManager.setPreventClose(true);

    if (Platform.isMacOS) {
      // macOS 托盘更稳妥用 png；暂无 blank 资源时闪烁仍切换同一图标（无害）。
      _trayIcon = _trayIconMac;
      _trayIconBlank = _trayIconMacBlank;
    } else {
      _trayIcon = _trayIconWin;
      _trayIconBlank = _trayIconWinBlank;
    }

    await trayManager.setIcon(_trayIcon);
    if (_supportsPeek) {
      await _refreshTrayTip();
      _peekChannel.setMethodCallHandler(_onPeekChannel);
      unawaited(_pushPeekItems());
    } else {
      await trayManager.setToolTip('沙丘');
    }
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'show', label: '打开沙丘'),
          MenuItem.separator(),
          MenuItem(key: 'quit', label: '退出'),
        ],
      ),
    );
    trayManager.addListener(this);
    if (Platform.isMacOS) {
      await windowManager.setPreventClose(true);
      // Dock 点击 reopen → 原生 AppDelegate 通知，走与托盘相同的恢复路径。
      // occlusion / Cmd+H 也走这条 channel，用来冻后台排帧。
      const channel = MethodChannel('nova.dunes/desktop_window');
      channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'revealFromDock':
            await _showFromTray();
            return null;
          case 'occlusionChanged':
            _setOccluded(!_boolArg(call.arguments, 'visible', true));
            return null;
          case 'appHiddenChanged':
            _setAppHidden(_boolArg(call.arguments, 'hidden', false));
            return null;
          default:
            throw MissingPluginException(call.method);
        }
      });
    }
    _ready = true;
  }

  void _setOccluded(bool occluded) {
    if (_occluded == occluded) return;
    _occluded = occluded;
    _emitInactiveChanged();
  }

  void _setAppHidden(bool hidden) {
    if (_appHidden == hidden) return;
    _appHidden = hidden;
    _emitInactiveChanged();
  }

  static bool _boolArg(dynamic arguments, String key, bool fallback) {
    if (arguments is Map) {
      final value = arguments[key];
      if (value is bool) return value;
    }
    return fallback;
  }

  Future<dynamic> _onPeekChannel(MethodCall call) async {
    if (call.method == 'cancelFlash') {
      _cancelFlash();
      return null;
    }
    if (call.method != 'open') {
      throw MissingPluginException(call.method);
    }
    final raw = call.arguments;
    final id = raw is int ? raw : (raw is num ? raw.toInt() : 0);
    await _showFromTray();
    try {
      onPeekOpen?.call(id);
    } catch (e, st) {
      debugPrint('[Tray] peek open failed: $e\n$st');
    }
    return null;
  }

  void setUserLabel(String name) {
    _userLabel = name.trim();
    unawaited(_refreshTrayTip());
  }

  void _cancelFlash() {
    _flashSuppressed = true;
    _pendingAlert = false;
    unawaited(_stopFlash());
    unawaited(_pushPeekItems());
  }

  void updateUnreadItems(List<WindowsTrayUnreadItem> items) {
    _peekItems = List<WindowsTrayUnreadItem>.unmodifiable(items);
    if (!_ready || !_supportsPeek) return;
    unawaited(_pushPeekItems());
    unawaited(_refreshTrayTip());
  }

  Future<void> _pushPeekItems() async {
    if (!_supportsPeek) return;
    try {
      await _peekChannel.invokeMethod<void>('update', <String, Object>{
        'title': '沙丘',
        'total': _unread,
        'flashing': _flashing && _shouldFlashTray,
        'items': _peekItems.map((item) => item.toMap()).toList(growable: false),
      });
    } catch (e, st) {
      debugPrint('[Tray] peek update failed: $e\n$st');
    }
  }

  Future<void> _refreshTrayTip() async {
    if (!_supportsPeek || _quitting) return;
    try {
      if (_peekItems.isEmpty) {
        final name = _userLabel;
        await trayManager.setToolTip(name.isEmpty ? '沙丘' : '沙丘: $name');
      } else {
        await trayManager.setToolTip('');
      }
    } catch (_) {}
  }

  Future<void> _peekInvoke(String method) async {
    if (!_supportsPeek) return;
    try {
      await _peekChannel.invokeMethod<void>(method);
    } catch (_) {}
  }

  Future<void> _openTrayContextMenu() async {
    await _peekInvoke('hide');
    if (!_quitting) await trayManager.popUpContextMenu();
  }

  void updateUnread(int total) {
    if (!_ready) return;
    final next = total < 0 ? 0 : total;
    final changed = next != _unread;
    _unread = next;
    if (_unread == 0) {
      _pendingAlert = false;
      _flashSuppressed = false;
    }
    // 未读未变且已在正确闪烁/静止态时跳过，避免弱网角标轮询把 setIcon 打爆。
    if (!changed) return;
    _queueSyncFlash();
    unawaited(_pushPeekItems());
  }

  void notifyIncomingMessage() {
    if (!_ready) return;
    _flashSuppressed = false;
    if (_pendingAlert && _flashing) return;
    _pendingAlert = true;
    _queueSyncFlash();
  }

  void _queueSyncFlash() {
    if (_syncFlashQueued) return;
    _syncFlashQueued = true;
    scheduleMicrotask(() {
      _syncFlashQueued = false;
      unawaited(_syncFlash());
    });
  }

  Future<void> reveal() => _showFromTray();

  Future<void> minimize() async {
    try {
      if (await windowManager.isMinimized()) return;
      await windowManager.minimize();
    } catch (e, st) {
      debugPrint('[Tray] minimize failed: $e\n$st');
    }
  }

  Future<void> _hideToTray() async {
    _hidden = true;
    // 再次确保关闭被拦截（部分时机下可能被重置）。
    await windowManager.setPreventClose(true);
    await windowManager.hide();
    // Windows：从任务栏隐藏。macOS 不跳过 Dock：否则会切成 .accessory，
    // 点击 Dock 无法触发 reopen，只能靠状态栏图标恢复。
    if (Platform.isWindows) {
      await windowManager.setSkipTaskbar(true);
    }
    _emitInactiveChanged();
    _queueSyncFlash();
  }

  Future<void> _showFromTray() async {
    _hidden = false;
    _minimized = false;
    _appHidden = false;
    _occluded = false;
    _focused = true;
    _pendingAlert = false;
    await _stopFlash();
    await windowManager.setSkipTaskbar(false);
    await windowManager.show();
    await windowManager.focus();
    if (Platform.isMacOS) {
      // 确保 macOS 前台激活
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setAlwaysOnTop(false);
    }
    await windowManager.setPreventClose(true);
    await _setTrayIcon(_trayIcon);
    _emitInactiveChanged();
  }

  /// Sparkle「安装并重启」前只需松绑；DMG / Windows 安装器路径则 [exitProcess] 立刻退出。
  Future<void> prepareQuitForAppUpdate({bool exitProcess = false}) async {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS)) return;
    _allowQuit = true;
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
    if (!exitProcess) return;
    // 不走 onBeforeQuit，保留本地登录态便于重装后恢复会话。
    if (Platform.isWindows) {
      await _forceExitProcess(runBeforeQuit: false);
      return;
    }
    await _gracefulExitProcess(runBeforeQuit: false);
  }

  /// 用户取消更新或 Sparkle 未安装时，恢复关窗进托盘。
  Future<void> rearmPreventCloseAfterUpdateCancelled() async {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS) || !_ready) {
      return;
    }
    _allowQuit = false;
    try {
      await windowManager.setPreventClose(true);
    } catch (_) {}
  }

  Future<void> _quitApp() async {
    if (Platform.isWindows) {
      await _forceExitProcess(runBeforeQuit: true);
      return;
    }
    await _gracefulExitProcess(runBeforeQuit: true);
  }

  Future<void> _gracefulExitProcess({required bool runBeforeQuit}) async {
    _allowQuit = true;
    await _stopFlash();
    unawaited(_peekInvoke('hide'));
    if (runBeforeQuit) {
      try {
        await onBeforeQuit?.call();
      } catch (_) {}
    }
    try {
      await trayManager.destroy();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  /// QuitOnClose=false 时必须主动结束进程。
  /// 托盘删除只等待很短时间，既避免 Explorer 残留幽灵图标，也不让插件拖死退出。
  Future<void> _forceExitProcess({required bool runBeforeQuit}) async {
    if (_quitting) return;
    _quitting = true;
    _ready = false;
    _flashTimer?.cancel();
    _flashTimer = null;
    _flashing = false;
    _syncFlashQueued = false;
    _iconWriter.dispose();
    _allowQuit = true;

    // 看门狗：即便后续 await 被插件拖死，仍强制杀进程。
    Timer(const Duration(milliseconds: 800), () => _hardTerminateProcess(0));

    unawaited(_peekInvoke('hide'));
    // tray_manager 在 Windows 内部调用 Shell_NotifyIcon(NIM_DELETE)。
    // TerminateProcess 不会派发 WM_DESTROY，所以必须在强退前显式删除图标。
    try {
      await trayManager.destroy().timeout(const Duration(milliseconds: 200));
    } catch (_) {}

    if (runBeforeQuit) {
      final beforeQuit = onBeforeQuit;
      if (beforeQuit != null) {
        try {
          // 与超时竞速，避免 realtime dispose / SharedPreferences 拖住退出。
          await Future.any<void>([
            beforeQuit().then((_) {}, onError: (_) {}),
            Future<void>.delayed(const Duration(milliseconds: 400)),
          ]);
        } catch (_) {}
      }
    }

    // 仅松绑关闭拦截；窗口由 TerminateProcess 随进程回收。
    try {
      unawaited(windowManager.setPreventClose(false));
    } catch (_) {}

    _hardTerminateProcess(0);
  }

  Future<void> _setTrayIcon(String path) =>
      _quitting ? Future<void>.value() : _iconWriter.set(path);

  Future<void> _syncFlash() async {
    if (_shouldFlashTray) {
      await _startFlash();
    } else {
      await _stopFlash();
    }
    await _refreshTrayTip();
    unawaited(_pushPeekItems());
  }

  Future<void> _startFlash() async {
    if (_flashing) return;
    _flashing = true;
    _flashVisible = false;
    _flashTimer?.cancel();
    unawaited(_setTrayIcon(_trayIconBlank));
    unawaited(_pushPeekItems());
    // 放宽至 850ms，降低对 Windows Explorer Shell_NotifyIcon 的同步 IPC 压力。
    _flashTimer = Timer.periodic(const Duration(milliseconds: 850), (_) {
      if (_iconBusy) return;
      unawaited(_toggleFlashIcon());
    });
  }

  Future<void> _stopFlash() async {
    final wasFlashing = _flashing;
    _flashTimer?.cancel();
    _flashTimer = null;
    _flashing = false;
    _flashVisible = true;
    await _setTrayIcon(_trayIcon);
    if (wasFlashing) unawaited(_pushPeekItems());
  }

  Future<void> _toggleFlashIcon() async {
    if (!_flashing || _iconBusy) return;
    _flashVisible = !_flashVisible;
    await _setTrayIcon(_flashVisible ? _trayIcon : _trayIconBlank);
  }

  @override
  void onWindowClose() {
    if (_allowQuit) return;
    unawaited(_onCloseRequested());
  }

  Future<void> _onCloseRequested() async {
    try {
      final prevent = await windowManager.isPreventClose();
      if (!prevent) return;
      await _hideToTray();
    } catch (e, st) {
      debugPrint('[Tray] hide on close failed: $e\n$st');
    }
  }

  @override
  void onWindowRestore() {
    _hidden = false;
    _minimized = false;
    _appHidden = false;
    _occluded = false;
    _focused = true;
    _pendingAlert = false;
    _queueSyncFlash();
    _emitInactiveChanged();
  }

  @override
  void onWindowMinimize() {
    _minimized = true;
    _emitInactiveChanged();
    // 最小化后若有未读，开始托盘闪烁提醒。
    _queueSyncFlash();
  }

  @override
  void onWindowEvent(String eventName) {
    switch (eventName) {
      case 'hide':
        _appHidden = true;
        _emitInactiveChanged();
        break;
      case 'show':
        _appHidden = false;
        _emitInactiveChanged();
        break;
    }
  }

  @override
  void onWindowBlur() {
    _focused = false;
    _emitInactiveChanged();
    // 失焦本身不新增提醒；后续收到消息时由 notifyIncomingMessage 触发闪烁。
    // 如果失焦前已经存在未读，也要立即切入托盘提醒状态。
    _queueSyncFlash();
  }

  @override
  void onWindowFocus() {
    _focused = true;
    _minimized = false;
    if (!_hidden) {
      _pendingAlert = false;
    }
    _queueSyncFlash();
    _emitInactiveChanged();
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_peekInvoke('hide'));
    // macOS 状态栏单击：显示窗口；Windows 左键同理
    unawaited(_showFromTray());
  }

  @override
  void onTrayIconHoverOpen() {
    if (_peekItems.isEmpty) return;
    unawaited(_peekInvoke('show'));
  }

  @override
  void onTrayIconHoverClose() {
    unawaited(_peekInvoke('scheduleHide'));
  }

  @override
  void onTrayIconRightMouseDown() {
    if (Platform.isMacOS) {
      unawaited(_peekInvoke('hide'));
    } else {
      unawaited(_openTrayContextMenu());
    }
  }

  @override
  void onTrayIconRightMouseUp() {
    // macOS only opens on mouseUp, avoiding a second menu after mouseDown.
    if (Platform.isMacOS) {
      unawaited(_openTrayContextMenu());
    }
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(_showFromTray());
        break;
      case 'quit':
        unawaited(_quitApp());
        break;
    }
  }
}
