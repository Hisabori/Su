import 'ios_information.dart';
import 'ios_controls.dart';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import 'question_panel.dart';

class IosQuestionPanel extends StatelessWidget {
  const IosQuestionPanel({
    super.key,
    required this.question,
    this.largePrompt = false,
    this.onToggleLargePrompt,
  });
  final QuestionPanel question;
  final bool largePrompt;
  final VoidCallback? onToggleLargePrompt;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final stepName = q.stepName?.trim();
    return SafeArea(
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text('근무 진행',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge)),
                            if (onToggleLargePrompt != null)
                              IconButton(
                                  tooltip: largePrompt
                                      ? '기본 글자 크기'
                                      : '질문 크게 보기',
                                  onPressed: onToggleLargePrompt,
                                  icon: AppSymbol(
                                      Icons.text_fields,
                                      color: largePrompt
                                          ? AppStyle.blueOf(context)
                                          : null)),
                            IconButton(
                                tooltip: '기기 상태',
                                onPressed: q.onDevice,
                                icon:
                                    const AppSymbol(Icons.recycling_outlined)),
                            IconButton(
                                tooltip: '설정',
                                onPressed: q.onSettings,
                                icon: const AppSymbol(Icons.settings_outlined))
                          ]),
                          const SizedBox(height: 22),
                          GlassSurface(
                              padding: const EdgeInsets.all(16),
                              radius: 20,
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        spacing: 12,
                                        runSpacing: 8,
                                        children: [
                                          IosStatusPill(
                                              label:
                                                  '질문 ${q.current} / ${q.total}',
                                              emphasized: true),
                                          if (stepName != null &&
                                              stepName.isNotEmpty)
                                            IosStatusPill(label: stepName),
                                          Text(
                                              '${q.total > q.current ? q.total - q.current : 0}개 남음',
                                              style: TextStyle(
                                                  fontSize: 13,
                                                  color: AppStyle.mutedOf(
                                                      context))),
                                        ]),
                                    const SizedBox(height: 14),
                                    AppProgressIndicator(
                                        value: q.total > 0
                                            ? (q.current / q.total)
                                                .clamp(0.0, 1.0)
                                            : 0,
                                        minHeight: 6),
                                  ])),
                          const SizedBox(height: 22),
                          GlassSurface(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (q.media != null) ...[
                                      q.media!,
                                      const SizedBox(height: 20)
                                    ],
                                    Semantics(
                                        header: true,
                                        child: Text(q.prompt,
                                            style: TextStyle(
                                                fontSize: q.media == null
                                                    ? (largePrompt ? 32 : 26)
                                                    : (largePrompt ? 24 : 20),
                                                height: 1.5,
                                                fontWeight: largePrompt
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                                color:
                                                    AppStyle.inkOf(context)))),
                                    const SizedBox(height: 24),
                                    AppButton.outlinedIcon(
                                        style: OutlinedButton.styleFrom(
                                            disabledForegroundColor:
                                                AppStyle.mutedOf(context)),
                                        onPressed: q.speaking || q.media != null
                                            ? null
                                            : q.onSpeech,
                                        icon: AppSymbol(q.media != null
                                            ? Icons.play_circle_outline
                                            : q.listening
                                                ? Icons.mic
                                                : Icons.mic_none),
                                        label: Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 8),
                                            child: Text(
                                                q.media != null
                                                    ? (q.mediaStatus ??
                                                        '영상을 시청해 주세요.')
                                                    : q.speaking
                                                        ? '질문 읽는중…'
                                                        : q.listening
                                                            ? '답변 듣는중…'
                                                            : q.speechUnavailable
                                                                ? '음성 인식을 사용할 수 없어요'
                                                                : '음성 버튼을 눌러주세요.',
                                                textAlign: TextAlign.center))),
                                    if (!q.speaking)
                                      Align(
                                          alignment: Alignment.centerRight,
                                          child: AppButton.plainIcon(
                                              onPressed: q.onReplay,
                                              icon: const AppSymbol(
                                                  Icons.replay,
                                                  size: 20),
                                              label: const Text('다시 듣기'))),
                                  ])),
                          if (q.media == null && !q.speaking) ...[
                            const SizedBox(height: 24),
                            AppButton.filled(
                                onPressed: q.onYes,
                                child: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 6),
                                    child: Text('예'))),
                            const SizedBox(height: 12),
                            AppButton.outlined(
                                onPressed: q.onNo,
                                child: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 6),
                                    child: Text('아니요'))),
                          ],
                        ])))));
  }
}
