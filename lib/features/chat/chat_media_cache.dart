import 'dart:typed_data';

import '../../core/platform/desktop_features.dart';

/// Completed entries share a byte budget. Eviction drops only the cache's
/// reference, never a viewer's bytes or an active download.
class ChatMediaCache<T> {
  ChatMediaCache(this.maxEntries, this.maxWeight, this.weight);
  final int maxEntries, maxWeight;
  final int Function(T) weight;
  final entries = <String, Future<T>>{};
  final _sizes = <String, int>{};
  int _total = 0;

  Future<T> load(String key, Future<T> Function() loader) {
    final found = entries.remove(key);
    if (found != null) {
      entries[key] = found;
      return found;
    }
    final future = Future<T>.sync(loader);
    entries[key] = future;
    future.then<void>(
      (value) {
        if (!identical(entries[key], future)) return;
        final size = weight(value);
        if (size > maxWeight) {
          remove(key);
          return;
        }
        _sizes[key] = size;
        _total += size;
        trim(maxWeight);
      },
      onError: (Object _, StackTrace stack) {
        if (identical(entries[key], future)) remove(key);
      },
    );
    return future;
  }

  void remove(String key) {
    entries.remove(key);
    _total -= _sizes.remove(key) ?? 0;
  }

  void trim(int budget) {
    if (_sizes.length <= maxEntries && _total <= budget) return;
    for (final key in entries.keys.toList()) {
      if (_sizes.length <= maxEntries && _total <= budget) break;
      if (_sizes.containsKey(key)) remove(key);
    }
  }
}

final _urls = ChatMediaCache<String>(512, 2 << 20, (v) => v.length * 2);
final _bytes = ChatMediaCache<Uint8List>(
  256,
  48 << 20,
  (v) => v.buffer.lengthInBytes,
);
final chatMediaResolvedUrlCache = _urls.entries;
final chatMediaBytesCache = _bytes.entries;

Future<String> cachedChatMediaUrl(
  String cacheKey,
  Future<String> Function() resolver,
) {
  final key = cacheKey.trim();
  if (key.isEmpty) return resolver();
  if (!isDesktopCommOnly)
    return chatMediaResolvedUrlCache.putIfAbsent(key, resolver);
  return _urls.load(key, resolver);
}

Future<Uint8List> cachedChatMediaBytes(
  String cacheKey,
  Future<Uint8List> Function() loader,
) {
  final key = cacheKey.trim();
  if (key.isEmpty) return loader();
  if (!isDesktopCommOnly) return chatMediaBytesCache.putIfAbsent(key, loader);
  return _bytes.load(key, loader);
}

void trimDesktopChatMedia() {
  if (isDesktopCommOnly) _bytes.trim(12 << 20);
}

void invalidateChatMediaCache({String? objectKey}) {
  final key = objectKey?.trim() ?? '';
  if (key.isEmpty) return;
  _urls.remove(key);
  _bytes.remove(key);
}
