import 'dart:async';

/// Collapse a burst into one read plus, at most, one pending refresh.
/// Do not debounce indefinitely on a busy channel.
class PresenceRefresh {
  PresenceRefresh(this.read);
  final Future<void> Function() read;
  Future<void>? _active;
  Timer? _timer;
  bool _again = false;
  bool _closed = false;

  void schedule() {
    if (_closed) return;
    _timer ??= Timer(const Duration(milliseconds: 350), () {
      _timer = null;
      unawaited(refresh());
    });
  }

  Future<void> refresh() {
    if (_closed) return Future.value();
    _timer?.cancel();
    _timer = null;
    if (_active != null) {
      _again = true;
      return _active!;
    }
    return _active = Future<void>.microtask(read).whenComplete(() {
      _active = null;
      if (_again) schedule();
      _again = false;
    });
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _again = false;
  }
}
