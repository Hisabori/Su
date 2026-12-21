import 'ios_information.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'ios_controls.dart';
import '../models/work_hours.dart';
import 'completion_panel.dart' show completionTime;
import 'package:flutter/material.dart';
import '../models/work_info.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import 'app_icon.dart';
import 'weather_card.dart';
import 'work_steps_preview.dart';

class IosWorkHome extends StatelessWidget {
  const IosWorkHome(
      {super.key,
      required this.info,
      required this.name,
      required this.onStart,
      required this.onCollector,
      required this.onCommunity,
      required this.onHistory,
      this.waitText});
  final WorkInfo info;
  final String? name, waitText;
  final VoidCallback? onStart;
  final VoidCallback onCollector, onCommunity, onHistory;

  @override
  Widget build(BuildContext context) => Center(
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                Text(_dateLabel(DateTime.now()),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppStyle.mutedOf(context))),
                const SizedBox(height: 6),
                Semantics(
                    header: true,
                    child: Text('오늘',
                        style: Theme.of(context).textTheme.headlineLarge)),
                const SizedBox(height: 8),
                Text(
                    name == null || name!.trim().isEmpty
                        ? '오늘도 차근차근 함께해요.'
                        : '${name!.trim()} 님, 오늘도 차근차근 함께해요.',
                    style: TextStyle(
                        fontSize: 17,
                        height: 1.5,
                        color: AppStyle.mutedOf(context))),
                const SizedBox(height: 28),
                const IosSectionHeading(
                    title: '오늘의 근무', subtitle: '배정된 업무와 시간을 확인해 주세요.'),
                GlassSurface(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: .1),
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    child: const AppIcon(AppIconKind.history,
                                        size: 24)),
                                const SizedBox(width: 14),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text('배정된 근무',
                                          style: TextStyle(
                                              fontSize: 13,
                                              color:
                                                  AppStyle.mutedOf(context))),
                                      const SizedBox(height: 4),
                                      Text(info.name,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge),
                                    ])),
                              ]),
                          const SizedBox(height: 20),
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            IosStatusPill(
                                label: '체크리스트 ${info.steps.length}단계',
                                icon: CupertinoIcons.checkmark_square,
                                emphasized: true),
                            if (info.steps.isNotEmpty)
                              IosStatusPill(
                                  label: onStart == null ? '시작 대기' : '시작 가능'),
                            if (_hours.isComplete)
                              IosStatusPill(
                                  label: _hours.durationLabel,
                                  icon: CupertinoIcons.clock),
                          ]),
                          if (_hours.configured) ...[
                            _detail(context, '근무 시작',
                                completionTime(_hours.start!)),
                            _detail(
                                context, '근무 종료', completionTime(_hours.end!)),
                          ],
                          if (!_hours.configured &&
                              info.startTime == null &&
                              info.endTime == null &&
                              info.workMinutes == null &&
                              info.restMinutes == null)
                            const Text('근무 시간 정보가 없습니다.')
                          else ...[
                            if (!_hours.configured && info.startTime != null)
                              _detail(context, '시작 시간', info.startTime!),
                            if (!_hours.configured && info.endTime != null)
                              _detail(context, '종료 시간', info.endTime!),
                            if (info.workMinutes != null)
                              _detail(context, '기준 작업', '${info.workMinutes}분'),
                            if (info.restMinutes != null)
                              _detail(context, '기준 휴식', '${info.restMinutes}분'),
                          ],
                          const SizedBox(height: 20),
                          if (info.steps.isEmpty)
                            const Text('진행할 작업 단계가 없습니다.')
                          else
                            AppButton.filled(
                                onPressed: onStart, child: const Text('작업 시작')),
                          if (waitText != null) ...[
                            const SizedBox(height: 12),
                            Text(waitText!, textAlign: TextAlign.center)
                          ],
                          if (info.steps.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            WorkStepsPreview(steps: info.steps),
                          ],
                        ])),
                const SizedBox(height: 10),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('질문은 음성으로 듣고, 버튼으로 답할 수 있어요.',
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: AppStyle.mutedOf(context)))),
                const SizedBox(height: 24),
                const IosSectionHeading(
                    title: '바로가기', subtitle: '자주 쓰는 기능을 한곳에서'),
                GlassSurface(
                    child: Column(children: [
                  _link(context, '수거기 기록', '적재율 그래프와 조회 기록',
                      AppIconKind.collector, onCollector),
                  const Divider(indent: 66),
                  _link(context, '동료 이야기', '동료의 소식과 공지', AppIconKind.community,
                      onCommunity),
                  const Divider(indent: 66),
                  _link(context, '내 근무기록', '나의 근무 내역', AppIconKind.history,
                      onHistory),
                ])),
                const SizedBox(height: 12),
                const WeatherCard(),
              ])));
  WorkHours get _hours => WorkHours.forDisplay(
      {'work_name': info.name, 'started_at': DateTime.now().toIso8601String()});
  Widget _detail(BuildContext context, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 4,
          children: [
            Text(label,
                style:
                    TextStyle(fontSize: 15, color: AppStyle.mutedOf(context))),
            Text(value,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))
          ]));
  String _dateLabel(DateTime date) => '${date.month}월 ${date.day}일 ${const [
        '월요일',
        '화요일',
        '수요일',
        '목요일',
        '금요일',
        '토요일',
        '일요일'
      ][date.weekday - 1]}';
  Widget _link(BuildContext context, String label, String detail,
          AppIconKind icon, VoidCallback onTap) =>
      Semantics(
          button: true,
          label: label,
          hint: detail,
          onTap: onTap,
          excludeSemantics: true,
          child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              horizontalTitleGap: 14,
              leading: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: switch (icon) {
                        AppIconKind.collector => const Color(0xFF007D70),
                        AppIconKind.community => const Color(0xFF8652C4),
                        _ => const Color(0xFF0066CC),
                      },
                      borderRadius: BorderRadius.circular(9)),
                  child: AppIcon(icon, size: 22, color: Colors.white)),
              title: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(detail),
              trailing: AppSymbol(Icons.chevron_right,
                  size: 18, color: AppStyle.mutedOf(context)),
              onTap: onTap));
}
