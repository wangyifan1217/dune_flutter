import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// One unanswered ping at most, even when the UI isolate is completely stuck.
Future<void> startDesktopStallMonitor() async {
  final ui = ReceivePort();
  try {
    final dir = await getApplicationSupportDirectory();
    final worker = await Isolate.spawn(
      _watch,
      (ui.sendPort, dir.path),
      debugName: 'desktop-ui-heartbeat',
      onExit: ui.sendPort,
    );
    AppLifecycleListener? listener;
    ui.listen((port) {
      if (port is SendPort) {
        port.send(true);
      } else {
        listener?.dispose();
        ui.close();
      }
    });
    listener = AppLifecycleListener(
      onDetach: () {
        worker.kill(priority: Isolate.immediate);
      },
    );
  } catch (_) {
    ui.close();
  }
}

void _watch((SendPort, String) args) {
  final response = ReceivePort();
  final clock = Stopwatch()..start();
  int? sent;
  int lastTick = 0;
  bool logged = false;
  final file = File('${args.$2}/desktop-stalls.log');
  void record(String kind, int ms) {
    // File I/O is isolated from rendering. Never record messages or user IDs.
    try {
      final append = file.existsSync() && file.lengthSync() < 128 * 1024;
      file.writeAsStringSync(
        '${DateTime.now().toUtc().toIso8601String()} $kind delayMs=$ms rssMiB=${ProcessInfo.currentRss >> 20}\n',
        mode: append ? FileMode.append : FileMode.write,
      );
    } catch (_) {}
  }

  response.listen((_) {
    if (logged && sent != null)
      record('recovered', clock.elapsedMilliseconds - sent!);
    sent = null;
    logged = false;
  });
  Timer.periodic(const Duration(seconds: 2), (_) {
    final now = clock.elapsedMilliseconds;
    // A suspended laptop also suspends the observer. Discard that interval.
    if (now - lastTick > 5000 && sent != null) sent = now;
    lastTick = now;
    if (sent == null) {
      sent = now;
      args.$1.send(response.sendPort);
    } else if (!logged && now - sent! >= 4000) {
      logged = true;
      record('ui-stall', now - sent!);
    }
  });
}
