import 'dart:convert';
import 'local_store.dart';

/// Account-isolated local post bookmarks stored only on this device.
/// Falls back gracefully to an in-memory set if device storage is unavailable.
class CommunityBookmarkService {
  CommunityBookmarkService({LocalStore? store})
      : store = store ?? const SecureLocalStore();

  static const maxBookmarks = 200;
  static final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]{1,80}$');
  static Future<void> _writes = Future<void>.value();

  final LocalStore store;
  final Map<int, List<String>> _memoryFallback = {};

  String _key(int user) => 'community_bookmarks_$user';

  Future<Set<String>> load(int? user) async {
    final account = user ?? 0;
    try {
      await _writes;
      final raw = await store.read(_key(account));
      if (raw == null || raw.isEmpty) {
        return Set<String>.of(_memoryFallback[account] ?? const []);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return {};
      final valid = decoded
          .whereType<String>()
          .where(_safeId.hasMatch)
          .take(maxBookmarks)
          .toList();
      _memoryFallback[account] = valid;
      return valid.toSet();
    } catch (_) {
      return Set<String>.of(_memoryFallback[account] ?? const []);
    }
  }

  Future<Set<String>> toggle(int? user, String postId) async {
    final account = user ?? 0;
    if (!_safeId.hasMatch(postId)) return load(account);
    late Set<String> updatedSet;
    await _queue(() async {
      final current = (await _readOrdered(account)).toList();
      if (current.contains(postId)) {
        current.remove(postId);
      } else {
        current.insert(0, postId);
        if (current.length > maxBookmarks) {
          current.removeRange(maxBookmarks, current.length);
        }
      }
      _memoryFallback[account] = current;
      updatedSet = current.toSet();
      try {
        if (current.isEmpty) {
          await store.delete(_key(account));
        } else {
          await store.write(_key(account), jsonEncode(current));
        }
      } catch (_) {
        // Keep in-memory state when device storage is temporarily unavailable.
      }
    });
    return updatedSet;
  }

  Future<List<String>> _readOrdered(int account) async {
    try {
      final raw = await store.read(_key(account));
      if (raw == null || raw.isEmpty) {
        return List<String>.of(_memoryFallback[account] ?? const []);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<String>()
          .where(_safeId.hasMatch)
          .take(maxBookmarks)
          .toList();
    } catch (_) {
      return List<String>.of(_memoryFallback[account] ?? const []);
    }
  }

  Future<void> _queue(Future<void> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
}
