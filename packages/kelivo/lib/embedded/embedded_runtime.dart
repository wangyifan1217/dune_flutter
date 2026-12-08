import 'dart:io';

import '../core/database/app_database.dart';
import '../core/database/business_preferences.dart';
import '../core/database/chat_database_gateway.dart';
import '../core/services/chat/chat_service.dart';
import '../core/services/media/media_file_store.dart';
import '../core/services/media/media_generation_runner.dart';
import '../core/services/usage/usage_recorder.dart';
import '../utils/app_directories.dart';
import '../utils/sandbox_path_resolver.dart';

/// Owns the isolated database and services for a Kelivo session in a host app.
/// The host must supply a directory unique to the signed-in user and server.
final class KelivoEmbeddedRuntime {
  KelivoEmbeddedRuntime._({
    required this.directory,
    required this.lease,
    required this.preferences,
    required this.chat,
    required this.media,
  });

  final Directory directory;
  final ChatDatabaseLease lease;
  final BusinessPreferences preferences;
  final ChatService chat;
  final MediaGenerationRunner media;
  static bool _active = false;
  Future<void>? _closing;

  static Future<KelivoEmbeddedRuntime> open(Directory directory) async {
    if (_active) throw StateError('kelivo_embedded_runtime_already_open');
    _active = true;
    final root = directory.absolute;
    ChatDatabaseLease? lease;
    BusinessPreferences? preferences;
    ChatService? chat;
    MediaGenerationRunner? media;
    try {
      await root.create(recursive: true);
      AppDirectories.setEmbeddedDirectory(root);
      await SandboxPathResolver.init();
      lease = await ChatDatabaseGateway.instance.acquire(
        File('${root.path}/${AppDatabase.databaseFileName}'),
      );
      preferences = BusinessPreferences(lease.businessRepository);
      await preferences.load();
      chat = ChatService(existingRepository: lease.chatRepository);
      final usageLedger = lease.chatRepository.usageLedger;
      if (!await usageLedger.hasAnyEvents()) {
        await usageLedger.backfillFromMessages();
      }
      UsageRecorder.instance
        ..isTemporaryConversation = chat.isTemporaryConversation
        ..attach(usageLedger);
      media = MediaGenerationRunner(
        repository: lease.mediaRepository,
        files: const MediaFileStore(),
        assistantForConversation: (id) =>
            chat?.getConversation(id)?.assistantId,
      );
      await media.initialized;
      return KelivoEmbeddedRuntime._(
        directory: root,
        lease: lease,
        preferences: preferences,
        chat: chat,
        media: media,
      );
    } catch (error, stack) {
      try {
        try {
          await UsageRecorder.instance.detach();
          UsageRecorder.instance.isTemporaryConversation = null;
        } catch (_) {}
        try {
          await media?.shutdown();
        } catch (_) {}
        try {
          media?.dispose();
        } catch (_) {}
        try {
          await chat?.close();
        } catch (_) {}
        try {
          chat?.dispose();
        } catch (_) {}
        try {
          await preferences?.close();
        } catch (_) {}
        try {
          await lease?.release();
        } catch (_) {}
      } finally {
        SandboxPathResolver.clear();
        AppDirectories.setEmbeddedDirectory(null);
        _active = false;
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      try {
        await UsageRecorder.instance.detach();
      } finally {
        UsageRecorder.instance.isTemporaryConversation = null;
        try {
          await media.shutdown();
        } finally {
          media.dispose();
          try {
            await chat.close();
          } finally {
            chat.dispose();
            try {
              await preferences.close();
            } finally {
              await lease.release();
            }
          }
        }
      }
    } finally {
      SandboxPathResolver.clear();
      AppDirectories.setEmbeddedDirectory(null);
      _active = false;
    }
  }
}
