import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../main.dart' show MyApp, resetEmbeddedStartupFlags;
import '../core/providers/settings_provider.dart' show ProviderConfig;
import 'embedded_runtime.dart';
import 'embedded_asset_bundle.dart';
import 'host_inmemory_mcp.dart';

export 'host_inmemory_mcp.dart' show HostInMemoryMcpServer, InMemoryMcpEngine;

/// Displays Kelivo's original app inside a host route with isolated storage.
class KelivoEmbeddedView extends StatefulWidget {
  const KelivoEmbeddedView({
    super.key,
    required this.dataDirectory,
    required this.onReturn,
    required this.returnLabel,
    this.openRuntime,
    this.hostName,
    this.hostAvatarBuilder,
    this.hostModel,
    this.hostMcpServers = const [],
    this.loadingBuilder,
    this.onReady,
  });

  final Directory dataDirectory;
  final VoidCallback onReturn;
  final String returnLabel;
  final String? hostName;
  final Widget Function(BuildContext context, double size)? hostAvatarBuilder;
  final ProviderConfig Function()? hostModel;
  final List<HostInMemoryMcpServer> hostMcpServers;
  final WidgetBuilder? loadingBuilder;
  final VoidCallback? onReady;
  @visibleForTesting
  final Future<KelivoEmbeddedRuntime> Function(Directory)? openRuntime;

  @override
  State<KelivoEmbeddedView> createState() => _KelivoEmbeddedViewState();
}

class _KelivoEmbeddedViewState extends State<KelivoEmbeddedView> {
  late final Future<KelivoEmbeddedRuntime> _opening;
  KelivoEmbeddedRuntime? _runtime;
  bool _notifiedReady = false;

  @override
  void initState() {
    super.initState();
    _opening = _open();
  }

  Future<KelivoEmbeddedRuntime> _open() async {
    final runtime = await (widget.openRuntime ?? KelivoEmbeddedRuntime.open)(
      widget.dataDirectory,
    );
    if (!mounted) {
      await runtime.close();
      return runtime;
    }
    resetEmbeddedStartupFlags();
    _runtime = runtime;
    if (!_notifiedReady) {
      _notifiedReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReady?.call();
      });
    }
    return runtime;
  }

  @override
  void dispose() {
    final runtime = _runtime;
    if (runtime != null) unawaited(runtime.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<KelivoEmbeddedRuntime>(
    future: _opening,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        if (!_notifiedReady) {
          _notifiedReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onReady?.call();
          });
        }
        return Scaffold(
          body: Center(
            child: TextButton(
              onPressed: widget.onReturn,
              child: Text(widget.returnLabel),
            ),
          ),
        );
      }
      final runtime = snapshot.data;
      if (runtime == null) {
        if (widget.loadingBuilder != null) {
          return widget.loadingBuilder!(context);
        }
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return DefaultAssetBundle(
        bundle: KelivoEmbeddedAssetBundle(DefaultAssetBundle.of(context)),
        child: MyApp(
          databaseLease: runtime.lease,
          chatService: runtime.chat,
          mediaRunner: runtime.media,
          businessPreferences: runtime.preferences,
          appDataDirectory: runtime.directory,
          onReturnToHost: widget.onReturn,
          returnToHostLabel: widget.returnLabel,
          hostName: widget.hostName,
          hostAvatarBuilder: widget.hostAvatarBuilder,
          hostModel: widget.hostModel,
          hostMcpServers: widget.hostMcpServers,
        ),
      );
    },
  );
}
