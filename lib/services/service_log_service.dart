import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'local_store.dart';

/// Persistent, sanitized operational log for startup, auth, work, device, and
/// service health checks. Never stores tokens, passwords, URLs with secrets,
/// or user-authored post bodies.
class ServiceLogEntry {
  final String at;
  final String category;
  final String level;
  final String code;
  final String message;
  final int? durationMs;
  final int count;

  const ServiceLogEntry({
    required this.at,
    required this.category,
    required this.level,
    required this.code,
    required this.message,
    this.durationMs,
    this.count = 1,
  });

  Map<String, dynamic> toJson() => {
        'at': at,
        'category': category,
        'level': level,
        'code': code,
        'message': message,
        if (durationMs != null) 'duration_ms': durationMs,
        'count': count,
      };

  static ServiceLogEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = raw['at'];
    final category = raw['category'];
    final level = raw['level'];
    final code = raw['code'];
    final message = raw['message'];
    if (at is! String ||
        DateTime.tryParse(at) == null ||
        category is! String ||
        !ServiceLog.categories.containsKey(category) ||
        level is! String ||
        !ServiceLog.levels.containsKey(level) ||
        code is! String ||
        !ServiceLog._safeCode.hasMatch(code) ||
        message is! String ||
        message.isEmpty ||
        message.length > 160) {
      return null;
    }
    final duration = raw['duration_ms'];
    final count = raw['count'];
    return ServiceLogEntry(
      at: at,
      category: category,
      level: level,
      code: code,
      message: message,
      durationMs: duration is int && duration >= 0 ? duration : null,
      count: count is int && count > 0 ? count : 1,
    );
  }
}

abstract final class ServiceLog {
  static const storageKey = 'suho_service_logs_v1';
  static const maxEntries = 150;
  static final _safeCode = RegExp(r'^[A-Za-z0-9_.-]{1,48}$');
  static final _secretLike = RegExp(
      r'(bearer\s+\S+|eyJ[A-Za-z0-9_-]{10,}|[a-f0-9]{64})',
      caseSensitive: false);

  static const categories = <String, String>{
    'startup': '구동',
    'auth': '인증',
    'work': '근무',
    'device': '수거기',
    'request': '서버 요청',
    'network': '서비스 점검',
  };

  static const levels = <String, String>{
    'info': '정상',
    'warning': '주의',
    'error': '오류',
  };

  static LocalStore _store = const SecureLocalStore();
  static final List<ServiceLogEntry> _entries = [];
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static bool _loaded = false;
  static Future<void> _queue = Future<void>.value();

  static List<ServiceLogEntry> get entries => List.unmodifiable(_entries);

  @visibleForTesting
  static void configureStore(LocalStore store) {
    _store = store;
    _entries.clear();
    _loaded = false;
    _queue = Future<void>.value();
    revision.value++;
  }

