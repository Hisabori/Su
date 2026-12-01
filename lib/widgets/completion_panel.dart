import 'app_motion.dart';
import 'app_icon.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';

String completionTime(DateTime value) {
  final time = value.toLocal();
  return '${time.hour < 12 ? '오전' : '오후'} ${time.hour % 12 == 0 ? 12 : time.hour % 12}:${time.minute.toString().padLeft(2, '0')}';
}

class CompletionPanel extends StatelessWidget {
  const CompletionPanel(
      {super.key,
      required this.name,
      required this.start,
      required this.end,
      required this.onHistory,
      required this.onCheckout,
      required this.onDevice,
      this.onCommunity,
      this.onWeather,
      this.onSettings,
      this.scheduled = false,
      this.serverHours = false,
      this.recordedHours = false,
      this.configuredHours = false,
      this.hoursMessage,
      this.onRefreshHours,
      this.activityStart,
      this.activityEnd,
      this.checkoutLabel = '퇴근하기'});
  final String? name;
  final DateTime? start, end, activityStart, activityEnd;
  final VoidCallback onHistory;
  final VoidCallback? onRefreshHours;
  final VoidCallback? onDevice, onCommunity, onWeather, onSettings;
  final String checkoutLabel;
  final VoidCallback? onCheckout;

  /// A server status response alone does not prove a successful result save.
  final bool scheduled, serverHours;
  final bool recordedHours;
  final bool configuredHours;
  final String? hoursMessage;

