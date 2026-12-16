import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Coalesce only ordinary frame requests. Even if a ticker outside TickerMode
/// keeps running, post-frame work still gets a chance to complete.
class HiddenFrameLimiter {
  HiddenFrameLimiter(this.isHidden, this.requestFrame);

  final bool Function() isHidden;
  final VoidCallback requestFrame;
  Timer? _pending;

  void schedule() {
    if (!isHidden()) {
      _pending?.cancel();
      _pending = null;
      requestFrame();
      return;
    }
    _pending ??= Timer(const Duration(milliseconds: 500), flush);
  }

  void flush() {
    if (_pending == null) return;
    _pending!.cancel();
    _pending = null;
    requestFrame();
  }
}

/// Installed on Windows and macOS main engines. Never change lifecycle state
/// or intercept forced frames, timers, platform messages or background work.
class WindowsFrameBinding extends WidgetsFlutterBinding {
  HiddenFrameLimiter? _limiter;

  void watchWindow(bool Function() isHidden, ValueListenable<bool> obscured) {
    final limiter = HiddenFrameLimiter(isHidden, _requestFrame);
    _limiter = limiter;
    obscured.addListener(() {
      if (!obscured.value) limiter.flush();
    });
  }

  void _requestFrame() => super.scheduleFrame();

  @override
  void scheduleFrame() {
    final limiter = _limiter;
    if (limiter == null) return super.scheduleFrame();
    if (!hasScheduledFrame && framesEnabled) limiter.schedule();
  }
}
