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
  final String? firstAt;
  final String category;
  final String level;
  final String code;
  final String message;
  final int? durationMs;
  final int? minDurationMs;
  final int? avgDurationMs;
  final int? maxDurationMs;
  final String? method;
  final String? target;
  final int? statusCode;
  final String? outcome;
  final int count;

  const ServiceLogEntry({
    required this.at,
    this.firstAt,
    required this.category,
    required this.level,
    required this.code,
    required this.message,
    this.durationMs,
    this.minDurationMs,
    this.avgDurationMs,
    this.maxDurationMs,
    this.method,
    this.target,
    this.statusCode,
    this.outcome,
    this.count = 1,
  });

  int? get peakDurationMs => maxDurationMs ?? durationMs;

  Map<String, dynamic> toJson() => {
        'at': at,
        if (firstAt != null && firstAt != at) 'first_at': firstAt,
        'category': category,
        'level': level,
        'code': code,
        'message': message,
        if (method != null) 'method': method,
        if (target != null) 'target': target,
        if (statusCode != null) 'status_code': statusCode,
        if (outcome != null) 'outcome': outcome,
        if (durationMs != null) 'duration_ms': durationMs,
        if (minDurationMs != null && minDurationMs != durationMs)
          'min_duration_ms': minDurationMs,
        if (avgDurationMs != null && count > 1)
          'avg_duration_ms': avgDurationMs,
        if (maxDurationMs != null && maxDurationMs != durationMs)
          'max_duration_ms': maxDurationMs,
        'count': count,
      };

  static ServiceLogEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = raw['at'];
    final firstAtRaw = raw['first_at'];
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
    final safeFirstAt =
        firstAtRaw is String && DateTime.tryParse(firstAtRaw) != null
            ? firstAtRaw
            : at;
    final duration = raw['duration_ms'];
    final minDuration = raw['min_duration_ms'];
    final avgDuration = raw['avg_duration_ms'];
    final maxDuration = raw['max_duration_ms'];
    final methodRaw = raw['method'];
    final targetRaw = raw['target'];
    final statusRaw = raw['status_code'];
    final outcomeRaw = raw['outcome'];
    final count = raw['count'];
    final safeDuration = duration is int && duration >= 0 ? duration : null;
    final safeMin =
        minDuration is int && minDuration >= 0 ? minDuration : safeDuration;
    final safeAvg =
        avgDuration is int && avgDuration >= 0 ? avgDuration : safeDuration;
    final safeMax =
        maxDuration is int && maxDuration >= 0 ? maxDuration : safeDuration;
    final safeMethod = methodRaw is String &&
            const {'GET', 'POST', 'PUT', 'DELETE'}.contains(methodRaw)
        ? methodRaw
        : null;
    final safeTarget = targetRaw is String &&
            targetRaw.length <= 64 &&
            RegExp(r'^[A-Za-z0-9/_:-]+$').hasMatch(targetRaw)
        ? targetRaw
        : null;
    final safeStatus =
        statusRaw is int && statusRaw >= 100 && statusRaw <= 599
            ? statusRaw
            : null;
    final safeOutcome =
        outcomeRaw is String && outcomeRaw.isNotEmpty && outcomeRaw.length <= 48
            ? ServiceLog._sanitizeMessage(outcomeRaw)
            : null;
    return ServiceLogEntry(
      at: at,
      firstAt: safeFirstAt,
      category: category,
      level: level,
      code: code,
      message: message,
      durationMs: safeDuration,
      minDurationMs: safeMin,
      avgDurationMs: safeAvg,
      maxDurationMs: safeMax,
      method: safeMethod,
      target: safeTarget,
      statusCode: safeStatus,
      outcome: safeOutcome,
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
    String? method,
    String? target,
    int? statusCode,
    String? outcome,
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
      final safeStatus =
          statusCode != null && statusCode >= 100 && statusCode <= 599
              ? statusCode
              : null;
      final safeOutcome =
          outcome != null && outcome.trim().isNotEmpty
              ? _sanitizeMessage(outcome)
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
          final prevMin = candidate.minDurationMs ?? candidate.durationMs;
          final nextPeak = safeDuration == null
              ? prevPeak
              : (prevPeak == null
                  ? safeDuration
                  : math.max(prevPeak, safeDuration));
          final nextMin = safeDuration == null
              ? prevMin
              : (prevMin == null
                  ? safeDuration
                  : math.min(prevMin, safeDuration));
          final nextCount = candidate.count + 1;
          final prevAvg = candidate.avgDurationMs ?? candidate.durationMs;
          final nextAvg = safeDuration == null
              ? prevAvg
              : (prevAvg == null
                  ? safeDuration
                  : ((prevAvg * candidate.count + safeDuration) / nextCount)
                      .round());
          final merged = ServiceLogEntry(
            at: now,
            firstAt: candidate.firstAt ?? candidate.at,
            category: category,
            level: level,
            code: code,
            message: safeMessage,
            durationMs: safeDuration ?? candidate.durationMs,
            minDurationMs: nextMin,
            avgDurationMs: nextAvg,
            maxDurationMs: nextPeak,
            method: method ?? candidate.method,
            target: target ?? candidate.target,
            statusCode: safeStatus ?? candidate.statusCode,
            outcome: safeOutcome ?? candidate.outcome,
            count: nextCount,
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
        firstAt: now,
        category: category,
        level: level,
        code: code,
        message: safeMessage,
        durationMs: safeDuration,
        minDurationMs: safeDuration,
        avgDurationMs: safeDuration,
        maxDurationMs: safeDuration,
        method: method,
        target: target,
        statusCode: safeStatus,
        outcome: safeOutcome,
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
      method: safeMethod,
      target: cleanTarget,
      statusCode: statusCode,
      outcome: effectiveOutcome,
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

  static int? _computeP95(List<int> samples) {
    if (samples.isEmpty) return null;
    final sorted = List<int>.of(samples)..sort();
    final idx =
        (sorted.length * 0.95).ceil().clamp(1, sorted.length) - 1;
    return sorted[idx];
  }

  /// Provides sanitized cause and remediation guidance for an operational or
  /// HTTP request log entry.
  static ({String cause, String guidance}) describeEntry(
      ServiceLogEntry entry) {
    final code = entry.code;
    final outcome = entry.outcome ?? '';
    if (code == 'BOOT-PREF-FALLBACK') {
      return (
        cause: '기기 보안 저장소 초기 응답이 3초를 초과해 기본 화면 테마로 안전 구동했습니다.',
        guidance: '브라우저 개인정보 보호 모드 또는 기기 저장 공간 부족 여부를 확인해 주세요.',
      );
    }
    if (code == 'FLUTTER-ERR' || code == 'PLATFORM-ERR') {
      return (
        cause: '화면 렌더링 또는 비동기 런타임 예외를 앱 보호 가드가 가로챘습니다.',
        guidance: '진행 중인 근무 기록은 보존됩니다. 반복 발생 시 서비스 로그 리포트를 복사해 전달해 주세요.',
      );
    }
    if (code == 'WORK-STATUS-7' || outcome.contains('ret=7')) {
      return (
        cause: '서버에서 현재 새 작업을 시작할 수 없는 상태(응답 코드 7, 휴무·근무 시간 외·완료 후 등)를 안내했습니다.',
        guidance: '통신 오류가 아닌 정상 근무 상태 안내입니다. 당일 완료 영수증이 있으면 완료 화면이 자동 복원됩니다.',
      );
    }
    if (code == 'SUBMIT-203') {
      return (
        cause: '동일 근무 결과의 중복 전송 요청이 로컬 보호 장치에 의해 차단되었습니다.',
        guidance: '이미 전송 중이거나 서버 저장이 확인된 결과이므로 추가 조치가 필요하지 않습니다.',
      );
    }
    if (code == 'SUBMIT-202') {
      return (
        cause: '근무 결과 전송 응답을 네트워크 지연 등으로 즉시 확인하지 못했습니다.',
        guidance: '자동 중복 재전송은 수행하지 않습니다. 잠시 후 근무 이력·서버 반영 상태를 먼저 확인해 주세요.',
      );
    }
    if (outcome.contains('WX-NOT-CONFIGURED') || outcome.contains('WX-AUTH')) {
      return (
        cause: '기상청 단기예보 API 인증키가 미설정되었거나 활용승인 권한이 확인되지 않았습니다.',
        guidance: '날씨 카드 설정에서 개인 인증키를 입력하거나 서버 KMA_SERVICE_KEY 설정을 확인해 주세요.',
      );
    }
    if (outcome.contains('BUS-KEY-UNREGISTERED') ||
        outcome.contains('BUS-AUTH')) {
      return (
        cause: '국토교통부 TAGO 버스 정보 API 인증키 등록 또는 활용승인이 아직 반영되지 않았습니다.',
        guidance: '공공데이터포털 TAGO 활용승인 후 서버 TAGO_SERVICE_KEY 환경변수를 갱신해 주세요.',
      );
    }
    if (code.startsWith('DVC-') ||
        code.startsWith('DEVICE-') ||
        code.startsWith('QUERY-') ||
        outcome.startsWith('DVC-')) {
      return (
        cause: '수거기 적재율 조회 또는 서버 공유 기록 동기화 중 연결·배정 확인이 지연되었습니다.',
        guidance: '근무 진행과 퇴근 저장에는 영향을 주지 않습니다. 근무 종료 후 재로그인하거나 잠시 후 다시 조회해 주세요.',
      );
    }
    if (code.startsWith('ACC-') ||
        code.startsWith('ACCESS-') ||
        outcome.startsWith('ACC-')) {
      return (
        cause: '접속 감사 기록 전송 또는 세션 확인이 지연되었습니다.',
        guidance: '원본 근무 서버 로그인은 정상 유지됩니다. 네트워크가 안정되면 자동 재시도됩니다.',
      );
    }
    if (entry.category == 'request') {
      final st = entry.statusCode;
      final peak = entry.peakDurationMs ?? 0;
      if (st == null) {
        return (
          cause: '대상 서버 응답 시간 초과 또는 일시적 네트워크 연결 단절이 발생했습니다.',
          guidance: '모바일 데이터/Wi-Fi 연결 상태를 확인한 뒤 지금 서비스 연결 점검을 실행해 보세요.',
        );
      }
      if (st == 401 || st == 403) {
        return (
          cause: '세션 만료 또는 권한 확인 필요 상태(HTTP $st)입니다.',
          guidance: '진행 중인 근무가 있다면 먼저 마무리한 뒤 다시 로그인해 세션을 갱신해 주세요.',
        );
      }
      if (st >= 500) {
        return (
          cause: '상위 서버 또는 외부 공공 API 일시 장애(HTTP $st)가 감지되었습니다.',
          guidance: '잠시 후 다시 시도해 주세요. 근무 결과 전송 중이었다면 중복 제출 전 서버 반영 여부를 먼저 확인하세요.',
        );
      }
      if (peak >= slowThresholdMs) {
        return (
          cause: '요청은 성공했으나 최대 응답 시간이 ${peak}ms로 기준(${slowThresholdMs}ms)보다 길었습니다.',
          guidance: '무선 신호가 약한 구간이거나 외부 API 응답 지연일 수 있습니다.',
        );
      }
      return (
        cause: '정상 처리된 서버 통신 기록입니다.',
        guidance: '별도 조치가 필요하지 않습니다.',
      );
    }
    if (entry.level == 'error') {
      return (
        cause: '작업 처리 중 오류 이벤트가 기록되었습니다.',
        guidance: '네트워크 및 저장 공간을 확인하고 반복 시 서비스 로그를 복사해 점검해 주세요.',
      );
    }
    if (entry.level == 'warning') {
      return (
        cause: '주의가 필요한 상태 또는 폴백 동작이 기록되었습니다.',
        guidance: '앱 사용은 계속 가능하며 필요 시 연결 점검 버튼으로 서비스 상태를 확인해 주세요.',
      );
    }
    return (
      cause: '정상 구동 및 상태 확인 이력입니다.',
      guidance: '별도 조치가 필요하지 않습니다.',
    );
  }

  static String formatEntryDetail(ServiceLogEntry entry,
      {String Function(String)? formatTime}) {
    final fmt = formatTime ?? ((iso) => iso);
    final info = describeEntry(entry);
    final buf = StringBuffer()
      ..writeln('[수호천사 로그 상세 항목]')
      ..writeln(
          '코드/등급: ${entry.code} (${levels[entry.level] ?? entry.level} · ${categories[entry.category] ?? entry.category})')
      ..writeln('메시지: ${entry.message}');
    if (entry.count > 1 && entry.firstAt != null && entry.firstAt != entry.at) {
      buf.writeln(
          '발생 시각: 최초 ${fmt(entry.firstAt!)} ~ 최근 ${fmt(entry.at)} (총 ${entry.count}회 병합)');
    } else {
      buf.writeln(
          '발생 시각: ${fmt(entry.at)}${entry.count > 1 ? ' (${entry.count}회)' : ''}');
    }
    if (entry.method != null ||
        entry.target != null ||
        entry.statusCode != null ||
        entry.outcome != null) {
      buf.writeln(
          '요청 메타: ${entry.method ?? '-'} ${entry.target ?? '-'} · HTTP ${entry.statusCode ?? '연결 실패'}${entry.outcome != null ? ' (${entry.outcome})' : ''}');
    }
    if (entry.durationMs != null) {
      if (entry.count > 1 &&
          entry.minDurationMs != null &&
          entry.maxDurationMs != null) {
        buf.writeln(
            '응답 시간: 최근 ${entry.durationMs}ms · 최소 ${entry.minDurationMs}ms · 평균 ${entry.avgDurationMs ?? entry.durationMs}ms · 최대 ${entry.maxDurationMs}ms');
      } else if (entry.maxDurationMs != null &&
          entry.maxDurationMs! > entry.durationMs!) {
        buf.writeln(
            '응답 시간: 최근 ${entry.durationMs}ms · 최대 ${entry.maxDurationMs}ms');
      } else {
        buf.writeln('응답 시간: ${entry.durationMs}ms');
      }
    }
    buf
      ..writeln('원인 분석: ${info.cause}')
      ..writeln('권장 조치: ${info.guidance}');
    return buf.toString().trimRight();
  }

  static Map<String, dynamic> computeSummary() {
    final counts = <String, int>{'info': 0, 'warning': 0, 'error': 0};
    final byCategory = <String, Map<String, int>>{
      for (final key in categories.keys)
        key: {'count': 0, 'warnings': 0, 'errors': 0},
    };
    final statusBuckets = <String, int>{
      'ok_2xx': 0,
      'client_4xx': 0,
      'server_5xx': 0,
      'network_err': 0,
    };
    final targetAgg = <String, ({int count, int errors, int sumMs, int samples, int maxMs})>{};
    final requestDurations = <int>[];
    var requestTotal = 0,
        requestErrors = 0,
        slowRequests = 0,
        durationSum = 0,
        durationSamples = 0,
        maxDuration = 0;
    int? minDuration;

    for (final e in _entries) {
      counts[e.level] = (counts[e.level] ?? 0) + e.count;
      final catStat = byCategory[e.category];
      if (catStat != null) {
        catStat['count'] = (catStat['count'] ?? 0) + e.count;
        if (e.level == 'warning') {
          catStat['warnings'] = (catStat['warnings'] ?? 0) + e.count;
        } else if (e.level == 'error') {
          catStat['errors'] = (catStat['errors'] ?? 0) + e.count;
        }
      }
      if (e.category == 'request') {
        requestTotal += e.count;
        if (e.level == 'error') requestErrors += e.count;
        final st = e.statusCode;
        if (st == null) {
          statusBuckets['network_err'] =
              (statusBuckets['network_err'] ?? 0) + e.count;
        } else if (st >= 500) {
          statusBuckets['server_5xx'] =
              (statusBuckets['server_5xx'] ?? 0) + e.count;
        } else if (st >= 400) {
          statusBuckets['client_4xx'] =
              (statusBuckets['client_4xx'] ?? 0) + e.count;
        } else if (st >= 200 && st < 300) {
          statusBuckets['ok_2xx'] = (statusBuckets['ok_2xx'] ?? 0) + e.count;
        }
        final peak = e.peakDurationMs;
        final low = e.minDurationMs ?? e.durationMs;
        if (peak != null && peak >= slowThresholdMs) {
          slowRequests++;
        }
        if (peak != null && peak > maxDuration) {
          maxDuration = peak;
        }
        if (low != null && (minDuration == null || low < minDuration)) {
          minDuration = low;
        }
        if (e.durationMs != null) {
          final avg = e.avgDurationMs ?? e.durationMs!;
          durationSum += avg;
          durationSamples++;
          requestDurations.add(peak ?? e.durationMs!);
        }
        final tgt = e.target ?? e.code;
        final prev = targetAgg[tgt] ??
            (count: 0, errors: 0, sumMs: 0, samples: 0, maxMs: 0);
        targetAgg[tgt] = (
          count: prev.count + e.count,
          errors: prev.errors + (e.level == 'error' ? e.count : 0),
          sumMs: prev.sumMs + (e.avgDurationMs ?? e.durationMs ?? 0),
          samples: prev.samples + (e.durationMs != null ? 1 : 0),
          maxMs: math.max(prev.maxMs, peak ?? 0),
        );
      }
    }
    final byTarget = <String, Map<String, dynamic>>{};
    final sortedTargets = targetAgg.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count));
    for (final entry in sortedTargets) {
      final v = entry.value;
      byTarget[entry.key] = {
        'count': v.count,
        'errors': v.errors,
        'avg_duration_ms':
            v.samples == 0 ? null : (v.sumMs / v.samples).round(),
        'max_duration_ms': v.samples == 0 ? null : v.maxMs,
      };
    }
    return {
      'counts': counts,
      'by_category': byCategory,
      'request_summary': {
        'total': requestTotal,
        'errors': requestErrors,
        'slow': slowRequests,
        'min_duration_ms': durationSamples == 0 ? null : minDuration,
        'avg_duration_ms': durationSamples == 0
            ? null
            : (durationSum / durationSamples).round(),
        'p95_duration_ms': _computeP95(requestDurations),
        'max_duration_ms': durationSamples == 0 ? null : maxDuration,
        'status_buckets': statusBuckets,
        'by_target': byTarget,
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
      'by_category': stats['by_category'],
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
    final sb = req['status_buckets'] as Map<String, int>;
    final byTarget = req['by_target'] as Map<String, Map<String, dynamic>>;
    final out = StringBuffer()
      ..writeln('[수호천사 서비스 진단 요약]')
      ..writeln('버전: v$appVersion (${kIsWeb ? 'web' : defaultTargetPlatform.name})')
      ..writeln('추적 번호: $traceId')
      ..writeln(
          '상태 집계: 정상 ${counts['info']}건 · 주의 ${counts['warning']}건 · 오류 ${counts['error']}건')
      ..writeln('서버 요청: 총 ${req['total']}건 · 오류 ${req['errors']}건'
          '${req['avg_duration_ms'] != null ? ' · 평균 ${req['avg_duration_ms']}ms · P95 ${req['p95_duration_ms']}ms · 최대 ${req['max_duration_ms']}ms' : ''}'
          '${(req['slow'] as int) > 0 ? ' · 지연 ${req['slow']}건' : ''}');
    if ((req['total'] as int) > 0) {
      out.writeln(
          'HTTP 분포: 2xx ${sb['ok_2xx']}건 · 4xx ${sb['client_4xx']}건 · 5xx ${sb['server_5xx']}건 · 연결실패 ${sb['network_err']}건');
    }
    if (byTarget.isNotEmpty) {
      out.writeln('대상별 요청 통계:');
      for (final item in byTarget.entries.take(6)) {
        final v = item.value;
        out.writeln(
            '- ${item.key}: ${v['count']}건 (오류 ${v['errors']}건${v['avg_duration_ms'] != null ? ', 평균 ${v['avg_duration_ms']}ms, 최대 ${v['max_duration_ms']}ms' : ''})');
      }
    }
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
        final info = describeEntry(e);
        out.writeln(
            '- [$stamp] ${e.code}: ${e.message}${e.count > 1 ? ' (${e.count}회)' : ''} → ${info.guidance}');
      }
    }
    return out.toString().trimRight();
  }
}