  @override
  Widget build(BuildContext context) => AppStyle.isIos(context)
      ? iosPanel(context)
      : LayoutBuilder(builder: (context, bounds) {
          final width = math.min(bounds.maxWidth, 600.0);
          final scale = (width / 524).clamp(.7, 1.1);
          final today = DateTime.now();
          final start = this.start?.toLocal(), end = this.end?.toLocal();
          final prefix = start == null ||
                  (start.year == today.year &&
                      start.month == today.month &&
                      start.day == today.day)
              ? '오늘은 '
              : '${start.month}월 ${start.day}일은 ';
          final style = TextStyle(
              fontFamily: 'NanumGothic',
              fontSize: 29 * scale,
              fontWeight: FontWeight.w800,
              height: 1.6,
              color: AppStyle.isBeta(context)
                  ? AppStyle.inkOf(context)
                  : Colors.black);
          final highlight = AppStyle.isBeta(context)
              ? AppStyle.mintOf(context)
              : Color(0xFF5A83A7);
          return ColoredBox(
              color: (AppStyle.isBeta(context)
                  ? Colors.transparent
                  : Color(0xFFEDF1F6)),
              child: SingleChildScrollView(
                  child: Center(
                      child: ConstrainedBox(
                          constraints: BoxConstraints(
                              minWidth: width,
                              maxWidth: width,
                              minHeight: math.max(
                                  bounds.maxHeight,
                                  (AppStyle.isBeta(context) ? 900 : 1100) *
                                      scale)),
                          child: IntrinsicHeight(
                              child: Padding(
                                  padding: EdgeInsets.symmetric(
                                      horizontal: 64 * scale),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        SizedBox(height: 20 * scale),
                                        Row(children: [
                                          if (onWeather != null)
                                            IconButton(
                                                tooltip: '날씨',
                                                onPressed: onWeather,
                                                icon: const Icon(
                                                    Icons.cloud_outlined)),
                                          if (onSettings != null)
                                            IconButton(
                                                tooltip: '설정',
                                                onPressed: onSettings,
                                                icon: const Icon(Icons.tune)),
                                          if (onCommunity != null)
                                            IconButton(
                                                tooltip: '커뮤니티',
                                                onPressed: onCommunity,
                                                icon: AppIcon(
                                                    AppIconKind.community)),
                                          Spacer(),
                                          SizedBox(
                                              width: 50 * scale,
                                              height: 50 * scale,
                                              child: IconButton(
                                                  padding: EdgeInsets.zero,
                                                  tooltip: '기기 상태',
                                                  onPressed: onDevice,
                                                  icon: Image.asset(
                                                      'assets/images/icon_device.png',
                                                      fit: BoxFit.contain))),
                                        ]),
                                        SizedBox(height: 44 * scale),
                                        Image.asset('assets/images/logo.png',
                                            color: AppStyle.isDark(context)
                                                ? Color(0xFFE0F1E9)
                                                : null,
                                            height: 90 * scale,
                                            fit: BoxFit.contain,
                                            semanticLabel: '수호천사'),
                                        SizedBox(
                                            height: (AppStyle.isBeta(context)
                                                    ? 48
                                                    : 98) *
                                                scale),
                                        Text.rich(
                                            TextSpan(children: [
                                              if (name != null &&
                                                  name!.trim().isNotEmpty) ...[
                                                TextSpan(
                                                    text: name!.trim(),
                                                    style: TextStyle(
                                                        color: highlight)),
                                                TextSpan(text: ' 님,\n'),
                                              ],
                                              TextSpan(text: '수고하셨습니다.'),
                                            ]),
                                            style: style),
                                        SizedBox(
                                            height: (AppStyle.isBeta(context)
                                                    ? 32
                                                    : 52) *
                                                scale),
                                        if (serverHours) ...[
                                          Text(
                                              recordedHours
                                                  ? '서버 저장 근무시간'
                                                  : configuredHours
                                                      ? '정해진 근무시간'
                                                      : '서버 기준 근무시간',
                                              style: TextStyle(
                                                  fontSize: 13,
                                                  color: AppStyle.mutedOf(
                                                      context))),
                                          const SizedBox(height: 8),
                                        ],
                                        if (serverHours &&
                                            (start == null || end == null)) ...[
                                          Text(
                                              start != null
                                                  ? '근무 시작 ${completionTime(start)}'
                                                  : end != null
                                                      ? '근무 종료 ${completionTime(end)}'
                                                      : '예정 근무시간이 설정되지 않았어요',
                                              style: style),
                                          const SizedBox(height: 8),
                                          Text(
                                              hoursMessage ??
                                                  '서버에서 ${start == null && end == null ? '근무시간을' : start == null ? '시작 시간을' : '종료 시간을'} 받지 못했습니다. ${scheduled ? '근무기록에서 저장 상태를 확인해 주세요.' : '작업 결과는 저장되어 있습니다.'}',
                                              style: TextStyle(
                                                  color:
                                                      AppStyle.mutedOf(context),
                                                  height: 1.5)),
                                          if (onRefreshHours != null)
                                            Align(
                                                alignment: Alignment.centerLeft,
                                                child: TextButton(
                                                    onPressed: onRefreshHours,
                                                    child: const Text(
                                                        '근무시간 다시 확인'))),
                                        ] else
                                          Text.rich(
                                              TextSpan(children: [
                                                TextSpan(
                                                    text: recordedHours
                                                        ? '서버에 저장된 근무시간은\n'
                                                        : serverHours
                                                            ? '정해진 근무시간은\n'
                                                            : prefix),
                                                if (start != null)
                                                  TextSpan(
                                                      text:
                                                          completionTime(start),
                                                      style: TextStyle(
                                                          color: highlight))
                                                else
                                                  TextSpan(
                                                      text: '시각 미확인',
                                                      style: TextStyle(
                                                          color: highlight)),
                                                TextSpan(
                                                    text: serverHours
                                                        ? '부터\n'
                                                        : scheduled
                                                            ? ' 근무 시작,\n'
                                                            : '에\n일을 시작 하셨고,\n'),
                                                if (end != null)
                                                  TextSpan(
                                                      text: completionTime(end),
                                                      style: TextStyle(
                                                          color: highlight))
                                                else
                                                  TextSpan(
                                                      text: '시각 미확인',
                                                      style: TextStyle(
                                                          color: highlight)),
                                                TextSpan(
                                                    text: serverHours
                                                        ? '까지입니다.'
                                                        : scheduled
                                                            ? '에 일을\n마무리할 예정입니다.'
                                                            : '에 일을\n마무리 하셨습니다.'),
                                              ]),
                                              style: style),
                                        if (serverHours &&
                                            (activityStart != null ||
                                                activityEnd != null))
                                          Material(
                                              type: MaterialType.transparency,
                                              child: ExpansionTile(
                                                  tilePadding: EdgeInsets.zero,
                                                  title: Text('앱 작업 시각',
                                                      style: TextStyle(
                                                          fontSize: 13,
                                                          color:
                                                              AppStyle.mutedOf(
                                                                  context))),
                                                  children: [
                                                    Text(
                                                        '응답 시작: ${activityStart == null ? '시각 미확인' : completionTime(activityStart!)}'),
                                                    Text(
                                                        '응답 완료: ${activityEnd == null ? '시각 미확인' : completionTime(activityEnd!)}'),
                                                  ])),
                                        Spacer(),
                                        Semantics(
                                            liveRegion: true,
                                            child: Text(
                                                scheduled
                                                    ? '예정된 근무 시간입니다. 완료 기록은 근무기록에서 확인해 주세요.'
                                                    : '서버에 작업 결과를 저장했습니다.',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: AppStyle.mutedOf(
                                                        context)))),
                                        SizedBox(height: 14 * scale),
                                        ConstrainedBox(
                                            constraints: BoxConstraints(
                                                minHeight: 65 * scale),
                                            child: FilledButton(
                                                onPressed: onHistory,
                                                style: FilledButton.styleFrom(
                                                    backgroundColor: (AppStyle
                                                            .isBeta(context)
                                                        ? AppStyle.navy
                                                        : Color(0xFF104B83)),
                                                    foregroundColor:
                                                        Colors.white,
                                                    shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                26 * scale))),
                                                child: Text('근무기록 자세히 보기',
                                                    style: TextStyle(
                                                        fontFamily:
                                                            'NanumGothic',
                                                        fontSize: 23 * scale,
                                                        fontWeight:
                                                            FontWeight.w800)))),
                                        SizedBox(height: 24 * scale),
                                        ConstrainedBox(
                                            constraints: BoxConstraints(
                                                minHeight: 65 * scale),
                                            child: OutlinedButton(
                                                onPressed: onCheckout,
                                                style: OutlinedButton.styleFrom(
                                                    backgroundColor: AppStyle.surfaceOf(
                                                        context),
                                                    foregroundColor:
                                                        AppStyle.inkOf(context),
                                                    side: BorderSide(
                                                        color: AppStyle.isBeta(context)
                                                            ? AppStyle.lineOf(
                                                                context)
                                                            : Color(
                                                                0xFF96999D)),
                                                    shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                26 * scale))),
                                                child: Text(checkoutLabel,
                                                    style: TextStyle(fontFamily: 'NanumGothic', fontSize: 23 * scale, fontWeight: FontWeight.w800)))),
                                        SizedBox(height: 40 * scale),
                                      ])))))));
        });
  Widget iosPanel(BuildContext context) => SafeArea(
      child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                            alignment: Alignment.centerLeft,
                            child: scheduled
                                ? Icon(
                                    scheduled
                                        ? Icons.schedule
                                        : Icons.check_circle_outline,
                                    size: 48,
                                    color:
                                        Theme.of(context).colorScheme.primary)
                                : const AppMotion(success: true)),
                        const SizedBox(height: 18),
                        Text(
                            name == null || name!.trim().isEmpty
                                ? '수고하셨습니다.'
                                : '${name!.trim()} 님,\n수고하셨습니다.',
                            style: Theme.of(context).textTheme.headlineLarge),
                        const SizedBox(height: 24),
                        GlassSurface(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                      recordedHours
                                          ? '서버 저장 근무시간'
                                          : configuredHours
                                              ? '정해진 근무시간'
                                              : serverHours
                                                  ? '서버 기준 근무시간'
                                                  : scheduled
                                                      ? '예정된 근무시간'
                                                      : '근무시간',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: AppStyle.mutedOf(context))),
                                  const SizedBox(height: 14),
                                  if (serverHours &&
                                      (start == null || end == null)) ...[
                                    Text(
                                        start != null
                                            ? '근무 시작 ${completionTime(start!)}'
                                            : end != null
                                                ? '근무 종료 ${completionTime(end!)}'
                                                : '예정 근무시간이 설정되지 않았어요',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    const SizedBox(height: 8),
                                    Text(hoursMessage ??
                                        '서버에서 ${start == null && end == null ? '근무시간을' : start == null ? '시작 시간을' : '종료 시간을'} 받지 못했습니다. ${scheduled ? '근무기록에서 저장 상태를 확인해 주세요.' : '작업 결과는 저장되어 있습니다.'}'),
                                    if (onRefreshHours != null)
                                      TextButton(
                                          onPressed: onRefreshHours,
                                          child: const Text('근무시간 다시 확인')),
                                  ] else ...[
                                    Text(
                                        start == null
                                            ? '시각 미확인'
                                            : completionTime(start!),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    const Padding(
                                        padding:
                                            EdgeInsets.symmetric(vertical: 8),
                                        child: Icon(Icons.arrow_downward,
                                            size: 18)),
                                    Text(
                                        end == null
                                            ? '시각 미확인'
                                            : completionTime(end!),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge),
                                    if (scheduled)
                                      const Padding(
                                          padding: EdgeInsets.only(top: 8),
                                          child: Text('근무를 마무리할 예정입니다.')),
                                  ],
                                ])),
                        if (serverHours &&
                            (activityStart != null || activityEnd != null))
                          ExpansionTile(
                              tilePadding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              title: const Text('앱 작업 시각'),
                              children: [
                                Text(
                                    '응답 시작: ${activityStart == null ? '시각 미확인' : completionTime(activityStart!)}'),
                                Text(
                                    '응답 완료: ${activityEnd == null ? '시각 미확인' : completionTime(activityEnd!)}'),
                              ]),
                        const SizedBox(height: 20),
                        Semantics(
                            liveRegion: true,
                            child: Text(
                                scheduled
                                    ? '예정된 근무 시간입니다. 완료 기록은 근무기록에서 확인해 주세요.'
                                    : '서버에 작업 결과를 저장했습니다.',
                                style: TextStyle(
                                    fontSize: 13,
                                    height: 1.5,
                                    color: AppStyle.mutedOf(context)))),
                        const SizedBox(height: 20),
                        FilledButton(
                            onPressed: onHistory,
                            child: const Text('근무기록 자세히 보기')),
                        const SizedBox(height: 12),
                        OutlinedButton(
                            onPressed: onCheckout, child: Text(checkoutLabel)),
                        const SizedBox(height: 12),
                        Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              if (onWeather != null)
                                TextButton.icon(
                                    onPressed: onWeather,
                                    icon: const Icon(Icons.cloud_outlined),
                                    label: const Text('날씨')),
                              if (onSettings != null)
                                TextButton.icon(
                                    onPressed: onSettings,
                                    icon: const Icon(Icons.tune),
                                    label: const Text('설정')),
                              if (onDevice != null)
                                TextButton.icon(
                                    onPressed: onDevice,
                                    icon: const Icon(Icons.recycling_outlined),
                                    label: const Text('기기 상태')),
                              if (onCommunity != null)
                                TextButton.icon(
                                    onPressed: onCommunity,
                                    icon: const Icon(Icons.chat_bubble_outline),
                                    label: const Text('커뮤니티')),
                            ]),
                      ])))));
}
