import 'package:flutter/services.dart';
import '../widgets/ios_controls.dart';
import '../widgets/app_activity_indicator.dart';
import '../models/work_hours.dart';
import '../services/diagnostic_log.dart';
import '../widgets/loading_skeleton.dart';
import '../theme/glass_surface.dart';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../services/api_service.dart';
import '../services/work_log_service.dart';
import '../services/result_submission_service.dart';
import '../widgets/completion_panel.dart' show completionTime;

class ResultLogScreen extends StatefulWidget {
  const ResultLogScreen({super.key, this.readOnlyRecords});
  final List<Map<String, dynamic>>? readOnlyRecords;

  static String formatRecordSummary(Map<String, dynamic> record) {
    DateTime? parse(Object? v) =>
        DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    String fmt(Object? v) {
      final t = v is DateTime ? v.toLocal() : parse(v);
      return t == null
          ? '시각 미확인'
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} ${completionTime(t)}';
    }

    final hours = WorkHours.forDisplay(record);
    final sent = record['server_submitted'] == true;
    final receiptFailed = record['receipt_unverified'] == true;
    final resultId = record['result_id'];
    final status = sent
        ? '서버 저장 완료${resultId != null ? ' (#$resultId)' : ''}'
        : receiptFailed
            ? '저장 확인표 오류 (재전송 잠금)'
            : '서버 저장 미확인';
    final answers = record['answers'] is List
        ? (record['answers'] as List).whereType<Map>().toList()
        : const <Map>[];
    final rests = answers.where((a) => a['answer'] == 'rest').length;
    final steps = answers.where((a) => a['answer'] != 'rest').toList();

    final buffer = StringBuffer()
      ..writeln('[수호천사 근무 기록 요약]')
      ..writeln('업무명: ${record['work_name'] ?? '근무 기록'}')
      ..writeln('저장 상태: $status')
      ..writeln(
          '근무 시간: ${fmt(hours.start)} ~ ${fmt(hours.end)} (${hours.durationLabel})')
      ..writeln(
          '앱 응답: ${fmt(record['started_at'])} ~ ${fmt(record['ended_at'])}')
      ..writeln(
          '단계 기록: ${steps.length}건${rests > 0 ? ' · 휴식 $rests회' : ''}');
    for (final item in steps) {
      final stepName = item['step_name'] ?? '작업 단계';
      final label = item['answer_label'] ?? item['answer'] ?? '답변 미확인';
      buffer.writeln('- $stepName: $label');
    }
    return buffer.toString().trimRight();
  }

  static String formatBatchSummary(
    List<Map<String, dynamic>> records, {
    String scopeLabel = '표시 목록',
  }) {
    DateTime? parse(Object? v) =>
        DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    String fmtDay(DateTime? t) => t == null
        ? '날짜 미확인'
        : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

    var submitted = 0, pending = 0, verifiedMinutes = 0;
    for (final r in records) {
      if (r['server_submitted'] == true) {
        submitted++;
      } else {
        pending++;
      }
      final hours = WorkHours.forDisplay(r);
      if (hours.isComplete) {
        final diff = hours.end!.difference(hours.start!).inMinutes;
        if (diff > 0) verifiedMinutes += diff;
      }
    }

    final out = StringBuffer()
      ..writeln('[수호천사 근무 기록 목록 요약]')
      ..writeln('범위: $scopeLabel (${records.length}건)')
      ..writeln('저장 상태: 서버 저장 $submitted건 · 확인 필요 $pending건');
    if (verifiedMinutes > 0) {
      final h = verifiedMinutes ~/ 60;
      final m = verifiedMinutes % 60;
      out.writeln('확인된 근무시간 합계: ${h > 0 ? '$h시간 ' : ''}${m > 0 || h == 0 ? '$m분' : ''}'.trimRight());
    }
    for (final r in records) {
      final hours = WorkHours.forDisplay(r);
      final day = parse(r['ended_at']) ?? parse(r['started_at']) ?? hours.start;
      final status = r['server_submitted'] == true
          ? '저장완료${r['result_id'] != null ? '(#${r['result_id']})' : ''}'
          : '미확인';
      out.writeln(
          '- [${fmtDay(day)}] ${r['work_name'] ?? '근무 기록'} · ${hours.durationLabel} · $status');
    }
    return out.toString().trimRight();
  }

  @override
  State<ResultLogScreen> createState() => _ResultLogScreenState();
}

class _ResultLogScreenState extends State<ResultLogScreen> {
  late Future<List<Map<String, dynamic>>> records;
  final api = ApiService();
  final logs = WorkLogService();
  bool sending = false, showAll = false;
  String recordQuery = '';
  int statusFilter = 0;
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    records = load();
  }