  static Future<void> flush() => _queue;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _store.read(storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final restored =
          decoded.map(ServiceLogEntry.tryFromJson).whereType<ServiceLogEntry>();
      // Merge restored history behind any early startup entries already logged.
      final current = List<ServiceLogEntry>.of(_entries);
      _entries
        ..clear()
        ..addAll(restored)
        ..addAll(current);
      if (_entries.length > maxEntries) {
        _entries.removeRange(0, _entries.length - maxEntries);
      }
      revision.value++;
    } catch (_) {
      // Corrupted or unavailable storage must never interrupt app operation.
    }
  }

  static String _sanitizeMessage(String text) {
    final cleaned = text.replaceAll(_secretLike, '[REDACTED]').trim();
    if (cleaned.isEmpty) return '상태 이벤트';
    return cleaned.length > 140 ? '${cleaned.substring(0, 140)}…' : cleaned;
  }

  static void record({
    required String category,
    required String code,
    required String message,
    String level = 'info',
    int? durationMs,
  }) {
    try {
      if (!categories.containsKey(category) ||
          !levels.containsKey(level) ||
          !_safeCode.hasMatch(code)) {
        return;
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final safeMessage = _sanitizeMessage(message);
      final safeDuration =
          durationMs != null && durationMs >= 0 && durationMs <= 600000
              ? durationMs
              : null;

      if (_entries.isNotEmpty) {
        final last = _entries.last;
        final lastAt = DateTime.tryParse(last.at);
        if (last.category == category &&
            last.code == code &&
            last.level == level &&
            lastAt != null &&
            DateTime.now().toUtc().difference(lastAt) <
                const Duration(seconds: 60)) {
          _entries[_entries.length - 1] = ServiceLogEntry(
            at: now,
            category: category,
            level: level,
            code: code,
            message: safeMessage,
            durationMs: safeDuration ?? last.durationMs,
            count: last.count + 1,
          );
          revision.value++;
          _scheduleSave();
          return;
        }
      }

      _entries.add(ServiceLogEntry(
        at: now,
        category: category,
        level: level,
        code: code,
        message: safeMessage,
        durationMs: safeDuration,
      ));
      if (_entries.length > maxEntries) {
        _entries.removeRange(0, _entries.length - maxEntries);
      }
      revision.value++;
      _scheduleSave();
    } catch (_) {
      // Service logging is strictly non-fatal.
    }
  }

  /// Records an outbound HTTP request using only sanitized method, route/action,
  /// status code, fixed outcome label, and elapsed duration. Never pass URLs
  /// with query parameters, headers, credentials, coordinates, or payloads.
  static void recordRequest({
    required String method,
    required String target,
    int? statusCode,
    int? durationMs,
    String? outcome,
    String? level,
  }) {
    final safeMethod = method.trim().toUpperCase();
    if (!const {'GET', 'POST', 'PUT', 'DELETE'}.contains(safeMethod)) return;
    final cleanTarget = target
        .split('?')
        .first
        .split('#')
        .first
        .replaceAll(RegExp(r'[^A-Za-z0-9/_:-]'), '')
        .trim();
    if (cleanTarget.isEmpty) return;
    final resolvedLevel = level ??
        (statusCode == null
            ? 'error'
            : statusCode >= 500
                ? 'error'
                : statusCode >= 400
                    ? 'warning'
                    : 'info');
    final codeSuffix = cleanTarget
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final rawCode = 'REQ-$safeMethod-$codeSuffix';
    final safeCode = rawCode.length > 48 ? rawCode.substring(0, 48) : rawCode;
    final statusPart =
        statusCode != null ? 'HTTP $statusCode' : (outcome ?? '연결 실패');
    final extraPart =
        statusCode != null && outcome != null && outcome.isNotEmpty
            ? ' ($outcome)'
            : '';
    record(
      category: 'request',
      level: resolvedLevel,
      code: safeCode,
      message: '$safeMethod $cleanTarget → $statusPart$extraPart',
      durationMs: durationMs,
    );
  }

  static void recordDiagnostic(
      String area, String code, String errorId, String title) {
    final category = switch (area) {
      'session' || 'access' => 'auth',
      'work_history' || 'work_submit' => 'work',
      'device_history' || 'device_query' => 'device',
      _ => 'startup',
    };
    final level = code.endsWith('failed')
        ? 'error'
        : const {
            'login_rejected',
            'assignment_missing',
            'response_invalid',
            'duplicate_blocked',
            'access_retry',
          }.contains(code)
            ? 'warning'
            : 'info';
    record(
      category: category,
      level: level,
      code: errorId,
      message: '$title ($errorId)',
    );
  }

  static void _scheduleSave() {
    final snapshot =
        jsonEncode(_entries.map((entry) => entry.toJson()).toList());
    _queue = _queue.then((_) async {
      try {
        await _store.write(storageKey, snapshot);
      } catch (_) {}
    });
  }

  static Future<void> clear() async {
    _entries.clear();
    revision.value++;
    _queue = _queue.then((_) async {
      try {
        await _store.delete(storageKey);
      } catch (_) {}
    });
    await _queue;
  }

  static String exportJson({
    required String traceId,
    required String appVersion,
    Map<String, dynamic>? health,
  }) {
    final counts = <String, int>{'info': 0, 'warning': 0, 'error': 0};
    var requestTotal = 0, requestErrors = 0, durationSum = 0, durationSamples = 0;
    for (final e in _entries) {
      counts[e.level] = (counts[e.level] ?? 0) + e.count;
      if (e.category == 'request') {
        requestTotal += e.count;
        if (e.level == 'error') requestErrors += e.count;
        if (e.durationMs != null) {
          durationSum += e.durationMs!;
          durationSamples++;
        }
      }
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'suho_angel',
      'version': appVersion,
      'trace': traceId,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'summary': counts,
      'request_summary': {
        'total': requestTotal,
        'errors': requestErrors,
        'avg_duration_ms':
            durationSamples == 0 ? null : (durationSum / durationSamples).round(),
      },
      if (health != null) 'health_check': health,
      'logs': _entries.reversed.map((e) => e.toJson()).toList(),
    });
  }
}
