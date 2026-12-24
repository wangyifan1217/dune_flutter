import 'dart:convert';

import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import 'turtle_bridge.dart';
import 'turtle_jobs.dart';
import 'turtle_inline_chat_sheet.dart';
import 'turtle_session_store.dart';

Future<void> openTurtleNotification(
  BuildContext context,
  AuthSession s,
  String custom,
) async {
  final jobs = TurtleJobs.instance;
  if (!s.effectiveTurtleAccess || s.isExternalUser) return;
  String? id;
  try {
    id = jsonDecode(custom)['jobId'] as String?;
  } catch (_) {
    return;
  }
  if (id == null || id.isEmpty) return;
  await jobs.store.ensureLoaded(jobs.key(s));
  if (!context.mounted || !jobs.current(s)) return;
  final matches = jobs.store.list().where((row) => row.jobId == id);
  if (matches.isEmpty) return;
  await _open(context, s, matches.first);
}

Future<void> _open(
  BuildContext context,
  AuthSession session,
  TurtlePersistedSession row,
) async {
  if (!context.mounted || !TurtleJobs.instance.current(session)) return;
  final current = TurtleSessionStore.instance.getById(row.id);
  if (current == null) return;
  await showTurtleInlineSheet(
    context: context,
    session: session,
    resumeSession: current,
    request: TurtleContextRequest(
      source: current.source,
      title: current.title,
      prompt: '',
    ),
  );
}

class TurtleJobPill extends StatefulWidget {
  const TurtleJobPill({super.key, required this.session});
  final AuthSession session;
  @override
  State<TurtleJobPill> createState() => _PillState();
}

class _PillState extends State<TurtleJobPill> {
  String hidden = '';
  @override
  Widget build(BuildContext context) {
    final jobs = TurtleJobs.instance;
    final bridge = TurtleBridge.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([jobs.store, bridge.lastClosedInlineSession]),
      builder: (context, _) {
        if (!jobs.current(widget.session)) return const SizedBox.shrink();
        final rows = jobs.store
            .list()
            .where((s) => s.unread || s.pending)
            .toList();
        if (rows.isNotEmpty) {
          final signature = rows
              .map((s) => '${s.jobId}:${s.pending}')
              .join(',');
          if (hidden == signature) return const SizedBox.shrink();
          final count = rows.where((s) => s.unread).length;
          return Material(
            elevation: 3,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () async {
                    final session = widget.session;
                    final selected = rows.length == 1
                        ? rows.first
                        : await showModalBottomSheet<TurtlePersistedSession>(
                            context: context,
                            showDragHandle: true,
                            useSafeArea: true,
                            builder: (ctx) => ListView(
                              shrinkWrap: true,
                              children: [
                                for (final s in rows)
                                  ListTile(
                                    title: Text(
                                      s.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      '${s.sourceTag} · ${s.pending
                                          ? "分析中"
                                          : s.messages.last.isError
                                          ? "未完成"
                                          : "已完成"}',
                                    ),
                                    onTap: () => Navigator.pop(ctx, s),
                                  ),
                              ],
                            ),
                          );
                    if (selected != null && context.mounted) {
                      await _open(context, session, selected);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (count == 0)
                          const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kTurtleBridgePurple,
                            ),
                          )
                        else
                          const Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: kTurtleBridgePurple,
                          ),
                        const SizedBox(width: 6),
                        Text(
                          count > 0
                              ? 'Turtle · $count 条未读'
                              : 'Turtle · ${rows.length} 项分析中',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: kTurtleBridgePurple,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => hidden = signature),
                  tooltip: '收起提示',
                  icon: const Icon(Icons.close, size: 15),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          );
        }

        // Fallback: if user recently closed a non-empty lightweight cockpit
        // session (within 2 hours), keep a minimal reopen pill so they can
        // jump right back into that conversation instead of losing it.
        final closed = bridge.lastClosedInlineSession.value;
        if (closed == null) return const SizedBox.shrink();
        final ageMs = DateTime.now().millisecondsSinceEpoch - closed.closedAtMs;
        if (ageMs > const Duration(hours: 2).inMilliseconds) {
          return const SizedBox.shrink();
        }
        final persisted = TurtleSessionStore.instance.getById(closed.sessionId);
        if (persisted == null || persisted.messages.isEmpty) {
          return const SizedBox.shrink();
        }
        return Material(
          elevation: 3,
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () async {
                  bridge.clearClosedInlineSession();
                  await _open(context, widget.session, persisted);
                },
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(14, 10, 4, 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome,
                        size: 15,
                        color: kTurtleBridgePurple,
                      ),
                      SizedBox(width: 6),
                      Text(
                        '回到轻副驾驶',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: kTurtleBridgePurple,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: bridge.clearClosedInlineSession,
                tooltip: '收起',
                icon: const Icon(Icons.close, size: 15),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        );
      },
    );
  }
}
