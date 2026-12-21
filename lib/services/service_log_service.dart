import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'local_store.dart';

/// Persistent, sanitized operational log for startup, auth, work, device,
/// outbound requests, and service health checks. Never stores tokens,
/// passwords, URLs with secrets, coordinates, or user-authored post bodies.
class ServiceLogEntry {
  final String at;
  final String category;
  final String level;
  final String code;
  final String message;
  final int? durationMs;
  final int? maxDurationMs;
  final int count;

  const ServiceLogEntry({
    required this.at,
    required this.category,
    required this.level,
    required this.code,
    required this.message,
    this.durationMs,
    this.maxDurationMs,
    this.count = 1,
  });

  int? get peakDurationMs => maxDurationMs ?? durationMs;

  Map<String, dynamic> toJson() => {
        'at': at,
        'category': category,
        'level': level,
        'code': code,
        'message': message,
        if (durationMs != null) 'duration_ms': durationMs,
        if (maxDurationMs != null && maxDurationMs != durationMs)
          'max_duration_ms': maxDurationMs,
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
    final maxDuration = raw['max_duration_ms'];
    final count = raw['count'];
    final safeDuration = duration is int && duration >= 0 ? duration : null;
    final safeMax = maxDuration is int && maxDuration >= 0
        ? maxDuration
        : safeDuration;
    return ServiceLogEntry(
      at: at,
      category: category,
      level: level,
      code: code,
      message: message,
      durationMs: safeDuration,
      maxDurationMs: safeMax,
      count: count is int && count > 0 ? count : 1,
    );
  }
}

abstract final class ServiceLog {
  static const storageKey = 'suho_service_logs_v1';
  static const maxEntries = 150;
  static const dedupeLookback = 8;
  static const dedupeWindow = Duration(seconds: 60);
  static const slowThresholdMs = 3000;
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
  static bool _dirty = false;
  static int _writeCount = 0;
  static Future<void>? _activeDrain;

  static List<ServiceLogEntry> get entries => List.unmodifiable(_entries);

  @visibleForTesting
  static int get debugWriteCount => _writeCount;

  @visibleForTesting
  static void configureStore(LocalStore store) {
    _store = store;
    _entries.clear();
    _loaded = false;
    _dirty = false;
    _writeCount = 0;
    _activeDrain = null;
    revision.value++;
  }

  static Future<void> flush() => _activeDrain ?? Future<void>.value();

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
      final nowUtc = DateTime.now().toUtc();
      final now = nowUtc.toIso8601String();
      final safeMessage = _sanitizeMessage(message);
      final safeDuration =
          durationMs != null && durationMs >= 0 && durationMs <= 600000
              ? durationMs
              : null;

      // Multi-slot sliding window deduplication collapses interleaved A/B polling.
      final minIdx = math.max(0, _entries.length - dedupeLookback);
      for (var i = _entries.length - 1; i >= minIdx; i--) {
        final candidate = _entries[i];
        if (candidate.category != category ||
            candidate.code != code ||
            candidate.level != level) {
          continue;
        }
        final candidateAt = DateTime.tryParse(candidate.at);
        if (candidateAt != null &&
            nowUtc.difference(candidateAt) < dedupeWindow) {
          final prevPeak = candidate.peakDurationMs;
          final nextPeak = safeDuration == null
              ? prevPeak
              : (prevPeak == null
                  ? safeDuration
                  : math.max(prevPeak, safeDuration));
          final merged = ServiceLogEntry(
            at: now,
            category: category,
            level: level,
            code: code,
            message: safeMessage,
            durationMs: safeDuration ?? candidate.durationMs,
            maxDurationMs: nextPeak,
            count: candidate.count + 1,
          );
          _entries
            ..removeAt(i)
            ..add(merged);
          revision.value++;
          _markDirty();
          return;
        }
        break;
      }

      _entries.add(ServiceLogEntry(
        at: now,
        category: category,
        level: level,
        code: code,
        message: safeMessage,
        durationMs: safeDuration,
        maxDurationMs: safeDuration,
      ));
      if (_entries.length > maxEntries) {
        _entries.removeRange(0, _entries.length - maxEntries);
      }
      revision.value++;
      _markDirty();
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
    final isSlow = durationMs != null && durationMs >= slowThresholdMs;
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
    final effectiveOutcome = (outcome == null || outcome.isEmpty) && isSlow
        ? '지연 응답'
        : outcome;
    final statusPart = statusCode != null
        ? 'HTTP $statusCode'
        : (effectiveOutcome ?? '연결 실패');
    final extraPart = statusCode != null &&
            effectiveOutcome != null &&
            effectiveOutcome.isNotEmpty
        ? ' ($effectiveOutcome)'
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

  /// Coalesces rapid bursts of [record] calls within the same microtask or
  /// while an encrypted storage write is already in flight into a single
  /// JSON serialization + single disk write (uses microtasks only, zero Timers).
  static void _markDirty() {
    _dirty = true;
    _activeDrain ??= Future<void>.microtask(_drainLoop);
  }

