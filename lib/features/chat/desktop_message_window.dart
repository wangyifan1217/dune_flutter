import '../conversation/conversation_models.dart';

const desktopMessageHighWater = 600;

/// The loaded page is ordered by message ID. Only roll the tail forward
/// at the live edge. The caller re-enables pagination for discarded rows.
List<NativeChatMessage> appendDesktopMessage(
  List<NativeChatMessage> current,
  NativeChatMessage next, {
  required bool canRoll,
}) {
  const keep = 480;
  if (!canRoll || current.length < desktopMessageHighWater)
    return [...current, next];
  return [...current.skip(current.length - keep + 1), next];
}
