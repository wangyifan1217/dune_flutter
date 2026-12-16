import 'dart:async';

import 'features/desktop/desktop_stall_monitor_stub.dart'
    if (dart.library.io) 'features/desktop/desktop_stall_monitor.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/layout/mobile_viewport_shell.dart';
import 'core/platform/desktop_features.dart';
import 'core/network/desktop_network_settings.dart';
import 'core/theme/app_text_scale.dart';
import 'core/theme/dunes_theme.dart';
import 'core/widgets/app_watermark.dart';
import 'features/chat/chat_image_preview_window_stub.dart'
    if (dart.library.io) 'features/chat/chat_image_preview_window.dart';
import 'features/nova/presence/nova_presence_desktop_window_stub.dart'
    if (dart.library.io) 'features/nova/presence/nova_presence_desktop_window.dart';
import 'features/chat/im_celebration.dart';
import 'features/desktop/desktop_esc_minimize.dart';
import 'features/desktop/desktop_window_title_bar.dart';
import 'features/desktop/windows_desktop_tray.dart';
import 'features/desktop/windows_frame_binding.dart';
import 'features/push/push_service.dart';
import 'features/conversation/reply_sla_gallery_page.dart';
import 'features/shell/splash_screen.dart';
import 'features/xflow/xflow_service.dart';
import 'features/drive/native_drive_share_page.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'core/web/text_input_guard_stub.dart'
    if (dart.library.html) 'core/web/text_input_guard_web.dart';
import 'core/util/android_photo_picker_stub.dart'
    if (dart.library.io) 'core/util/android_photo_picker_io.dart';

class DunesApp extends StatelessWidget {
  const DunesApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppEggThemeController.instance.revision,
      builder: (context, revision, _) => _buildApp(),
    );
  }

  Widget _buildApp() {
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
    return MaterialApp(
      title: '沙丘 · 统一审批',
      navigatorKey: dunesAppNavigatorKey,
      debugShowCheckedModeBanner: false,
      theme: mobile
          ? AppEggThemeController.instance.theme(DunesTheme.light())
          : isDesktopCommOnly
          ? DunesTheme.desktop()
          : DunesTheme.light(),
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      builder: (context, child) {
        return ListenableBuilder(
          listenable: AppTextScaleController.instance,
          builder: (context, _) {
            final scale = AppTextScaleController.instance.scale;
            final media = MediaQuery.of(context);
            Widget wrapped = MobileViewportShell(
              child: AppWatermark(child: child ?? const SizedBox.shrink()),
            );
            if (mobile) {
              final night = AppEggThemeController.instance.isNight;
              final palette = night ? DunesPalette.night : DunesPalette.day;
              wrapped = AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: night
                      ? Brightness.light
                      : Brightness.dark,
                  statusBarBrightness: night
                      ? Brightness.dark
                      : Brightness.light,
                  systemNavigationBarColor: palette.app,
                  systemNavigationBarIconBrightness: night
                      ? Brightness.light
                      : Brightness.dark,
                  systemStatusBarContrastEnforced: false,
                  systemNavigationBarContrastEnforced: false,
                ),
                child: wrapped,
              );
            }
            if (isDesktopCommOnly) {
              if (!kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.windows &&
                  home == null) {
                wrapped = Column(
                  children: [
                    const DunesDesktopWindowTitleBar(),
                    Expanded(child: wrapped),
                  ],
                );
              }
              wrapped = DesktopEscMinimize(child: wrapped);
              // 托盘 / 最小化 / Cmd+H / 切桌面：停动画。失焦不冻，避免双屏切窗看起来卡死。
              wrapped = ValueListenableBuilder<bool>(
                valueListenable: windowsTrayWindowObscuredListenable(),
                builder: (context, obscured, child) {
                  return TickerMode(enabled: !obscured, child: child!);
                },
                child: wrapped,
              );
            }
            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(scale)),
              child: wrapped,
            );
          },
        );
      },
      home: home ?? _initialHome(),
    );
  }
}

Widget _initialHome() {
  if (kIsWeb) {
    final segments = Uri.base.pathSegments;
    if (segments.length >= 3 &&
        segments[0] == 'share' &&
        segments[1] == 'drive') {
      final token = segments[2].trim();
      if (token.isNotEmpty) return NativeDriveSharePage(token: token);
    }
    if (Uri.base.queryParameters['gallery'] == 'reply-sla') {
      return const ReplySlaGalleryPage();
    }
  }
  return const AppBootGate();
}

Future<void> _initializeDesktopRuntime() async {
  try {
    await initWindowsDesktopTray();
  } catch (error, stackTrace) {
    // 托盘属于可选桌面能力；失败不能阻止主窗口进入应用。
    debugPrint('Desktop tray initialization failed: $error\n$stackTrace');
  }
  try {
    // 全局截图热键依赖 hotkey_manager 初始化。
    await hotKeyManager.unregisterAll();
  } catch (error, stackTrace) {
    debugPrint('Desktop hotkey cleanup failed: $error\n$stackTrace');
  }
}

Future<void> main(List<String> args) async {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS) &&
      (args.isEmpty || args.first != 'multi_window')) {
    WindowsFrameBinding();
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }
  if (isDesktopCommOnly) {
    // 收敛桌面端全局图片内存缓存上限，避免高分屏聊天原图长期堆积导致内存暴涨。
    PaintingBinding.instance.imageCache.maximumSize = 180;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20; // 48MB
  } else if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    // 移动端收敛图片缓存上限（默认 1000 张 / 100MB），降低内存压力并减少后台被系统回收概率。
    PaintingBinding.instance.imageCache.maximumSize = 150;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20; // 40MB
  }
  await initializeDesktopNetworking();
  enableAndroidPhotoPicker();

  // 桌面图片预览：desktop_multi_window 0.3 以独立 Engine 再进 main。
  if (isDesktopImagePreviewWindowArgs(args)) {
    await runDesktopImagePreviewWindow(args);
    return;
  }
  if (isNovaPresenceDesktopWindowArgs(args)) {
    await runNovaPresenceDesktopWindow();
    return;
  }

  installWebTextInputGuard();
  await AppTextScaleController.instance.load();
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android)) {
    await AppEggThemeController.instance.load();
  }
  if (!kIsWeb) {
    final night =
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android) &&
        AppEggThemeController.instance.isNight;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: night ? Brightness.light : Brightness.dark,
        statusBarBrightness: night ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: night
            ? DunesPalette.night.app
            : DunesPalette.day.app,
        systemNavigationBarIconBrightness: night
            ? Brightness.light
            : Brightness.dark,
      ),
    );
    // Windows 的 WinRT Toast 延后到第一条通知，避免登录进会话页时
    // 与 bindPushSession 并发 initialize 把进程打崩。
    if (defaultTargetPlatform != TargetPlatform.windows) {
      unawaited(ensurePushInitialized());
    }
    unawaited(XflowService.hydrateTemplateCache());
  }
  runApp(const DunesApp());
  if (isDesktopCommOnly) {
    // 托盘/窗口管理是可选能力，等首帧后再初始化，避免插件异常让启动白屏。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initializeDesktopRuntime());
      unawaited(startDesktopStallMonitor());
    });
  }
}
