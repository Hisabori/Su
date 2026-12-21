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
          uri: _apiUri('/api/weather')
              .replace(queryParameters: const {'lat': '37.5665', 'lon': '126.9780'}),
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

  Future<void> clearLogs() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AppAlertDialog(
        title: const Text('서비스 로그를 비울까요?'),
        content: const Text('기기에 보관된 서비스 로그만 삭제하며 근무 기록과 로그인 상태는 유지됩니다.'),
        actions: [
          AppButton.plain(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('취소')),
          AppButton.plain(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('비우기')),
        ],
      ),
    );
    if (ok == true) {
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

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppNavigationBar(
          title: const Text('서비스 로그'),
          actions: [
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
                  var infoCount = 0, warnCount = 0, errorCount = 0;
                  var requestCount = 0, durationSum = 0, durationSamples = 0;
                  for (final e in all) {
                    if (e.level == 'error') {
                      errorCount += e.count;
                    } else if (e.level == 'warning') {
                      warnCount += e.count;
                    } else {
                      infoCount += e.count;
                    }
                    if (e.category == 'request') {
                      requestCount += e.count;
                      if (e.durationMs != null) {
                        durationSum += e.durationMs!;
                        durationSamples++;
                      }
                    }
                  }
                  final avgMs = durationSamples == 0
                      ? null
                      : (durationSum / durationSamples).round();
                  final q = query.trim().toLowerCase();
                  final filtered = all.where((e) {
                    if (selectedLevel.isNotEmpty && e.level != selectedLevel) {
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

                  return ListView(
                    padding: const EdgeInsets.all(20),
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
                                          : '서버 요청 $requestCount건 · 평균 ${avgMs}ms',
                                      AppStyle.blueOf(context)),
                                ],
                              ),
                              const SizedBox(height: 16),
                              AppButton.filledIcon(
                                onPressed: checkingHealth ? null : runHealthCheck,
                                icon: checkingHealth
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: AppActivityIndicator(
                                            color: Colors.white))
                                    : const AppSymbol(Icons.monitor_heart_outlined),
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
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 6),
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
                                                  fontWeight: FontWeight.w600)),
                                        ),
                                        Text(
                                          '${item['status'] ?? '연결 실패'} · ${item['ms']}ms',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppStyle.mutedOf(context),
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
                              onSelected: (_) =>
                                  setState(() => selectedCategory = entry.key),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '표시 중 ${filtered.length}건 · 기기에 최대 ${ServiceLog.maxEntries}건 보관 (비밀번호·토큰 미포함)',
                        style: TextStyle(
                            fontSize: 12, color: AppStyle.mutedOf(context)),
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            '표시할 서비스 로그가 없습니다.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      for (final entry in filtered)
                        GlassCard(
                          semanticContainer: false,
                          margin: const EdgeInsets.only(bottom: 10),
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
                                      ServiceLog.categories[entry.category] ??
                                          entry.category,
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
                                    if (entry.count > 1)
                                      _pill(context, '${entry.count}회',
                                          AppStyle.blueOf(context)),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  entry.message,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppStyle.inkOf(context),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${_formatTime(entry.at)}'
                                  '${entry.durationMs != null ? ' · ${entry.durationMs}ms' : ''}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppStyle.mutedOf(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
}
