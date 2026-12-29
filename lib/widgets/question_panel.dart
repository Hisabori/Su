import 'ios_controls.dart';
import 'app_icon.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import 'ios_question_panel.dart';

class QuestionPanel extends StatefulWidget {
  const QuestionPanel(
      {super.key,
      required this.prompt,
      required this.current,
      required this.total,
      required this.speaking,
      required this.listening,
      required this.onReplay,
      required this.onSpeech,
      required this.onYes,
      required this.onNo,
      required this.onSettings,
      required this.onDevice,
      this.stepName,
      this.media,
      this.mediaStatus,
      this.speechUnavailable = false});
  final String prompt;
  final String? stepName;
  final Widget? media;
  final String? mediaStatus;
  final bool speechUnavailable;
  final int current, total;
  final bool speaking, listening;
  final VoidCallback onReplay, onSpeech, onSettings, onDevice;
  final VoidCallback? onYes, onNo;

  @override
  State<QuestionPanel> createState() => _QuestionPanelState();
}

class _QuestionPanelState extends State<QuestionPanel> {
  bool largePrompt = false;

  void toggleLargePrompt() => setState(() => largePrompt = !largePrompt);

  Widget roundButton(
      BuildContext context, String asset, String label, VoidCallback action) {
    final modern = AppStyle.isBeta(context);
    final button = Semantics(
        label: label,
        button: true,
        onTap: action,
        excludeSemantics: true,
        child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: IconButton(
                padding: EdgeInsets.zero,
                style:
                    IconButton.styleFrom(backgroundColor: Colors.transparent),
                onPressed: action,
                icon: modern
                    ? AppIcon(
                        label == '설정'
                            ? AppIconKind.settings
                            : label == '기기 상태'
                                ? AppIconKind.collector
                                : AppIconKind.replay,
                        size: 28)
                    : Image.asset(asset,
                        excludeFromSemantics: true,
                        width: 42,
                        height: 42,
                        fit: BoxFit.contain))));
    if (modern) {
      return GlassSurface(
          width: 48, radius: 17, child: SizedBox(height: 48, child: button));
    }
    return Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 8)]),
        child: button);
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    final stepName = widget.stepName?.trim();
    final media = widget.media;
    final mediaStatus = widget.mediaStatus;
    final speechUnavailable = widget.speechUnavailable;
    final current = widget.current;
    final total = widget.total;
    final speaking = widget.speaking;
    final listening = widget.listening;
    final onReplay = widget.onReplay;
    final onSpeech = widget.onSpeech;
    final onSettings = widget.onSettings;
    final onDevice = widget.onDevice;
    final onYes = widget.onYes;
    final onNo = widget.onNo;

    return AppStyle.isIos(context)
        ? IosQuestionPanel(
            question: widget,
            largePrompt: largePrompt,
            onToggleLargePrompt: toggleLargePrompt,
          )
        : LayoutBuilder(builder: (context, bounds) {
          final width = math.min(bounds.maxWidth, 560.0);
          final scale = (width / 414).clamp(.75, 1.25);
          final textScale = MediaQuery.textScalerOf(context);
          final extra = math.max(0.0, textScale.scale(16) / 16 - 1);
          final answerHeight =
              math.max(66 * scale, textScale.scale(21 * scale) * 1.4 + 24);
          final answerAreaHeight =
              extra > .4 ? answerHeight * 2 + 12 : answerHeight;
          final statusHeight =
              math.max(60 * scale, textScale.scale(17 * scale) * 1.5 + 24);
          final cardExtra = extra * 160 * scale +
              (answerAreaHeight - 66 * scale) +
              (statusHeight - 60 * scale);
          final minHeight = math.max(bounds.maxHeight,
              840 * scale + 32 + cardExtra + extra * 160 * scale);
          final fraction = (current / total).clamp(0.0, 1.0);
          final border = Border.all(
              color: (AppStyle.isBeta(context)
                  ? AppStyle.lineOf(context)
                  : Color(0xFF596268)),
              width: AppStyle.isBeta(context) ? 1.4 : 2.3);
          final textStyle = TextStyle(
              fontSize: 21 * scale,
              fontWeight: FontWeight.w800,
              color: AppStyle.isBeta(context)
                  ? AppStyle.inkOf(context)
                  : Colors.black,
              height: 1.25);
          Widget answerButton(
              String text, Color color, VoidCallback? callback) {
            final button = SizedBox(
                height: answerHeight,
                child: AppButton.filled(
                    onPressed: callback,
                    style: FilledButton.styleFrom(
                        backgroundColor: color,
                        foregroundColor: Colors.white,
                        textStyle: TextStyle(
                            fontFamily: 'NanumGothic',
                            fontSize: 21 * scale,
                            fontWeight: FontWeight.w800),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                                (AppStyle.isBeta(context) ? 24 : 11) * scale))),
                    child: Text(text)));
            return extra > .4
                ? SizedBox(width: double.infinity, child: button)
                : Expanded(child: button);
          }

          return SingleChildScrollView(
              child: Center(
                  child: SizedBox(
                      width: width,
                      height: minHeight,
                      child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20 * scale),
                          child: Column(children: [
                            SizedBox(height: 20 * scale),
                            Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  roundButton(
                                      context,
                                      'assets/images/Icon_set.png',
                                      '설정',
                                      onSettings),
                                  IconButton(
                                      tooltip: largePrompt
                                          ? '기본 글자 크기'
                                          : '질문 크게 보기',
                                      onPressed: toggleLargePrompt,
                                      icon: AppSymbol(
                                          Icons.text_fields,
                                          color: largePrompt
                                              ? AppStyle.blueOf(context)
                                              : AppStyle.inkOf(context))),
                                  roundButton(
                                      context,
                                      'assets/images/icon_device.png',
                                      '기기 상태',
                                      onDevice),
                                ]),
                            SizedBox(height: 18 * scale),
                            Stack(alignment: Alignment.center, children: [
                              Container(
                                  margin: EdgeInsets.symmetric(
                                      horizontal: 60 * scale),
                                  constraints:
                                      BoxConstraints(minHeight: 44 * scale),
                                  padding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 8),
                                  decoration: BoxDecoration(
                                      color: AppStyle.surfaceOf(context),
                                      borderRadius: BorderRadius.circular(30)),
                                  child: Wrap(
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 16,
                                      runSpacing: 4,
                                      children: [
                                        if (stepName != null &&
                                            stepName.isNotEmpty)
                                          Text(stepName,
                                              style: textStyle.copyWith(
                                                  fontSize: 14 * scale,
                                                  color: AppStyle.blueOf(
                                                      context))),
                                        Text('질문 $current / $total',
                                            style: textStyle.copyWith(
                                                fontSize: 16 * scale)),
                                        Text('+${total - current} 남음',
                                            style: textStyle.copyWith(
                                                fontSize: 14 * scale)),
                                      ])),
                              if (!speaking)
                                Align(
                                    alignment: Alignment.centerRight,
                                    child: roundButton(
                                        context,
                                        'assets/images/Icon_replay.png',
                                        '다시 듣기',
                                        onReplay)),
                            ]),
                            SizedBox(height: 16 * scale),
                            Stack(alignment: Alignment.topCenter, children: [
                              GlassBox(
                                  margin: EdgeInsets.only(top: 44 * scale),
                                  height: (media == null ? 480 : 520) * scale +
                                      cardExtra,
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                      color: AppStyle.isBeta(context)
                                          ? Color(0xBFFFFFFF)
                                          : Colors.white,
                                      border: border,
                                      borderRadius: BorderRadius.circular(
                                          (AppStyle.isBeta(context) ? 28 : 20) *
                                              scale),
                                      boxShadow: AppStyle.isBeta(context)
                                          ? AppStyle.shadow
                                          : [
                                              BoxShadow(
                                                  color: Color(0x26000000),
                                                  blurRadius: 9,
                                                  offset: Offset(0, 4))
                                            ]),
                                  padding: EdgeInsets.fromLTRB(24 * scale,
                                      64 * scale, 24 * scale, 26 * scale),
                                  child: Column(children: [
                                    Expanded(
                                        child: media == null
                                            ? Center(
                                                child: SingleChildScrollView(
                                                    child: Text(prompt,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: largePrompt
                                                            ? textStyle.copyWith(
                                                                fontSize:
                                                                    26 * scale,
                                                                height: 1.35)
                                                            : textStyle)))
                                            : SingleChildScrollView(
                                                child: Column(children: [
                                                media,
                                                SizedBox(height: 14 * scale),
                                                Text(prompt,
                                                    textAlign: TextAlign.center,
                                                    style: textStyle.copyWith(
                                                        fontSize: (largePrompt
                                                                ? 22
                                                                : 18) *
                                                            scale)),
                                              ]))),
                                    SizedBox(height: 24 * scale),
                                    SizedBox(
                                        width: double.infinity,
                                        height: statusHeight,
                                        child: AppButton.outlinedIcon(
                                            onPressed: speaking || media != null
                                                ? null
                                                : onSpeech,
                                            style: OutlinedButton.styleFrom(
                                                side: BorderSide(
                                                    color: AppStyle.isBeta(context)
                                                        ? AppStyle.lineOf(
                                                            context)
                                                        : Color(0xFF596268),
                                                    width:
                                                        AppStyle.isBeta(context)
                                                            ? 1.4
                                                            : 2.3),
                                                disabledForegroundColor:
                                                    AppStyle.inkOf(context),
                                                foregroundColor:
                                                    AppStyle.inkOf(context),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            15 * scale))),
                                            icon: media != null
                                                ? AppSymbol(Icons.ondemand_video,
                                                    color: AppStyle.inkOf(context))
                                                : Image.asset(speaking ? 'assets/images/Icon_speak.png' : 'assets/images/Icon_mic.png', width: 30 * scale, height: 30 * scale),
                                            label: Text(
                                                media != null
                                                    ? (mediaStatus ?? '영상을 시청해 주세요.')
                                                    : speaking
                                                        ? '질문 읽는중…'
                                                        : listening
                                                            ? '답변 듣는중…'
                                                            : speechUnavailable
                                                                ? '음성 인식을 사용할 수 없어요'
                                                                : '음성 버튼을 눌러주세요.',
                                                style: textStyle.copyWith(fontSize: (speaking || listening ? 17 : 14) * scale)))),
                                    SizedBox(
                                        height: media == null ? 26 * scale : 0),
                                    // Reserve the answer area while speaking to avoid moving the card.
                                    SizedBox(
                                        height: media == null
                                            ? answerAreaHeight
                                            : 0,
                                        child: speaking || media != null
                                            ? null
                                            : Flex(
                                                direction: extra > .4
                                                    ? Axis.vertical
                                                    : Axis.horizontal,
                                                children: [
                                                    answerButton(
                                                        '예',
                                                        (AppStyle.isBeta(
                                                                context)
                                                            ? AppStyle.navy
                                                            : Color(
                                                                0xFF104B83)),
                                                        onYes),
                                                    SizedBox(
                                                        width: extra > .4
                                                            ? 0
                                                            : 18 * scale,
                                                        height: extra > .4
                                                            ? 12
                                                            : 0),
                                                    answerButton(
                                                        '아니요',
                                                        Color(0xFFEB7134),
                                                        onNo),
                                                  ])),
                                  ])),
                              Image.asset('assets/images/chr_rab.png',
                                  width: 92 * scale, height: 92 * scale),
                            ]),
                            Spacer(),
                            Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 12 * scale),
                                child: LayoutBuilder(
                                    builder: (context, bar) => Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                  child: AppProgressIndicator(
                                                      value: fraction,
                                                      minHeight: 18 * scale,
                                                      color: AppStyle.isBeta(
                                                              context)
                                                          ? AppStyle.teal
                                                          : Color(0xFF18832B),
                                                      backgroundColor: AppStyle
                                                              .isBeta(context)
                                                          ? AppStyle.lineOf(
                                                              context)
                                                          : Color(0xFFA6A6A6))),
                                              Positioned(
                                                  left: ((bar.maxWidth -
                                                              62 * scale) *
                                                          fraction)
                                                      .clamp(0, bar.maxWidth),
                                                  bottom: -1 * scale,
                                                  child: Image.asset(
                                                      'assets/images/chr_t.png',
                                                      width: 62 * scale)),
                                            ]))),
                            SizedBox(height: 10 * scale),
                            Text('진행률 $current/$total',
                                style:
                                    textStyle.copyWith(fontSize: 20 * scale)),
                            SizedBox(height: 28 * scale),
                          ])))));
        });
  }
}
