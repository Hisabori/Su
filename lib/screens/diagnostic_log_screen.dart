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
      if (mounted) setState(() => feedback = '진단 기록을 복사했습니다.');
    } catch (_) {
      if (mounted) setState(() => feedback = '복사하지 못했습니다. 다시 시도해 주세요.');
    }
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
                    .where((e) => area == null || e['area'] == area)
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
                      return CupertinoListSection.insetGrouped(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        children: [
                          CupertinoListTile(
                            title: Text(DiagnosticLog.title(event['code']!)),
                            subtitle: Text(
                              '${labels[event['area']] ?? ''} · ${event['error_id']}\n'
                              '최근 ${_formatStamp(event['last_at'])}',
                            ),
                            additionalInfo: Text('${event['count']}회'),
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('현재 앱 창의 진단입니다. 새로고침하면 사라집니다. '
                            '서버의 원본 접속·근무 기록과는 별개이며, 서버에 실제 보관됐다는 증거는 아닙니다.'),
                        const SizedBox(height: 12),
                        Text('진단 번호: ${DiagnosticLog.traceId} · 누적 ${all.length}건'),
                        if (feedback != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(feedback!),
                          ),
                        const SizedBox(height: 16),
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