  static Future<void> _drainLoop() async {
    final store = _store;
    try {
      while (_dirty && identical(store, _store)) {
        _dirty = false;
        final snapshot =
            jsonEncode(_entries.map((entry) => entry.toJson()).toList());
        try {
          if (_entries.isEmpty) {
            await store.delete(storageKey);
          } else {
            _writeCount++;
            await store.write(storageKey, snapshot);
          }
        } catch (_) {}
      }
    } finally {
      if (identical(store, _store)) {
        _activeDrain = null;
        if (_dirty) {
          _activeDrain = Future<void>.microtask(_drainLoop);
        }
      }
    }
  }

  /// Removes only routine `info` logs while preserving `warning` and `error`
  /// entries for troubleshooting.
  static Future<int> clearInfoOnly() async {
    final before = _entries.length;
    _entries.removeWhere((e) => e.level == 'info');
    final removed = before - _entries.length;
    if (removed > 0) {
      revision.value++;
      _markDirty();
    }
    await flush();
    return removed;
  }

  static Future<void> clear() async {
    _entries.clear();
    _dirty = false;
    revision.value++;
    final store = _store;
    final current = _activeDrain;
    if (current != null) {
      try {
        await current;
      } catch (_) {}
    }
    _dirty = false;
    try {
      await store.delete(storageKey);
    } catch (_) {}
  }

  static Map<String, dynamic> computeSummary() {
    final counts = <String, int>{'info': 0, 'warning': 0, 'error': 0};
    var requestTotal = 0,
        requestErrors = 0,
        slowRequests = 0,
        durationSum = 0,
        durationSamples = 0,
        maxDuration = 0;
    for (final e in _entries) {
      counts[e.level] = (counts[e.level] ?? 0) + e.count;
      if (e.category == 'request') {
        requestTotal += e.count;
        if (e.level == 'error') requestErrors += e.count;
        final peak = e.peakDurationMs;
        if (peak != null && peak >= slowThresholdMs) {
          slowRequests++;
        }
        if (peak != null && peak > maxDuration) {
          maxDuration = peak;
        }
        if (e.durationMs != null) {
          durationSum += e.durationMs!;
          durationSamples++;
        }
      }
    }
    return {
      'counts': counts,
      'request_summary': {
        'total': requestTotal,
        'errors': requestErrors,
        'slow': slowRequests,
        'avg_duration_ms': durationSamples == 0
            ? null
            : (durationSum / durationSamples).round(),
        'max_duration_ms': durationSamples == 0 ? null : maxDuration,
      },
    };
  }

  static String exportJson({
    required String traceId,
    required String appVersion,
    Map<String, dynamic>? health,
  }) {
    final stats = computeSummary();
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'suho_angel',
      'version': appVersion,
      'trace': traceId,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'summary': stats['counts'],
      'request_summary': stats['request_summary'],
      if (health != null) 'health_check': health,
      'logs': _entries.reversed.map((e) => e.toJson()).toList(),
    });
  }

  static String exportTextSummary({
    required String traceId,
    required String appVersion,
    Map<String, dynamic>? health,
  }) {
    final stats = computeSummary();
    final counts = stats['counts'] as Map<String, int>;
    final req = stats['request_summary'] as Map<String, dynamic>;
    final out = StringBuffer()
      ..writeln('[수호천사 서비스 진단 요약]')
      ..writeln('버전: v$appVersion (${kIsWeb ? 'web' : defaultTargetPlatform.name})')
      ..writeln('추적 번호: $traceId')
      ..writeln(
          '상태 집계: 정상 ${counts['info']}건 · 주의 ${counts['warning']}건 · 오류 ${counts['error']}건')
      ..writeln('서버 요청: 총 ${req['total']}건 · 오류 ${req['errors']}건'
          '${req['avg_duration_ms'] != null ? ' · 평균 ${req['avg_duration_ms']}ms · 최대 ${req['max_duration_ms']}ms' : ''}'
          '${(req['slow'] as int) > 0 ? ' · 지연 ${req['slow']}건' : ''}');
    if (health != null && health['items'] is List) {
      out.writeln('연결 점검: ${health['all_ok'] == true ? '모두 정상' : '일부 확인 필요'}');
      for (final item in (health['items'] as List).whereType<Map>()) {
        out.writeln(
            '- ${item['name']}: ${item['status'] ?? '연결 실패'} (${item['ms']}ms)');
      }
    }
    final recentIssues = _entries.reversed
        .where((e) => e.level != 'info')
        .take(8)
        .toList();
    if (recentIssues.isNotEmpty) {
      out.writeln('최근 주의·오류:');
      for (final e in recentIssues) {
        final t = DateTime.tryParse(e.at)?.toLocal();
        final stamp = t == null
            ? e.at
            : '${t.month.toString().padLeft(2, '0')}/${t.day.toString().padLeft(2, '0')} '
                '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
        out.writeln(
            '- [$stamp] ${e.code}: ${e.message}${e.count > 1 ? ' (${e.count}회)' : ''}');
      }
    }
    return out.toString().trimRight();
  }
}
