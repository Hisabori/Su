import '../widgets/ios_controls.dart';
import '../widgets/app_activity_indicator.dart';
import 'package:flutter/cupertino.dart' show CupertinoSlidingSegmentedControl;
import '../services/api_service.dart';
import '../utils/device_summary.dart';
import '../widgets/device_summary_card.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/app_icon.dart';
import '../theme/glass_surface.dart';
import '../theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import '../services/device_history_service.dart';
import '../widgets/device_history_chart.dart';

class DeviceHistoryScreen extends StatefulWidget {
  const DeviceHistoryScreen(
      {super.key,
      required this.monitor,
      required this.userId,
      required this.partner,
      required this.kiosk,
      this.workCheckNotice,
      required this.onRefresh});
  final DeviceMonitor monitor;
  final int userId;
  final String partner, kiosk;
  final ValueListenable<String>? workCheckNotice;
  final Future<void> Function() onRefresh;
  @override
  State<DeviceHistoryScreen> createState() => _DeviceHistoryScreenState();
}

class _DeviceHistoryScreenState extends State<DeviceHistoryScreen> {
  List<DeviceReading> records = [];
  bool loading = true, week = false, refreshing = false, loadingMore = false;
  String listFilter = 'all';
  String? error;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    widget.monitor.addListener(changed);
    load();
  }

  @override
  void dispose() {
    widget.monitor.removeListener(changed);
    super.dispose();
  }

  void changed() {
    if (mounted) load();
  }

  Future<void> load() async {
    final request = ++generation;
    try {
      final data = await widget.monitor.history
          .load(widget.userId, widget.partner, widget.kiosk);
      if (mounted && request == generation) {
        setState(() {
          records = data;
          error = null;
        });
      }
    } catch (_) {
      if (mounted && request == generation) {
        setState(() => error = '기기 기록을 불러오지 못했습니다.');
      }
    } finally {
      if (mounted && request == generation) setState(() => loading = false);
    }
  }

  Future<void> refresh() async {
    if (refreshing || widget.monitor.fetching) return;
    setState(() => refreshing = true);
    try {
      await widget.onRefresh();
      await load();
    } catch (_) {
      if (mounted) {
        AppNotice.of(context).showSnackBar(const SnackBar(
            content: Text('기기를 조회하지 못했습니다. 연결을 확인한 뒤 다시 시도해 주세요.')));
      }
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

  Future<void> loadOlder() async {
    if (loading || loadingMore) return;
    final request = ++generation;
    setState(() => loadingMore = true);
    try {
      final rows = await widget.monitor.history.loadMore();
      if (mounted && request == generation) {
        setState(() => records = rows
            .where((r) =>
                r.userId == widget.userId &&
                r.partner == widget.partner &&
                r.kiosk == widget.kiosk)
            .toList());
      }
    } catch (e) {
      if (mounted && request == generation) {
        AppNotice.of(context).showSnackBar(SnackBar(
            content: Text(
                e is ApiFailure ? e.message : '이전 기록을 불러오지 못했습니다. [DVC-201]')));
      }
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  String time(DateTime value) {
    final t = value.toLocal();
    return '${t.month}월 ${t.day}일 ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> copySummary(
      List<DeviceReading> visibleReadings, String deviceName) async {
    final report = DevicePeriodSummary(visibleReadings).formatTextReport(
      deviceName: deviceName,
      week: week,
    );
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('수거기 현황 요약을 클립보드에 복사했습니다.')),
      );
    }
  }

  Widget _buildReadingRow(DeviceReading reading) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(time(reading.at)),
          Text(
              (reading.error == null
                      ? null
                      : '${reading.error}${reading.errorCode == null ? '' : ' [${reading.errorCode}]'}') ??
                  (reading.current == null || reading.capacity == null
                      ? '용량 정보 없음'
                      : '${reading.current} / ${reading.capacity}'),
              style: const TextStyle(fontSize: 12))
        ])),
        Text(reading.percentLabel,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      ]));

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final visible = devicePeriodReadings(records, now: now, week: week);
    final filteredReadings = switch (listFilter) {
      'high' => visible.where((r) => (r.percent ?? -1) >= 80).toList(),
      'issue' => visible
          .where((r) => r.error != null || r.available == false)
          .toList(),
      _ => visible,
    };
    final latest = records.isEmpty ? null : records.last;
    final showEmptyHint = !loading && filteredReadings.isEmpty;
    return Scaffold(
        appBar: AppNavigationBar(title: Text('수거기 적재율 기록'), actions: [
          IconButton(
              tooltip: '수거기 요약 복사',
              onPressed: loading
                  ? null
                  : () => copySummary(visible, latest?.name ?? '배정된 기기'),
              icon: const AppSymbol(Icons.copy_all_outlined)),
          IconButton(
              tooltip: '지금 기기 조회',
              onPressed: refreshing || widget.monitor.fetching ? null : refresh,
              icon: refreshing || widget.monitor.fetching
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: AppActivityIndicator(semanticsLabel: '기기 조회 중'))
                  : const AppSymbol(Icons.refresh))
        ]),
        body: loading && AppStyle.isBeta(context)
            ? const LoadingSkeleton(
                label: '수거기 기록을 불러오고 있어요.', layout: SkeletonLayout.graph)
            : Center(
                child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 800),
                    child: RefreshIndicator.adaptive(
                        onRefresh: refresh,
                        child: ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.all(22),
                            itemCount: 1 +
                                (showEmptyHint ? 1 : filteredReadings.length),
                            itemBuilder: (context, index) {
                              if (index > 0) {
                                if (showEmptyHint) {
                                  return Text(visible.isEmpty
                                      ? '조회 기록이 없습니다. 오른쪽 위 버튼으로 지금 확인할 수 있습니다.'
                                      : '선택한 필터 조건에 해당하는 조회 기록이 없습니다.');
                                }
                                final reading = filteredReadings[
                                    filteredReadings.length - index];
                                return _buildReadingRow(reading);
                              }
                              return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(latest?.name ?? '배정된 기기',
                                        style: TextStyle(
                                            fontSize: 30,
                                            fontWeight: FontWeight.w800)),
                                    SizedBox(height: 10),
                                    Text('페트병 수거기 · 10분마다 적재율 조회',
                                        style: TextStyle(height: 1.6)),
                                    SizedBox(height: 16),
                                    if (widget.workCheckNotice != null) ...[
                                      ValueListenableBuilder<String>(
                                          valueListenable:
                                              widget.workCheckNotice!,
                                          builder: (context, message, _) =>
                                              Semantics(
                                                  liveRegion: true,
                                                  child: GlassCard(
                                                      child: Padding(
                                                          padding:
                                                              const EdgeInsets
                                                                  .all(16),
                                                          child: Text(message,
                                                              style:
                                                                  const TextStyle(
                                                                      height:
                                                                          1.6)))))),
                                      const SizedBox(height: 16),
                                    ],
                                    if (AppStyle.isIos(context))
                                      ConstrainedBox(
                                          constraints: const BoxConstraints(
                                              minHeight: 48),
                                          child:
                                              CupertinoSlidingSegmentedControl<
                                                      bool>(
                                                  groupValue: week,
                                                  thumbColor:
                                                      AppStyle.surfaceOf(
                                                          context),
                                                  children: const {
                                                    false: Padding(
                                                        padding: EdgeInsets
                                                            .symmetric(
                                                                horizontal: 16,
                                                                vertical: 8),
                                                        child: Text('오늘')),
                                                    true: Padding(
                                                        padding: EdgeInsets
                                                            .symmetric(
                                                                horizontal: 16,
                                                                vertical: 8),
                                                        child: Text('7일'))
                                                  },
                                                  onValueChanged: (value) {
                                                    if (value != null) {
                                                      setState(
                                                          () => week = value);
                                                    }
                                                  }))
                                    else
                                      Row(children: [
                                        AppChoiceChip(
                                            label: Text('오늘'),
                                            selected: !week,
                                            onSelected: (_) =>
                                                setState(() => week = false)),
                                        SizedBox(width: 10),
                                        AppChoiceChip(
                                            label: Text('7일'),
                                            selected: week,
                                            onSelected: (_) =>
                                                setState(() => week = true))
                                      ]),
                                    SizedBox(height: 18),
                                    if (loading)
                                      Center(child: AppActivityIndicator()),
                                    if (error != null)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 12),
                                          child: AppButton.plainIcon(
                                              onPressed: load,
                                              icon: const AppSymbol(
                                                  Icons.refresh),
                                              label: Text('$error 다시 불러오기'))),
                                    GlassCard(
                                        semanticContainer: false,
                                        child: Padding(
                                            padding: EdgeInsets.all(16),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  if (AppStyle.isBeta(
                                                      context)) ...[
                                                    Row(children: [
                                                      AppIcon(AppIconKind.chart,
                                                          size: 20),
                                                      SizedBox(width: 6),
                                                      Text('적재율 추이',
                                                          style: TextStyle(
                                                              color: AppStyle
                                                                  .coralOf(
                                                                      context),
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800))
                                                    ]),
                                                    SizedBox(height: 10),
                                                    Text(
                                                        latest?.percentLabel ??
                                                            '측정 전',
                                                        style: TextStyle(
                                                            fontSize: 38,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color:
                                                                AppStyle.inkOf(
                                                                    context))),
                                                    Text(
                                                        latest == null
                                                            ? '조회 후 그래프가 표시됩니다.'
                                                            : '마지막 조회 · ${time(latest.at)}',
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: AppStyle
                                                                .mutedOf(
                                                                    context))),
                                                    SizedBox(height: 12),
                                                  ],
                                                  DeviceHistoryChart(
                                                      records: visible),
                                                ]))),
                                    SizedBox(height: 12),
                                    Text(
                                        widget.monitor.history.cloudConnected
                                            ? '서버 공유 기록 · 같은 기기에 배정된 다른 클라이언트에서도 볼 수 있어요.'
                                            : widget.monitor.history
                                                        .cloudError !=
                                                    null
                                                ? '서버 연결을 확인하는 동안 이 기기에 저장된 기록을 표시합니다.'
                                                : '이 기기의 기록 · 서버 연결은 근무를 마친 뒤 다시 로그인하면 활성화됩니다.',
                                        style: TextStyle(
                                            fontSize: 12,
                                            height: 1.6,
                                            color: AppStyle.mutedOf(context))),
                                    if (widget.monitor.history.cloudError !=
                                        null)
                                      Text(
                                          '서버 동기화 지연 · ${widget.monitor.history.cloudError}',
                                          style: TextStyle(
                                              fontSize: 12, height: 1.6)),
                                    SizedBox(height: 16),
                                    if (AppStyle.isBeta(context)) ...[
                                      DeviceSummaryCard(
                                          summary: DevicePeriodSummary(visible),
                                          week: week),
                                      const SizedBox(height: 16),
                                    ],
                                    if (latest != null)
                                      GlassCard(
                                          semanticContainer: false,
                                          child: Padding(
                                              padding: EdgeInsets.all(22),
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text('마지막 적재율'),
                                                    SizedBox(height: 8),
                                                    Text(latest.percentLabel,
                                                        style: TextStyle(
                                                            fontSize: 38,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: Theme.of(
                                                                    context)
                                                                .colorScheme
                                                                .primary)),
                                                    Text(time(latest.at)),
                                                    if (now.difference(
                                                            latest.at) >
                                                        Duration(minutes: 15))
                                                      Text(
                                                          '갱신이 지연되고 있습니다. 지금 조회해 주세요.'),
                                                    if (latest.available ==
                                                        false)
                                                      Text('기기 사용 불가'),
                                                    if (latest.error != null)
                                                      Text(
                                                          '${latest.error}${latest.errorCode == null ? '' : ' [${latest.errorCode}]'}'),
                                                  ]))),
                                    if (widget.monitor.history.historyRecovered)
                                      Text(
                                          '일부 손상된 기록을 제외하고 표시했습니다. 원본은 복구용으로 보존했습니다.'),
                                    if (widget.monitor.storageFailed)
                                      Text(
                                          '현재 조회 결과를 기기에 저장하지 못했습니다. 저장 공간을 확인해 주세요.'),
                                    SizedBox(height: 20),
                                    Text(
                                        widget.monitor.history.cloudConnected
                                            ? '앱이 열려 있을 때 10분마다 서버가 조회합니다. 최근 7일 서버 기록을 페이지별로 불러오며, 조회 공백과 미확인 구간은 점선으로 구분합니다.'
                                            : '앱이 열려 있을 때 10분마다 조회합니다. 최근 7일 기록을 이 기기에 저장하며, 조회 공백과 미확인 구간은 점선으로 구분합니다.',
                                        style: TextStyle(
                                            fontSize: 12, height: 1.6)),
                                    SizedBox(height: 16),
                                    if (widget.monitor.history.hasMore)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 12),
                                          child: AppButton.outlinedIcon(
                                              onPressed:
                                                  loadingMore ? null : loadOlder,
                                              icon:
                                                  const AppSymbol(Icons.history),
                                              label: Text(loadingMore
                                                  ? '이전 서버 기록을 불러오는 중…'
                                                  : '이전 서버 기록 불러오기'))),
                                    Text(
                                        listFilter == 'all'
                                            ? '조회 기록 ${visible.length}회'
                                            : '조회 기록 ${filteredReadings.length} / ${visible.length}회',
                                        style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800)),
                                    if (visible.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            for (final opt in const [
                                              ('all', '전체'),
                                              ('high', '80% 이상'),
                                              ('issue', '오류·사용불가'),
                                            ])
                                              AppChoiceChip(
                                                  label: Text(opt.$2),
                                                  selected:
                                                      listFilter == opt.$1,
                                                  onSelected: (_) => setState(
                                                      () => listFilter =
                                                          opt.$1)),
                                          ]),
                                    ],
                                    SizedBox(height: 12),
                                  ]);
                            })))),
    );
  }
}
