import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../services/diagnostic_log.dart';

class DiagnosticLogScreen extends StatefulWidget {
  const DiagnosticLogScreen({super.key});
  @override
  State<DiagnosticLogScreen> createState() => _DiagnosticLogScreenState();
}

class _DiagnosticLogScreenState extends State<DiagnosticLogScreen> {
  String? area;
  String? selectedSeverity;
  String? feedback;
  static const labels = {
    'session': '로그인',
    'access': '접속',
    'device_query': '수거기 조회',
    'device_history': '수거기 이력',
    'work_submit': '결과 전송',
    'work_history': '근무 이력',
  };

  String _formatStamp(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return iso ?? '';
    return '${t.month.toString().padLeft(2, '0')}.${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
  }

  Future<void> copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: DiagnosticLog.export()));
      if (mounted) setState(() => feedback = '진단 기록 JSON을 복사했습니다.');
    } catch (_) {
      if (mounted) setState(() => feedback = '복사하지 못했습니다. 다시 시도해 주세요.');
    }
  }

  Future<void> copySummary() async {
    try {
      await Clipboard.setData(
          ClipboardData(text: DiagnosticLog.exportTextSummary()));
      if (mounted) setState(() => feedback = '진단 요약 텍스트를 복사했습니다.');
    } catch (_) {
      if (mounted) setState(() => feedback = '복사하지 못했습니다. 다시 시도해 주세요.');
    }
  }

  Future<void> _showEventDetail(Map<String, String> event) async {
    final code = event['code'] ?? '';
    final eventArea = event['area'] ?? '';
    final count = int.tryParse(event['count'] ?? '1') ?? 1;
    final firstAt = _formatStamp(event['at']);
    final lastAt = _formatStamp(event['last_at']);
    final detailText = [
      '[${DiagnosticLog.severityLabel(code)}] ${event['error_id']} · ${DiagnosticLog.title(code)}',
      '영역/단계: ${labels[eventArea] ?? eventArea} / ${DiagnosticLog.stage(code)}',
      count > 1 && firstAt != lastAt
          ? '발생 시각: 최초 $firstAt ~ 최근 $lastAt ($count회)'
          : '발생 시각: $lastAt ($count회)',
      '진단 번호: ${event['trace'] ?? DiagnosticLog.traceId}',
      '상세 안내: ${DiagnosticLog.guidance(eventArea, code)}',
    ].join('\n');

    await showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text('${DiagnosticLog.title(code)} (${event['error_id']})'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            detailText,
            textAlign: TextAlign.left,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () async {
              Navigator.pop(dialog);
              await Clipboard.setData(ClipboardData(text: detailText));
              if (mounted) {
                setState(() => feedback = '선택한 진단 항목을 복사했습니다.');
              }
            },
            child: const Text('항목 복사'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dialog),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  void clear() {
    DiagnosticLog.clear();
    if (mounted) setState(() => feedback = '현재 창의 진단 기록을 비웠습니다.');
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          transitionBetweenRoutes: false,
          middle: const Text('진단 기록'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                onPressed: clear,
                child: const Text('초기화'),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                onPressed: copySummary,
                child: const Text('요약'),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: copy,
                child: const Text('복사'),
              ),
            ],
          ),
        ),
        child: DefaultTextStyle(
          style: CupertinoTheme.of(context).textTheme.textStyle,
          child: SafeArea(
            child: ValueListenableBuilder<int>(
              valueListenable: DiagnosticLog.revision,
              builder: (context, _, child) {
                final all = DiagnosticLog.recent;
                final events = all.reversed
                    .where((e) =>
                        (area == null || e['area'] == area) &&
                        (selectedSeverity == null ||
                            DiagnosticLog.severity(e['code'] ?? '') ==
                                selectedSeverity))
                    .toList();
                return ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: 1 + (events.isEmpty ? 1 : events.length),
                  itemBuilder: (context, index) {
                    if (index > 0) {
                      if (events.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('표시할 진단 기록이 없습니다.'),
                        );
                      }
                      final event = events[index - 1];
                      final code = event['code']!;
                      final evArea = event['area'] ?? '';
                      final count = int.tryParse(event['count'] ?? '1') ?? 1;
                      final firstStamp = _formatStamp(event['at']);
                      final lastStamp = _formatStamp(event['last_at']);
                      final timeLine = count > 1 && firstStamp != lastStamp
                          ? '최초 $firstStamp ~ 최근 $lastStamp'
                          : '발생 $lastStamp';
                      return CupertinoListSection.insetGrouped(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        children: [
                          CupertinoListTile(
                            onTap: () => _showEventDetail(event),
                            title: Text(DiagnosticLog.title(code)),
                            subtitle: Text(
                              '[${DiagnosticLog.severityLabel(code)}] ${labels[evArea] ?? ''} · ${DiagnosticLog.stage(code)} · ${event['error_id']}\n'
                              '$timeLine\n'
                              '${DiagnosticLog.guidance(evArea, code)}',
                            ),
                            additionalInfo: Text('${event['count']}회'),
                            trailing: const CupertinoListTileChevron(),
                          ),
                        ],
                      );
                    }
                    var errTotal = 0, warnTotal = 0, infoTotal = 0;
                    for (final e in all) {
                      final n = int.tryParse(e['count'] ?? '1') ?? 1;
                      switch (DiagnosticLog.severity(e['code'] ?? '')) {
                        case 'error':
                          errTotal += n;
                        case 'warning':
                          warnTotal += n;
                        default:
                          infoTotal += n;
                      }
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('현재 앱 창의 진단입니다. 새로고침하면 사라집니다. '
                            '서버의 원본 접속·근무 기록과는 별개이며, 서버에 실제 보관됐다는 증거는 아닙니다.'),
                        const SizedBox(height: 12),
                        Text(
                            '진단 번호: ${DiagnosticLog.traceId} · 누적 ${all.length}종 (정상 $infoTotal · 주의 $warnTotal · 오류 $errTotal)'),
                        if (feedback != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(feedback!),
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final sev in const [
                              ('', '전체 등급'),
                              ('error', '오류'),
                              ('warning', '주의'),
                              ('info', '정상'),
                            ])
                              CupertinoButton(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                onPressed: () => setState(() =>
                                    selectedSeverity =
                                        sev.$1.isEmpty ? null : sev.$1),
                                child: Text(
                                    '${(selectedSeverity ?? '') == sev.$1 ? '✓ ' : ''}${sev.$2}'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final entry in {'': '전체', ...labels}.entries)
                              CupertinoButton(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                onPressed: () => setState(() =>
                                    area = entry.key.isEmpty ? null : entry.key),
                                child: Text(
                                    '${(area ?? '') == entry.key ? '✓ ' : ''}${entry.value}'),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
}
