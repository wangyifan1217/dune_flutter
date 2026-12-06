import 'package:flutter/widgets.dart';

/// Exposes the host's return action without making Kelivo depend on the host.
class EmbeddedNavigationScope extends InheritedWidget {
  const EmbeddedNavigationScope({
    super.key,
    required this.onReturn,
    required this.returnLabel,
    this.avatarBuilder,
    required super.child,
  });

  final VoidCallback onReturn;
  final String returnLabel;
  final Widget Function(BuildContext context, double size)? avatarBuilder;

  static EmbeddedNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EmbeddedNavigationScope>();

  @override
  bool updateShouldNotify(EmbeddedNavigationScope oldWidget) =>
      oldWidget.onReturn != onReturn ||
      oldWidget.returnLabel != returnLabel ||
      oldWidget.avatarBuilder != avatarBuilder;
}