  @override
  void dispose() {
    search.dispose();
    api.close();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> load() async {
    if (widget.readOnlyRecords != null) return widget.readOnlyRecords!;
    final id = await api.tokens.userId();
    if (id == null) throw StateError('No session');
    return logs.load(id);
  }

  Future<void> retry(Map<String, dynamic> record) async {
    if (widget.readOnlyRecords != null ||
        sending ||
        record['server_submitted'] == true ||
        record['receipt_unverified'] == true) {
      return;
    }
    final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AppAlertDialog(
                title: Text('저장되지 않은 결과를 전송할까요?'),
                content: Text(
                    '네트워크 오류로 응답만 받지 못한 경우에는 서버에 이미 저장돼 있을 수 있습니다. 서버 기록을 확인한 뒤 전송하세요.'),
                actions: [
                  AppButton.plain(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('취소')),
                  AppButton.plain(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text('전송'))
                ]));
    if (confirm != true || !mounted) return;
    setState(() => sending = true);
    try {
      final id = await api.tokens.userId();
      if (id == null) throw ApiFailure('다시 로그인해 주세요.');
      final outcome =
          await ResultSubmissionService(api, logs).send(id, record);
      record['server_submitted'] = true;
      record['result_id'] = outcome.resultId;
      if (!outcome.persistedLocally && mounted) {
        AppNotice.of(context).showSnackBar(
            SnackBar(content: Text('서버 저장 완료. 기기 내 기록 갱신에 실패했습니다.')));
      }
      if (mounted) setState(() => records = load());
    } catch (e) {
      if (mounted) {
        AppNotice.of(context).showSnackBar(SnackBar(
            content: Text(e is ApiFailure ? e.message : '결과 저장을 확인하지 못했습니다.')));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> copySummary(Map<String, dynamic> record) async {
    await Clipboard.setData(
        ClipboardData(text: ResultLogScreen.formatRecordSummary(record)));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
          const SnackBar(content: Text('근무 기록 요약을 클립보드에 복사했습니다.')));
    }
  }

  Future<void> copyBatchSummary(List<Map<String, dynamic>> list) async {
    if (list.isEmpty) return;
    final scope = showAll ? '전체' : '오늘';
    await Clipboard.setData(ClipboardData(
        text: ResultLogScreen.formatBatchSummary(list, scopeLabel: scope)));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
          SnackBar(content: Text('표시 중인 근무 기록 ${list.length}건 요약을 복사했습니다.')));
    }
  }

  Widget summaryBanner(List<Map<String, dynamic>> all) {
    final now = DateTime.now();
    final monthDays = <String>{};
    var submitted = 0, pending = 0, monthMinutes = 0;
    for (final r in all) {
      if (r['server_submitted'] == true) {
        submitted++;
      } else {
        pending++;
      }
      final t = date(r['ended_at']) ?? date(r['started_at']);
      if (t != null && t.year == now.year && t.month == now.month) {
        monthDays.add('${t.year}-${t.month}-${t.day}');
        final hours = WorkHours.forDisplay(r);
        if (hours.isComplete) {
          final diff = hours.end!.difference(hours.start!).inMinutes;
          if (diff > 0) monthMinutes += diff;
        }
      }
    }
    Widget chip(String label, Color tone) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: tone)),
        );
    final monthDurationLabel = monthMinutes > 0
        ? '${monthMinutes ~/ 60 > 0 ? '${monthMinutes ~/ 60}시간' : ''}'
            '${monthMinutes % 60 > 0 ? '${monthMinutes ~/ 60 > 0 ? ' ' : ''}${monthMinutes % 60}분' : ''}'
        : null;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      chip(
          monthDurationLabel == null
              ? '이번 달 근무 ${monthDays.length}일'
              : '이번 달 근무 ${monthDays.length}일 · $monthDurationLabel',
          AppStyle.blueOf(context)),
      chip('서버 저장 $submitted건', AppStyle.mintOf(context)),
      if (pending > 0) chip('확인 필요 $pending건', AppStyle.coralOf(context)),
    ]);
  }

  DateTime? date(Object? value) =>
      DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  bool isToday(Map<String, dynamic> record) {
    final end = date(record['ended_at']);
    final now = DateTime.now();
    return end != null &&
        end.year == now.year &&
        end.month == now.month &&
        end.day == now.day;
  }

  String stamp(Object? value) {
    final time = date(value);
    return time == null
        ? '시각 미확인'
        : '${time.month}월 ${time.day}일 ${completionTime(time)}';
  }

  List<Map> answersOf(Map<String, dynamic> record) => record['answers'] is List
      ? (record['answers'] as List).whereType<Map>().toList()
      : [];
  Widget stat(String label, String value) => Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 84,
            child: Text(label,
                style: TextStyle(color: AppStyle.mutedOf(context)))),
        Expanded(
            child: Text(value, style: TextStyle(fontWeight: FontWeight.w800))),
      ]));
  void detail(Map<String, dynamic> record) {
    final answers = answersOf(record);
    final hours = WorkHours.forDisplay(record);
    showDialog<void>(
        context: context,
        builder: (dialog) => AppAlertDialog(
              backgroundColor: (AppStyle.isBeta(context)
                  ? Colors.transparent
                  : Color(0xFFEDF1F6)),
              title: Text('일일 근무 성과',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              content: SizedBox(
                  width: 480,
                  child: SingleChildScrollView(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        if (hours.recorded) const Text('서버 저장 근무시간'),
                        stat('근무 시작', stamp(hours.start)),
                        stat('근무 종료', stamp(hours.end)),
                        stat('앱 응답 시작', stamp(record['started_at'])),
                        stat('앱 응답 완료', stamp(record['ended_at'])),
                        Divider(),
                        if (answers.isEmpty) Text('상세 답변 기록이 없습니다.'),
                        for (final answer in answers)
                          Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text('${answer['step_name'] ?? '작업 단계'}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    if (answer['question'] is String)
                                      Text(answer['question'] as String),
                                    SizedBox(height: 6),
                                    Text(
                                        '${answer['answer_label'] ?? '답변 미확인'} · ${stamp(answer['ended_at'])}'),
                                    if (progressOf(answer) != null) ...[
                                      SizedBox(height: 8),
                                      AppProgressIndicator(
                                          value: progressOf(answer),
                                          color: (AppStyle.isBeta(context)
                                              ? AppStyle.navy
                                              : Color(0xFF104B83)),
                                          minHeight: 8),
                                      Text(
                                          '배정 시간 대비 경과 ${(progressOf(answer)! * 100).round()}%'),
                                    ],
                                  ])),
                      ]))),
              actions: [
                AppButton.plain(
                    onPressed: () => copySummary(record),
                    child: const Text('요약 복사')),
                AppButton.plain(
                    onPressed: () => Navigator.pop(dialog),
                    child: Text('확인했어요'))
              ],
            ));
  }

  double? progressOf(Map answer) {
    final target = num.tryParse('${answer['work_seconds']}');
    final start = date(answer['started_at']), end = date(answer['ended_at']);
    if (target == null ||
        target <= 0 ||
        start == null ||
        end == null ||
        end.isBefore(start)) {
      return null;
    }
    return (end.difference(start).inSeconds / target).clamp(0.0, 1.0);
  }

  Widget recordCard(Map<String, dynamic> record) {
    final hours = WorkHours.forDisplay(record);
    final sent = record['server_submitted'] == true;
    final receiptFailed = record['receipt_unverified'] == true;
    final request = record['request'] is Map ? record['request'] as Map : {};
    final answers = answersOf(record);
    return GlassCard(
        color: AppStyle.surfaceOf(context),
        margin: EdgeInsets.only(bottom: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => detail(record),
            child: Padding(
                padding: EdgeInsets.all(22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: Text('${record['work_name'] ?? '근무 기록'}',
                                    style: TextStyle(
                                        color: AppStyle.blueOf(context),
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800))),
                            IconButton(
                                tooltip: '근무 요약 복사',
                                onPressed: () => copySummary(record),
                                icon: const AppSymbol(Icons.copy_all_outlined)),
                            if (widget.readOnlyRecords == null &&
                                !sent &&
                                !receiptFailed &&
                                record['request'] is Map)
                              IconButton(
                                  tooltip: '결과 재전송',
                                  onPressed:
                                      sending ? null : () => retry(record),
                                  icon: AppSymbol(Icons.cloud_upload)),
                          ]),
                      SizedBox(height: 10),
                      Text(
                          sent
                              ? '서버 저장 완료'
                              : receiptFailed
                                  ? '저장 확인표 오류 · 재전송 잠금'
                                  : '서버 저장 미확인',
                          style: TextStyle(
                              color: sent
                                  ? AppStyle.mintOf(context)
                                  : AppStyle.coralOf(context))),
                      if (receiptFailed) ...[
                        const SizedBox(height: 8),
                        const Text(
                            '다른 기록은 계속 사용할 수 있습니다. 이 항목은 서버 저장 여부를 먼저 확인해 주세요.'),
                        SelectableText('확인 번호: ${DiagnosticLog.traceId}',
                            style: const TextStyle(fontSize: 12)),
                      ],
                      Divider(height: 28),
                      if (hours.recorded) const Text('서버 저장 근무시간'),
                      stat('근무 시작', stamp(hours.start)),
                      stat('근무 종료', stamp(hours.end)),
                      stat('근무 시간', hours.durationLabel),
                      stat(
                          '휴식',
                          request['rest_minutes'] == null
                              ? '시간 미확인'
                              : '${request['rest_minutes']}분'),
                      SizedBox(height: 12),
                      Text('답변 ${answers.length}개',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      Align(
                          alignment: Alignment.centerRight,
                          child: AppButton.plain(
                              onPressed: () => detail(record),
                              child: Text('답변 기록 보기'))),
                    ]))));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor:
          (AppStyle.isBeta(context) ? Colors.transparent : Color(0xFFEDF1F6)),
      appBar: AppNavigationBar(
          backgroundColor: (AppStyle.isBeta(context)
              ? Colors.transparent
              : Color(0xFFEDF1F6)),
          title: Text(showAll ? '근무 기록' : '오늘의 근무 기록')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
          future: records,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('기록을 불러오지 못했습니다.'),
                SelectableText('확인 번호: ${DiagnosticLog.traceId}',
                    style: TextStyle(fontSize: 12)),
                AppButton.plain(
                    onPressed: () => setState(() => records = load()),
                    child: Text('다시 시도')),
              ]));
            }
            if (!snapshot.hasData) {
              return AppStyle.isBeta(context)
                  ? const LoadingSkeleton(label: '근무기록을 불러오고 있어요.')
                  : Center(child: AppActivityIndicator());
            }
            final visible = snapshot.data!
                .where((r) =>
                    (showAll || isToday(r) || r['server_submitted'] != true) &&
                    (statusFilter == 0 ||
                        (statusFilter == 1
                            ? r['server_submitted'] == true
                            : r['server_submitted'] != true)) &&
                    [
                      r['work_name'],
                      r['result_id'],
                      r['ended_at'],
                      r['started_at'],
                      if (r['request'] is Map)
                        (r['request'] as Map)['work_date']
                    ]
                        .join(' ')
                        .toLowerCase()
                        .contains(recordQuery.trim().toLowerCase()))
                .toList();
            return Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: ListView.builder(
                        padding: const EdgeInsets.all(24),
                        itemCount: 1 + (visible.isEmpty ? 1 : visible.length),
                        itemBuilder: (context, index) {
                          if (index > 0) {
                            if (visible.isEmpty) {
                              return const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Text(
                                      '표시할 근무 기록이 없습니다. 전체 기록도 확인해 주세요.'));
                            }
                            return recordCard(visible[index - 1]);
                          }
                          return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (logs.historyRecovered)
                                  const Padding(
                                      padding: EdgeInsets.only(bottom: 16),
                                      child: Text(
                                          '일부 손상된 기록을 제외하고 표시했습니다. 원본은 복구용으로 보존했습니다.')),
                                Row(children: [
                                  AppChoiceChip(
                                      label: const Text('오늘'),
                                      selected: !showAll,
                                      onSelected: (_) =>
                                          setState(() => showAll = false)),
                                  const SizedBox(width: 12),
                                  AppChoiceChip(
                                      label: const Text('전체'),
                                      selected: showAll,
                                      onSelected: (_) =>
                                          setState(() => showAll = true)),
                                  const Spacer(),
                                  if (visible.isNotEmpty)
                                    AppButton.plainIcon(
                                        onPressed: () =>
                                            copyBatchSummary(visible),
                                        icon: const AppSymbol(
                                            Icons.summarize_outlined,
                                            size: 18),
                                        label: const Text('목록 요약 복사')),
                                ]),
                                const SizedBox(height: 14),
                                AppTextField(
                                    controller: search,
                                    onChanged: (v) =>
                                        setState(() => recordQuery = v),
                                    decoration: InputDecoration(
                                        labelText: '근무기록 검색',
                                        hintText: '근무명 · 날짜 · 결과 번호',
                                        prefixIcon:
                                            const AppSymbol(Icons.search),
                                        suffixIcon: recordQuery.isEmpty
                                            ? null
                                            : IconButton(
                                                tooltip: '기록 검색 지우기',
                                                onPressed: () {
                                                  search.clear();
                                                  setState(
                                                      () => recordQuery = '');
                                                },
                                                icon: const AppSymbol(
                                                    Icons.close)))),
                                const SizedBox(height: 12),
                                Wrap(spacing: 8, runSpacing: 6, children: [
                                  for (final option in const [
                                    (0, '모든 저장 상태'),
                                    (1, '저장 완료'),
                                    (2, '저장 확인 필요')
                                  ])
                                    AppChoiceChip(
                                        label: Text(option.$2),
                                        selected: statusFilter == option.$1,
                                        onSelected: (_) => setState(
                                            () => statusFilter = option.$1)),
                                ]),
                                const SizedBox(height: 12),
                                Text('표시 중 ${visible.length}건',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                if (snapshot.data!.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  summaryBanner(snapshot.data!),
                                ],
                                const SizedBox(height: 14),
                                Text(
                                    '이 기기에 저장된 기록입니다. 저장 미확인 기록은 날짜와 관계없이 표시합니다.',
                                    style: TextStyle(
                                        color: AppStyle.mutedOf(context))),
                                const SizedBox(height: 20),
                              ]);
                        })));
          }));
}
