import 'dart:async';

/// Only one icon change at a time. A failed write must never enqueue itself
/// through Future.whenComplete: the Windows shell may be unavailable.
class TrayIconWriter {
  TrayIconWriter(this.write, this.onUnavailable);
  final Future<void> Function(String) write;
  final void Function() onUnavailable;
  String? _desired, _shown;
  Future<void>? _running;
  Timer? _retry;
  int _failures = 0;
  bool _disposed = false;
  bool get busy => _running != null || _retry != null;

  Future<void> set(String path) {
    if (_disposed) return Future.value();
    _desired = path;
    if (busy || _shown == path) return _running ?? Future.value();
    return _running = Future<void>.microtask(_drain).whenComplete(() {
      _running = null;
      if (!_disposed && _retry == null && _desired != _shown) {
        unawaited(set(_desired!));
      }
    });
  }

  Future<void> _drain() async {
    while (!_disposed && _desired != _shown) {
      final target = _desired!;
      try {
        await write(target).timeout(const Duration(milliseconds: 500));
        _shown = target;
        _failures = 0;
      } catch (_) {
        if (_disposed) return;
        _shown = null;
        _failures++;
        final stop = _failures >= 3;
        _retry = Timer(Duration(seconds: stop ? 30 : _failures), () {
          _retry = null;
          if (_disposed) return;
          if (stop) {
            _failures = 0;
            // Stay idle until a new request, unless the owner requested
            // a different (normal) icon while flashing was suspended.
            if (_desired == target) return;
          }
          unawaited(set(_desired!));
        });
        if (stop) onUnavailable();
        return;
      }
    }
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
  }
}
