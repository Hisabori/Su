import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/community_config.dart';
import '../services/diagnostic_log.dart';
import '../services/local_store.dart';
import '../services/service_log_service.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import '../widgets/app_activity_indicator.dart';
import '../widgets/ios_controls.dart';
import 'secret_angel_haven_screen.dart';

class ServiceLogScreen extends StatefulWidget {
  const ServiceLogScreen({
    super.key,
    this.client,
    this.store,
  });

  final http.Client? client;
  final LocalStore? store;

  @override
  State<ServiceLogScreen> createState() => _ServiceLogScreenState();
}

class _ServiceLogScreenState extends State<ServiceLogScreen> {
  static const appVersion = '1.31.0+62';
  final search = TextEditingController();
  String selectedCategory = '';
  String selectedLevel = '';
  String query = '';
  bool checkingHealth = false;
  bool showDetailedStats = false;
  Map<String, dynamic>? healthReport;

  @override
  void initState() {
    super.initState();
    ServiceLog.ensureLoaded();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Uri _apiUri(String relativePath) {
    final communityUri = Uri.parse(CommunityConfig.endpoint);
    return communityUri.replace(path: relativePath, query: '', fragment: '');
  }

  Future<Map<String, dynamic>> _probeEndpoint({
    required http.Client client,
    required String name,
    required Uri uri,
    String method = 'GET',
    String? body,
    required bool Function(int status) acceptStatus,
  }) async {
    final watch = Stopwatch()..start();
    try {
      final response = method == 'POST'
          ? await client
              .post(uri,
                  headers: {'Content-Type': 'application/json'}, body: body)
              .timeout(const Duration(seconds: 8))
          : await client.get(uri).timeout(const Duration(seconds: 8));
      watch.stop();
      final ok = acceptStatus(response.statusCode);
      return {
        'name': name,
        'ok': ok,
        'status': response.statusCode,
        'ms': watch.elapsedMilliseconds,
      };
    } catch (_) {
      watch.stop();
      return {
        'name': name,
        'ok': false,
        'status': null,
        'ms': watch.elapsedMilliseconds,
      };
    }
  }

  Future<void> runHealthCheck() async {
    if (checkingHealth) return;
    setState(() => checkingHealth = true);
    final ownClient = widget.client == null;
    final client = widget.client ?? http.Client();
    final store = widget.store ?? const SecureLocalStore();
    try {
      final storageWatch = Stopwatch()..start();
      var storageOk = false;
      try {
        const probeKey = 'suho_health_probe_v1';
        await store
            .write(probeKey, 'ok')
            .timeout(const Duration(seconds: 2));
        storageOk = await store
                .read(probeKey)
                .timeout(const Duration(seconds: 2)) ==
            'ok';
        await store.delete(probeKey).timeout(const Duration(seconds: 2));
      } catch (_) {
        storageOk = false;
      } finally {
        storageWatch.stop();
      }

      final checks = await Future.wait<Map<String, dynamic>>([
        _probeEndpoint(
          client: client,
          name: '점검 게이트 (/api/maintenance)',
          uri: _apiUri('/api/maintenance'),
          acceptStatus: (s) => s == 200,
        ),
        _probeEndpoint(
          client: client,
          name: '커뮤니티 서버 (/api/community)',
          uri: Uri.parse(CommunityConfig.endpoint),
          method: 'POST',
          body: '{"action":"list"}',
          acceptStatus: (s) => s == 200 || s == 401 || s == 403,
        ),
        _probeEndpoint(
          client: client,
          name: '기상청 프록시 (/api/weather)',
          uri: _apiUri('/api/weather').replace(
              queryParameters: const {'lat': '37.5665', 'lon': '126.9780'}),
          acceptStatus: (s) => s == 200,
        ),
      ]);

      final items = <Map<String, dynamic>>[
        {
          'name': '기기 보안 저장소',
          'ok': storageOk,
          'status': storageOk ? '정상' : '제한됨',
          'ms': storageWatch.elapsedMilliseconds,
        },
        ...checks,
      ];
      final failed = items.where((i) => i['ok'] != true).length;
      final report = {
        'checked_at': DateTime.now().toUtc().toIso8601String(),
        'all_ok': failed == 0,
        'items': items,
      };
      ServiceLog.record(
        category: 'network',
        level: failed == 0 ? 'info' : 'warning',
        code: failed == 0 ? 'HEALTH-OK' : 'HEALTH-DEGRADED',
        message: failed == 0
            ? '서비스 연결 점검 정상 (${items.length}/${items.length})'
            : '서비스 연결 점검 일부 확인 필요 (실패 $failed/${items.length})',
      );
      if (mounted) setState(() => healthReport = report);
    } finally {
      if (ownClient) client.close();
      if (mounted) setState(() => checkingHealth = false);
    }
  }

  Future<void> copySummaryText() async {
    final payload = ServiceLog.exportTextSummary(
      traceId: DiagnosticLog.traceId,
      appVersion: appVersion,
      health: healthReport,
    );
    await Clipboard.setData(ClipboardData(text: payload));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('서비스 진단 요약 텍스트를 클립보드에 복사했습니다.')),
      );
    }
  }

  Future<void> copyLogs() async {
    final payload = ServiceLog.exportJson(
      traceId: DiagnosticLog.traceId,
      appVersion: appVersion,
      health: healthReport,
    );
    await Clipboard.setData(ClipboardData(text: payload));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('서비스 로그 리포트를 클립보드에 복사했습니다.')),
      );
    }
  }

  Future<void> copySingleEntry(ServiceLogEntry entry) async {
    final text =
        ServiceLog.formatEntryDetail(entry, formatTime: _formatTime);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('선택한 로그 상세 항목을 복사했습니다.')),
      );
    }
  }

  Future<void> copySingleEntryJson(ServiceLogEntry entry) async {
    final payload =
        const JsonEncoder.withIndent('  ').convert(entry.toJson());
    await Clipboard.setData(ClipboardData(text: payload));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('선택한 로그 JSON을 복사했습니다.')),
      );
    }
  }

  Widget _detailRow(BuildContext context, String label, String value) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppStyle.mutedOf(context),
                ),
              ),
            ),
            Expanded(
              child: SelectableText(
                value,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppStyle.inkOf(context),
                ),
              ),
            ),
          ],
        ),
      );

  Future<void> _showEntryDetailSheet(
      BuildContext context, ServiceLogEntry entry) async {
    final info = ServiceLog.describeEntry(entry);
    final levelLabel = ServiceLog.levels[entry.level] ?? entry.level;
    final categoryLabel =
        ServiceLog.categories[entry.category] ?? entry.category;
    final hasWindow = entry.count > 1 &&
        entry.firstAt != null &&
        entry.firstAt != entry.at;
    final timeSummary = hasWindow
        ? '최초 ${_formatTime(entry.firstAt!)} → 최근 ${_formatTime(entry.at)} (${entry.count}회 병합)'
        : '${_formatTime(entry.at)}${entry.count > 1 ? ' (${entry.count}회)' : ''}';
    String? latencySummary;
    if (entry.durationMs != null) {
      if (entry.count > 1 &&
          entry.minDurationMs != null &&
          entry.maxDurationMs != null) {
        latencySummary =
            '최근 ${entry.durationMs}ms · 최소 ${entry.minDurationMs}ms · 평균 ${entry.avgDurationMs ?? entry.durationMs}ms · 최대 ${entry.maxDurationMs}ms';
      } else if (entry.maxDurationMs != null &&
          entry.maxDurationMs! > entry.durationMs!) {
        latencySummary =
            '최근 ${entry.durationMs}ms · 최대 ${entry.maxDurationMs}ms';
      } else {
        latencySummary = '${entry.durationMs}ms';
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppStyle.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    _levelIcon(entry.level),
                    size: 20,
                    color: _levelColor(sheet, entry.level),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '로그 상세 분석',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppStyle.inkOf(sheet),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '상세 닫기',
                    onPressed: () => Navigator.pop(sheet),
                    icon: const AppSymbol(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _pill(sheet, levelLabel, _levelColor(sheet, entry.level)),
                  _pill(sheet, categoryLabel, AppStyle.blueOf(sheet)),
                  if (entry.statusCode != null)
                    _pill(sheet, 'HTTP ${entry.statusCode}',
                        _levelColor(sheet, entry.level)),
                  if ((entry.peakDurationMs ?? 0) >=
                      ServiceLog.slowThresholdMs)
                    _pill(sheet, '지연 요청', const Color(0xFFD97706)),
                ],
              ),
              const SizedBox(height: 14),
              _detailRow(sheet, '이벤트 코드', entry.code),
              _detailRow(sheet, '메시지', entry.message),
              _detailRow(sheet, '발생 시각', timeSummary),
              if (entry.method != null || entry.target != null)
                _detailRow(sheet, '요청 경로',
                    '${entry.method ?? '-'} ${entry.target ?? '-'}'),
              if (entry.outcome != null)
                _detailRow(sheet, '처리 결과', entry.outcome!),
              if (latencySummary != null)
                _detailRow(sheet, '응답 시간', latencySummary),
              const Divider(height: 24),
              _detailRow(sheet, '원인 분석', info.cause),
              _detailRow(sheet, '권장 조치', info.guidance),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  AppButton.outlinedIcon(
                    onPressed: () {
                      Navigator.pop(sheet);
                      copySingleEntry(entry);
                    },
                    icon: const AppSymbol(Icons.subject_outlined, size: 18),
                    label: const Text('상세 텍스트 복사'),
                  ),
                  AppButton.plainIcon(
                    onPressed: () {
                      Navigator.pop(sheet);
                      copySingleEntryJson(entry);
                    },
                    icon: const AppSymbol(Icons.data_object, size: 18),
                    label: const Text('JSON 복사'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> clearLogs() async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => AppAlertDialog(
        title: const Text('서비스 로그를 비울까요?'),
        content: const Text(
            '기기에 보관된 서비스 로그만 정리하며 근무 기록과 로그인 상태는 유지됩니다. 주의·오류만 남기고 정상 로그만 정리할 수도 있습니다.'),
        actions: [
          AppButton.plain(
              onPressed: () => Navigator.pop(dialog, 'cancel'),
              child: const Text('취소')),
          AppButton.plain(
              onPressed: () => Navigator.pop(dialog, 'info_only'),
              child: const Text('정상만 정리')),
          AppButton.plain(
              onPressed: () => Navigator.pop(dialog, 'all'),
              child: const Text('비우기')),
        ],
      ),
    );
    if (action == 'info_only') {
      final removed = await ServiceLog.clearInfoOnly();
      if (mounted) {
        AppNotice.of(context).showSnackBar(
          SnackBar(content: Text('정상 로그 $removed건을 정리하고 주의·오류 이력은 유지했습니다.')),
        );
      }
    } else if (action == 'all') {
      await ServiceLog.clear();
      if (mounted) {
        AppNotice.of(context).showSnackBar(
          const SnackBar(content: Text('서비스 로그를 비웠습니다.')),
        );
      }
    }
  }

  String _formatTime(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return iso;
    return '${t.month.toString().padLeft(2, '0')}/${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
  }

  Color _levelColor(BuildContext context, String level) => switch (level) {
        'error' => AppStyle.coralOf(context),
        'warning' => const Color(0xFFD97706),
        _ => AppStyle.mintOf(context),
      };

  IconData _levelIcon(String level) => switch (level) {
        'error' => CupertinoIcons.exclamationmark_octagon_fill,
        'warning' => CupertinoIcons.exclamationmark_triangle_fill,
        _ => CupertinoIcons.checkmark_circle_fill,
      };

  Widget _pill(BuildContext context, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w700, color: color),
        ),
      );

  Widget _buildLogCard(BuildContext context, ServiceLogEntry entry) {
    final peak = entry.peakDurationMs;
    final isSlow = peak != null && peak >= ServiceLog.slowThresholdMs;
    final timingText = entry.durationMs == null
        ? ''
        : (entry.count > 1 &&
                entry.minDurationMs != null &&
                entry.maxDurationMs != null &&
                entry.maxDurationMs! > entry.minDurationMs!
            ? ' · ${entry.durationMs}ms (${entry.minDurationMs}~${entry.maxDurationMs}ms)'
            : entry.maxDurationMs != null &&
                    entry.maxDurationMs! > entry.durationMs!
                ? ' · ${entry.durationMs}ms (최대 ${entry.maxDurationMs}ms)'
                : ' · ${entry.durationMs}ms');
    final spanText = entry.count > 1 &&
            entry.firstAt != null &&
            entry.firstAt != entry.at
        ? '${_formatTime(entry.firstAt!)} ~ ${_formatTime(entry.at)}'
        : _formatTime(entry.at);

    return GlassCard(
      semanticContainer: false,
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showEntryDetailSheet(context, entry),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _levelIcon(entry.level),
                    size: 18,
                    color: _levelColor(context, entry.level),
                  ),
                  const SizedBox(width: 8),
                  _pill(
                    context,
                    ServiceLog.categories[entry.category] ?? entry.category,
                    _levelColor(context, entry.level),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.code,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppStyle.mutedOf(context),
                      ),
                    ),
                  ),
                  if (entry.statusCode != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _pill(
                          context,
                          '${entry.statusCode}',
                          _levelColor(context, entry.level)),
                    ),
                  if (isSlow)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child:
                          _pill(context, '지연', const Color(0xFFD97706)),
                    ),
                  if (entry.count > 1)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _pill(context, '${entry.count}회',
                          AppStyle.blueOf(context)),
                    ),
                  IconButton(
                    tooltip: '로그 항목 복사',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => copySingleEntry(entry),
                    icon: Icon(
                      Icons.content_copy_outlined,
                      size: 16,
                      color: AppStyle.mutedOf(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                entry.message,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppStyle.inkOf(context),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$spanText$timingText',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppStyle.mutedOf(context),
                      ),
                    ),
                  ),
                  Text(
                    '상세 ›',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppStyle.blueOf(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppNavigationBar(
          title: const Text('서비스 로그'),
          actions: [
            IconButton(
              tooltip: '요약 텍스트 복사',
              onPressed: copySummaryText,
              icon: const AppSymbol(Icons.subject_outlined),
            ),
            IconButton(
              tooltip: '서비스 로그 복사',
              onPressed: copyLogs,
              icon: const AppSymbol(Icons.copy_all_outlined),
            ),
            IconButton(
              tooltip: '서비스 로그 비우기',
              onPressed: clearLogs,
              icon: const AppSymbol(Icons.delete_outline),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: ValueListenableBuilder<int>(
                valueListenable: ServiceLog.revision,
                builder: (context, _, __) {
                  final all = ServiceLog.entries.reversed.toList();
                  final stats = ServiceLog.computeSummary();
                  final counts = stats['counts'] as Map<String, int>;
                  final byCategory =
                      stats['by_category'] as Map<String, Map<String, int>>;
                  final reqStats =
                      stats['request_summary'] as Map<String, dynamic>;
                  final statusBuckets =
                      reqStats['status_buckets'] as Map<String, int>;
                  final byTarget = reqStats['by_target']
                      as Map<String, Map<String, dynamic>>;
                  final infoCount = counts['info'] ?? 0;
                  final warnCount = counts['warning'] ?? 0;
                  final errorCount = counts['error'] ?? 0;
                  final requestCount = reqStats['total'] as int;
                  final avgMs = reqStats['avg_duration_ms'] as int?;
                  final p95Ms = reqStats['p95_duration_ms'] as int?;
                  final maxMs = reqStats['max_duration_ms'] as int?;
                  final slowCount = reqStats['slow'] as int;

                  final q = query.trim().toLowerCase();
                  final filtered = all.where((e) {
                    if (selectedLevel == 'slow') {
                      final peak = e.peakDurationMs;
                      if (peak == null || peak < ServiceLog.slowThresholdMs) {
                        return false;
                      }
                    } else if (selectedLevel.isNotEmpty &&
                        e.level != selectedLevel) {
                      return false;
                    }
                    if (selectedCategory.isNotEmpty &&
                        e.category != selectedCategory) {
                      return false;
                    }
                    if (q.isEmpty) return true;
                    final categoryLabel =
                        ServiceLog.categories[e.category] ?? e.category;
                    return '${e.code} ${e.message} $categoryLabel'
                        .toLowerCase()
                        .contains(q);
                  }).toList();

                  return ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: 1 + (filtered.isEmpty ? 1 : filtered.length),
                    itemBuilder: (context, idx) {
                      if (idx > 0) {
                        if (filtered.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              '표시할 서비스 로그가 없습니다.',
                              textAlign: TextAlign.center,
                            ),
                          );
                        }
                        return _buildLogCard(context, filtered[idx - 1]);
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GlassCard(
                            semanticContainer: false,
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '구동 및 서비스 상태',
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                            color: AppStyle.inkOf(context),
                                          ),
                                        ),
                                      ),
                                      EasterEggTrigger(
                                        key: const ValueKey(
                                            'service-log-version-easter-egg'),
                                        onTriggered: () => Navigator.of(context)
                                            .push(MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    const SecretAngelHavenScreen())),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 4, vertical: 2),
                                          child: Text(
                                            'v$appVersion',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppStyle.mutedOf(context),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  SelectableText(
                                    '추적 번호: ${DiagnosticLog.traceId}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppStyle.mutedOf(context)),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      _pill(context, '정상 $infoCount건',
                                          AppStyle.mintOf(context)),
                                      _pill(context, '주의 $warnCount건',
                                          const Color(0xFFD97706)),
                                      _pill(context, '오류 $errorCount건',
                                          AppStyle.coralOf(context)),
                                      _pill(
                                          context,
                                          avgMs == null
                                              ? '서버 요청 $requestCount건'
                                              : '서버 요청 $requestCount건 · 평균 ${avgMs}ms'
                                                  '${maxMs != null && maxMs > avgMs ? ' · 최대 ${maxMs}ms' : ''}',
                                          AppStyle.blueOf(context)),
                                      if (p95Ms != null && requestCount > 1)
                                        _pill(context, 'P95 ${p95Ms}ms',
                                            AppStyle.blueOf(context)),
                                      if (slowCount > 0)
                                        _pill(context, '지연 $slowCount건',
                                            const Color(0xFFD97706)),
                                    ],
                                  ),
                                  if (all.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: AppButton.plainIcon(
                                        onPressed: () => setState(() =>
                                            showDetailedStats =
                                                !showDetailedStats),
                                        icon: AppSymbol(
                                          showDetailedStats
                                              ? Icons.expand_less
                                              : Icons.analytics_outlined,
                                          size: 18,
                                        ),
                                        label: Text(showDetailedStats
                                            ? '상세 통계 접기'
                                            : '상세 통계 · 대상별 분석 보기'),
                                      ),
                                    ),
                                    if (showDetailedStats) ...[
                                      const Divider(height: 16),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final cat
                                              in ServiceLog.categories.entries)
                                            if ((byCategory[cat.key]?['count'] ??
                                                    0) >
                                                0)
                                              _pill(
                                                context,
                                                '${cat.value} ${byCategory[cat.key]!['count']}건'
                                                '${(byCategory[cat.key]!['errors'] ?? 0) > 0 ? ' (오류 ${byCategory[cat.key]!['errors']})' : ''}',
                                                (byCategory[cat.key]![
                                                                'errors'] ??
                                                            0) >
                                                        0
                                                    ? AppStyle.coralOf(context)
                                                    : AppStyle.blueOf(context),
                                              ),
                                        ],
                                      ),
                                      if (requestCount > 0) ...[
                                        const SizedBox(height: 10),
                                        Text(
                                          'HTTP 상태 분포: 2xx ${statusBuckets['ok_2xx']}건 · 4xx ${statusBuckets['client_4xx']}건 · 5xx ${statusBuckets['server_5xx']}건 · 연결실패 ${statusBuckets['network_err']}건',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppStyle.mutedOf(context),
                                          ),
                                        ),
                                      ],
                                      if (byTarget.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        for (final tgt
                                            in byTarget.entries.take(6))
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 3),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    tgt.key,
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w700),
                                                  ),
                                                ),
                                                Text(
                                                  '${tgt.value['count']}건'
                                                  '${(tgt.value['errors'] as int) > 0 ? ' · 오류 ${tgt.value['errors']}' : ''}'
                                                  '${tgt.value['avg_duration_ms'] != null ? ' · 평균 ${tgt.value['avg_duration_ms']}ms (최대 ${tgt.value['max_duration_ms']}ms)' : ''}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: AppStyle.mutedOf(
                                                        context),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ],
                                  ],
                                  const SizedBox(height: 16),
                                  AppButton.filledIcon(
                                    onPressed:
                                        checkingHealth ? null : runHealthCheck,
                                    icon: checkingHealth
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: AppActivityIndicator(
                                                color: Colors.white))
                                        : const AppSymbol(
                                            Icons.monitor_heart_outlined),
                                    label: Text(checkingHealth
                                        ? '서비스 상태 점검 중…'
                                        : '지금 서비스 연결 점검'),
                                  ),
                                  if (healthReport != null) ...[
                                    const SizedBox(height: 14),
                                    const Divider(),
                                    for (final item in (healthReport!['items']
                                        as List<Map<String, dynamic>>))
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 6),
                                        child: Row(
                                          children: [
                                            Icon(
                                              item['ok'] == true
                                                  ? CupertinoIcons
                                                      .checkmark_circle_fill
                                                  : CupertinoIcons
                                                      .exclamationmark_circle_fill,
                                              size: 18,
                                              color: item['ok'] == true
                                                  ? AppStyle.mintOf(context)
                                                  : AppStyle.coralOf(context),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text('${item['name']}',
                                                  style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                            ),
                                            Text(
                                              '${item['status'] ?? '연결 실패'} · ${item['ms']}ms',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color:
                                                    AppStyle.mutedOf(context),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppTextField(
                            controller: search,
                            onChanged: (v) => setState(() => query = v),
                            decoration: InputDecoration(
                              labelText: '서비스 로그 검색',
                              hintText: '코드 · 메시지 · 영역',
                              prefixIcon: const AppSymbol(Icons.search),
                              suffixIcon: query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '로그 검색 지우기',
                                      onPressed: () {
                                        search.clear();
                                        setState(() => query = '');
                                      },
                                      icon: const AppSymbol(Icons.close),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final opt in const [
                                ('', '모든 상태'),
                                ('error', '오류'),
                                ('warning', '주의'),
                                ('slow', '지연 3초+'),
                                ('info', '정상'),
                              ])
                                AppChoiceChip(
                                  label: Text(opt.$2),
                                  selected: selectedLevel == opt.$1,
                                  onSelected: (_) =>
                                      setState(() => selectedLevel = opt.$1),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              AppChoiceChip(
                                label: const Text('전체 영역'),
                                selected: selectedCategory.isEmpty,
                                onSelected: (_) =>
                                    setState(() => selectedCategory = ''),
                              ),
                              for (final entry in ServiceLog.categories.entries)
                                AppChoiceChip(
                                  label: Text(entry.value),
                                  selected: selectedCategory == entry.key,
                                  onSelected: (_) => setState(
                                      () => selectedCategory = entry.key),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            '표시 중 ${filtered.length}건 · 기기에 최대 ${ServiceLog.maxEntries}건 보관 (비밀번호·토큰 미포함)',
                            style: TextStyle(
                                fontSize: 12,
                                color: AppStyle.mutedOf(context)),
                          ),
                          const SizedBox(height: 12),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );
}
