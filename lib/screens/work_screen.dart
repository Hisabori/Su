import 'dart:async';
import 'package:flutter/cupertino.dart'
    show showCupertinoDialog, CupertinoAlertDialog, CupertinoDialogAction;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/work_hours.dart';
import '../models/work_info.dart';
import '../models/work_result.dart';
import '../models/work_schedule.dart';
import '../services/access_service.dart';
import '../services/api_service.dart';
import '../services/app_preferences.dart';
import '../services/app_shortcut.dart';
import '../services/device_check_journal.dart';
import '../services/device_cloud_service.dart';
import '../services/device_history_service.dart';
import '../services/diagnostic_log.dart';
import '../services/kiosk_result_sync.dart';
import '../services/kiosk_sync_scope.dart';
import '../services/passkey_service.dart';
import '../services/result_submission_service.dart';
import '../services/server_work_hours_service.dart';
import '../services/service_log_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../services/update_checkpoint.dart';
import '../services/weather_service.dart';
import '../services/work_draft_service.dart';
import '../services/work_log_service.dart';
import '../theme/app_style.dart';
import '../utils/kiosk_values.dart';
import '../widgets/app_activity_indicator.dart';
import '../widgets/app_icon.dart';
import '../widgets/completion_panel.dart';
import '../widgets/glass_action_bar.dart';
import '../widgets/glass_notice_dialog.dart';
import '../widgets/ios_controls.dart';
import '../widgets/kiosk_status_dialog.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/question_panel.dart';
import '../widgets/weather_card.dart';
import '../widgets/work_home_panel.dart';
import '../widgets/work_message.dart';
import '../widgets/work_settings_sheet.dart';
import '../widgets/work_video.dart';
import 'community_screen.dart';
import 'device_history_screen.dart';
import 'passkey_screen.dart';
import 'result_log_screen.dart';

part 'work_screen_audio.dart';
part 'work_screen_device.dart';
part 'work_screen_session.dart';

int clampRestSeconds(DateTime began, DateTime until, DateTime now) {
  final end = now.isAfter(until) ? until : now;
  if (end.isBefore(began)) return 0;
  return end.difference(began).inSeconds;
}

class WorkScreen extends StatefulWidget {
  const WorkScreen({super.key});
  @override
  State<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends State<WorkScreen> with WidgetsBindingObserver {
  final api = ApiService();
  late final kioskResultSync = KioskResultSync(api);
  String? adminCheckNotice;
  bool adminSyncing = false;
  bool kioskSyncPending = false;
  bool get adminSyncBlocksSession {
    if (!adminSyncing) return false;
    notice('관리자 점검 저장을 확인 중입니다. 완료 후 다시 시도해 주세요.');
    return true;
  }

  final tts = TtsService();
  final speech = SpeechService();
  final logs = WorkLogService();
  final drafts = WorkDraftService();
  int? sessionUser;
  String? displayName;
  DateTime? lastCheckpoint;
  bool draftWarning = false;
  WorkInfo? work;
  String? error;
  bool autoLoginEnabled = true;
  WorkStatusResponse? workStatus;
  bool loading = true,
      started = false,
      saving = false,
      listening = false,
      complete = false,
      awaitingSave = false;
  int index = 0, questionIndex = 0;
  DateTime? startedAt, stepStartedAt, restStartedAt, restUntil;
  int restSeconds = 0, stepRestSeconds = 0;
  bool foreground = true, submitting = false;
  bool? pendingVideoResult;
  bool speaking = false;
  int mediaBlocks = 0;
  bool get mediaBlocked => mediaBlocks > 0;
  bool speechUnavailable = false, speechEnabled = true;
  bool pwaAdmin = false;
  bool collectorNoticeOpen = false;

  void updateState(VoidCallback fn) => setState(fn);

  void holdMedia() {
    if (mounted) setState(() => mediaBlocks++);
  }

  void releaseMedia() {
    if (mounted) {
      setState(() {
        if (mediaBlocks > 0) mediaBlocks--;
      });
    }
  }

  final preferences = AppPreferences();
  late final DeviceMonitor deviceMonitor;
  final deviceCloud = DeviceCloudService();
  final access = AccessService();
  bool accessStarted = false, accessRecording = false, accessRecorded = false;
  String? accessError;
  final accessBackground = Stopwatch();
  int promptReadGeneration = 0, speechRequestGeneration = 0;
  bool checkedOut = false, checkingOut = false, checkoutConfirmed = false;
  List<Map<String, dynamic>> completedHistory = [];
  final answers = <Map<String, dynamic>>[];
  final deviceChecks = <Map<String, dynamic>>[];
  final deviceCheckKeys = <String>[];
  final workCheckNotice = ValueNotifier<String>('');
  String? manualCheckIssue;
  final _manualDeviceReads = <Future<DeviceReading?>>{};
  late final deviceCheckJournal = DeviceCheckJournal(
      records: deviceChecks,
      keys: deviceCheckKeys,
      persist: () async {
        await checkpoint();
        if (draftWarning) {
          throw StateError('Device check checkpoint unavailable');
        }
      });
  Map<String, dynamic>? pendingRecord;
  bool hoursLookupBusy = false;
  String? hoursLookupMessage;
  DateTime? scheduleAnchor, plannedStart;
  bool enteringRest = false, promptPending = false, automaticEnd = false;
  DateTime? get stepSchedule =>
      started ? WorkSchedule.timeOnDay(step.startTime, startedAt!) : null;
  Timer? timer;
  int get remainingSeconds =>
      step.workSeconds -
      DateTime.now().difference(stepStartedAt!).inSeconds +
      stepRestSeconds;
  WorkStep get step => work!.steps[index];
  String get prompt =>
      step.questions.isEmpty ? step.prompt : step.questions[questionIndex];

  void notice(String message) {
    if (mounted) {
      AppNotice.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    registerUpdateCheckpoint(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (mounted && (saving || checkingOut)) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Checkpoint busy timeout');
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (!mounted) return;
      await checkpoint();
      if (draftWarning) throw StateError('Checkpoint unavailable');
    });
    deviceMonitor = DeviceMonitor(
        fetch: fetchDeviceReading,
        history: DeviceHistoryService(
            remoteLoad: deviceCloud.load,
            remoteSample: deviceCloud.sample,
            remoteLoadMore: deviceCloud.loadMore,
            remoteHasMore: () => deviceCloud.hasMore));
    speech.onListeningChanged = (value) {
      if (mounted) setState(() => listening = value);
    };
    speech.onErrorMessage = (message) {
      if (!mounted) return;
      setState(() {
        listening = false;
        speechUnavailable = true;
      });
      notice(message);
    };
    tts.onSpeakingChanged = (value) {
      if (mounted) setState(() => speaking = value);
    };
    load();
  }

  @override
  void dispose() {
    WeatherService.clearSessionKey();
    registerUpdateCheckpoint(null);
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    deviceMonitor.dispose();
    deviceCloud.close();
    access.close();
    tts.onSpeakingChanged = null;
    speech.onListeningChanged = null;
    speech.onErrorMessage = null;
    unawaited(stopAudio());
    api.close();
    workCheckNotice.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!accessBackground.isRunning) accessBackground.start();
    }
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      unawaited(stopAudio());
      unawaited(checkpoint());
      if (mounted) setState(() => listening = false);
    } else if (mounted) {
      if (accessBackground.elapsed >= const Duration(seconds: 30)) {
        unawaited(recordAccess(newEvent: true));
      }
      accessBackground.stop();
      accessBackground.reset();
      tick();
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
      workStatus = null;
    });
    try {
      speechEnabled = await preferences.speechEnabled();
      tts.speed = await preferences.speechSpeed();
      autoLoginEnabled = await preferences.autoLoginEnabled();
      sessionUser = await api.tokens.userId();
      kioskSyncPending = await kioskResultSync.hasPending(sessionUser);
      if (!accessStarted) {
        accessStarted = true;
        unawaited(recordAccess());
      }
      final profile = await api.tokens.device();
      pwaAdmin = profile['pwa_admin'] == true;
      displayName =
          profile['name'] is String ? profile['name'] as String : null;
      final data = await api.getWorkInfo();
      ServiceLog.record(
        category: 'work',
        code: 'WORK-INFO-OK',
        message: '오늘의 근무 정보를 불러왔습니다. (${data.steps.length}단계)',
      );
      if (mounted) {
        setState(() {
          work = data;
          plannedStart = WorkSchedule.timeOnDay(
              work!.steps.isNotEmpty
                  ? work!.steps.first.startTime ?? work!.startTime
                  : work!.startTime,
              DateTime.now());
        });
        if (!await restoreCompletion()) await restoreDraft();
      }
    } on WorkStatusResponse catch (status) {
      ServiceLog.record(
        category: 'work',
        code: 'WORK-STATUS-7',
        message: '서버 근무 상태 안내 수신 (응답 코드 7)',
      );
      if (mounted) {
        setState(() => workStatus = status);
        // A status response can still carry the original assignment. Restore
        // completion only with the existing same-account/day/assignment receipt.
        final raw = status.response;
        if (raw['work'] is Map<String, dynamic>) {
          WorkInfo? assignment;
          try {
            assignment = WorkInfo.fromJson(raw);
          } on FormatException {
            // Partial schedule data is still useful for the summary below.
          }
          if (assignment != null) {
            work = assignment;
            try {
              await restoreCompletion();
            } on ApiFailure catch (e) {
              if (mounted) notice(e.message);
            }
          }
        }
      }
    } catch (e) {
      ServiceLog.record(
        category: 'work',
        level: 'error',
        code: 'WORK-INFO-ERR',
        message: '근무 정보를 불러오지 못했습니다.',
      );
      if (mounted) {
        setState(
            () => error = e is ApiFailure ? e.message : '작업 정보를 불러오지 못했습니다.');
      }
    } finally {
      if (mounted && complete && !checkedOut) await recoverStoredWorkHours();
      if (mounted) {
        setState(() => loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => openShortcut());
        timer?.cancel();
        timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
      }
    }
  }

  void tick() {
    if (!mounted || !foreground) return;
    if (!loading && sessionUser != null && !checkedOut && !checkingOut) {
      unawaited(pollDevice(announce: deviceMonitor.lastAttempt != null));
    }
    if (started &&
        !complete &&
        !awaitingSave &&
        !saving &&
        scheduleAnchor != null &&
        !DateTime.now()
            .isBefore(scheduleAnchor!.add(WorkSchedule.workDuration))) {
      autoFinish();
      return;
    }
    if (started &&
        promptPending &&
        !complete &&
        !awaitingSave &&
        !saving &&
        restUntil == null &&
        (stepSchedule == null || !DateTime.now().isBefore(stepSchedule!))) {
      promptPending = false;
      stepStartedAt = DateTime.now();
      readPrompt();
    }
    if (!started &&
        !complete &&
        !loading &&
        error == null &&
        workStatus == null &&
        work != null &&
        work!.steps.isNotEmpty &&
        plannedStart != null &&
        !DateTime.now().isBefore(plannedStart!) &&
        DateTime.now().isBefore(plannedStart!.add(WorkSchedule.workDuration))) {
      start();
    }
    if (started &&
        !complete &&
        !awaitingSave &&
        !saving &&
        restUntil == null &&
        !enteringRest &&
        scheduleAnchor != null) {
      final window = WorkSchedule.restAt(scheduleAnchor!, DateTime.now(),
          work!.workMinutes ?? 0, work!.restMinutes ?? 0);
      if (window != null) {
        enteringRest = true;
        beginScheduledRest(window);
      }
    }
    if (restUntil != null && !DateTime.now().isBefore(restUntil!)) endRest();
    if (pendingVideoResult == true &&
        foreground &&
        !mediaBlocked &&
        started &&
        !saving &&
        !enteringRest &&
        !complete &&
        !awaitingSave &&
        restUntil == null &&
        !promptPending &&
        remainingSeconds <= 0) {
      final result = pendingVideoResult!;
      pendingVideoResult = null;
      unawaited(
          answer(result, outcome: result ? 'video_completed' : 'video_error'));
    }
    if (started &&
        !complete &&
        !saving &&
        (lastCheckpoint == null ||
            DateTime.now().difference(lastCheckpoint!).inSeconds >= 10)) {
      unawaited(checkpoint());
    }
    if (mounted) {
      updateWorkCheckNotice();
      // Rebuild each second only while a countdown is on screen, plus once
      // when it ends so the next state is shown immediately.
      final counting = _showsCountdown;
      if (counting || _wasCountingDown) setState(() {});
      _wasCountingDown = counting;
    }
  }

  bool _wasCountingDown = false;

  bool get _showsCountdown {
    final now = DateTime.now();
    if (loading || complete || workStatus != null) return false;
    if (!started) {
      return plannedStart != null && now.isBefore(plannedStart!);
    }
    if (restUntil != null) return true;
    final stepAt = stepSchedule;
    if (stepAt != null && now.isBefore(stepAt)) return true;
    return pendingVideoResult == true;
  }

  void start() {
    if (adminSyncBlocksSession) return;
    if (workStatus != null || work == null || work!.steps.isEmpty) return;
    if (plannedStart != null &&
        !DateTime.now()
            .isBefore(plannedStart!.add(WorkSchedule.workDuration))) {
      notice('예정된 작업 시간이 끝났습니다.');
      return;
    }
    setState(() {
      started = true;
      startedAt = DateTime.now();
      stepStartedAt = startedAt;
      scheduleAnchor = WorkSchedule.timeOnDay(
              work!.steps.first.startTime ?? work!.startTime, startedAt!) ??
          startedAt;
    });
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    unawaited(checkpoint());
    readPrompt();
  }

  String clock(int seconds) {
    final n = seconds < 0 ? 0 : seconds;
    return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  Future<void> autoFinish() async {
    if (saving || awaitingSave || complete) return;
    setState(() {
      saving = true;
      awaitingSave = true;
      automaticEnd = true;
    });
    try {
      await stopAudio();
    } catch (_) {}
    if (!mounted) return;
    if (restUntil != null) endRest();
    final end = scheduleAnchor!.add(WorkSchedule.workDuration);
    for (final item in work!.steps) {
      if (answers.any((a) => a['step_id'] == item.id)) continue;
      final planned =
          WorkSchedule.timeOnDay(item.startTime, startedAt!) ?? startedAt!;
      final start = planned.isAfter(end) ? end : planned;
      answers.add({
        'step_id': item.id,
        'display_order': item.order,
        'step_name': item.name,
        'answer': 'auto_completed',
        'answer_label': '자동 종료',
        'work_seconds': item.workSeconds,
        'started_at': start.toUtc().toIso8601String(),
        'ended_at': end.toUtc().toIso8601String()
      });
    }
    await finish();
  }

  Future<void> answer(bool yes, {String? outcome, String? recognized}) async {
    if (!foreground ||
        saving ||
        complete ||
        awaitingSave ||
        restUntil != null ||
        enteringRest ||
        promptPending) {
      return;
    }
    final remaining = remainingSeconds;
    if (remaining > 0) {
      notice('작업 시간이 ${clock(remaining)} 남았습니다.');
      return;
    }
    setState(() => saving = true);
    try {
      await stopAudio();
      if (!mounted) return;
      answers.add({
        'step_id': step.id,
        'step_name': step.name,
        'question': prompt,
        'recognized_text': recognized,
        'answer': outcome ?? (yes ? 'yes' : 'no'),
        'display_order': step.order,
        'work_seconds': step.workSeconds,
        'video_path': step.videoPath,
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'answer_label': yes ? '예' : '아니요',
        'answered_at': DateTime.now().toUtc().toIso8601String(),
        'started_at': stepStartedAt?.toUtc().toIso8601String()
      });
      if (questionIndex + 1 < step.questions.length) {
        setState(() {
          questionIndex++;
          pendingVideoResult = null;
        });
      } else if (index + 1 < work!.steps.length) {
        setState(() {
          pendingVideoResult = null;
          stepRestSeconds = 0;
          index++;
          questionIndex = 0;
          stepStartedAt = DateTime.now();
        });
      } else {
        setState(() => awaitingSave = true);
        await finish();
        return;
      }
      await checkpoint();
      await readPrompt();
    } catch (_) {
      notice('답변 처리를 완료하지 못했습니다. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> finish() async {
    if (submitting || complete || pendingRecord?['server_submitted'] == true) {
      return;
    }
    submitting = true;
    setState(() => saving = true);
    updateWorkCheckNotice();
    try {
      await Future.wait(_manualDeviceReads.toList());
      await deviceCheckJournal.flush();
      if (!mounted) return;
      final id = await api.tokens.userId();
      if (id == null) throw ApiFailure('다시 로그인해 주세요.');
      final now = automaticEnd
          ? scheduleAnchor!.add(WorkSchedule.workDuration)
          : DateTime.now();
      if (pendingRecord == null) {
        final payload = WorkResultPayload(
            work: work!,
            userId: id,
            start: startedAt!,
            end: now,
            restSeconds: restSeconds,
            answers: answers,
            deviceChecks: deviceChecks);
        pendingRecord = {
          'record_id': payload.request['packetid'],
          'assignment_signature': drafts.signature(work!),
          'work_id': work!.id,
          'work_name': work!.name,
          'started_at': startedAt!.toUtc().toIso8601String(),
          'ended_at': now.toUtc().toIso8601String(),
          'answers': List.of(answers),
          'request': payload.request,
          'server_submitted': false
        };
      }
      attachServerHours(pendingRecord!);
      await checkpoint();
      final outcome =
          await ResultSubmissionService(api, logs).send(id, pendingRecord!);
      pendingRecord!['server_submitted'] = true;
      pendingRecord!['result_id'] = outcome.resultId;
      if (!outcome.persistedLocally) {
        notice('서버에 저장됐지만 기기 내 기록 갱신에 실패했습니다.');
      }
      if (!mounted) return;
      setState(() {
        complete = true;
        awaitingSave = false;
      });
      unawaited(recoverStoredWorkHours());
      try {
        await drafts.clear(id);
      } catch (_) {}
    } catch (e) {
      notice(
          e is ApiFailure ? e.message : '결과 저장에 실패했습니다. 기록에서 다시 전송할 수 있습니다.');
    } finally {
      submitting = false;
      if (mounted) setState(() => saving = false);
      updateWorkCheckNotice();
    }
  }

  Future<void> beginScheduledRest(RestWindow window) async {
    try {
      await stopAudio();
      if (!mounted || !DateTime.now().isBefore(window.end)) return;
      setState(() {
        restStartedAt = DateTime.now();
        restUntil = window.end;
      });
    } finally {
      enteringRest = false;
    }
  }

  void endRest() {
    final began = restStartedAt;
    final until = restUntil;
    if (began == null || until == null) return;
    final now = DateTime.now();
    final cappedEnd = now.isAfter(until) ? until : now;
    final end = cappedEnd.isBefore(began) ? began : cappedEnd;
    final seconds = clampRestSeconds(began, until, now);
    restSeconds += seconds;
    answers.add({
      'step_id': 0,
      'step_name': '휴식',
      'answer': 'rest',
      'answer_label': '휴식',
      'started_at': began.toUtc().toIso8601String(),
      'ended_at': end.toUtc().toIso8601String(),
      'work_seconds': seconds
    });
    stepRestSeconds += seconds;
    setState(() {
      restStartedAt = null;
      restUntil = null;
    });
  }

  DateTime? get reentryStart {
    final raw = workStatus?.response['work'];
    if (raw is! Map) return null;
    return WorkSchedule.timeOnDay(
        raw['auto_start_time']?.toString(), DateTime.now());
  }

  DateTime? get reentryEnd {
    final raw = workStatus?.response['work'];
    if (raw is! Map) return null;
    // Only display a time actually supplied by the server. Missing schedule
    // information must never silently turn into the screenshot's 09:00/12:00.
    return WorkSchedule.timeOnDay(raw['end_time']?.toString(), DateTime.now());
  }

  bool get questionVisible =>
      work != null &&
      started &&
      !complete &&
      !awaitingSave &&
      restUntil == null &&
      (stepSchedule == null || !DateTime.now().isBefore(stepSchedule!));

  Future<void> copyCompletedSummary() async {
    final record = pendingRecord;
    if (record == null) return;
    await Clipboard.setData(
        ClipboardData(text: ResultLogScreen.formatRecordSummary(record)));
    notice('오늘의 근무 요약을 클립보드에 복사했습니다.');
  }

  Widget content() {
    if (loading) {
      if (AppStyle.isBeta(context)) {
        return const LoadingSkeleton(
            label: '오늘의 근무 정보를 확인하고 있어요.', layout: SkeletonLayout.work);
      }
      return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppActivityIndicator(),
        SizedBox(height: 20),
        Text('오늘의 근무 정보를 확인하고 있어요.', textAlign: TextAlign.center),
      ]));
    }
    if (error != null) {
      return WorkMessage(title: '근무 정보를 확인해 주세요', children: [
        Text(error!, textAlign: TextAlign.center),
        const SizedBox(height: 20),
        AppButton.filledIcon(
            onPressed: load,
            icon: const AppSymbol(Icons.refresh),
            label: const Text('다시 시도')),
      ]);
    }
    if (complete || workStatus != null) {
      final hours = WorkHours.forDisplay(pendingRecord ?? {});
      return CompletionPanel(
        name: displayName,
        scheduled: !complete,
        serverHours: complete,
        recordedHours: hours.recorded,
        configuredHours: hours.configured,
        hoursMessage: hoursLookupMessage,
        onRefreshHours: loading || checkedOut ? null : load,
        start: complete ? hours.start : reentryStart,
        end: complete ? hours.end : reentryEnd,
        activityStart: complete ? startedAt : null,
        activityEnd: complete
            ? DateTime.tryParse('${pendingRecord?['ended_at'] ?? ''}')
            : null,
        onDevice: checkedOut || checkingOut ? null : showDevice,
        onCommunity: checkingOut ? null : showCommunity,
        onWeather: showWeather,
        onSettings: showSettings,
        onCopySummary:
            complete && pendingRecord != null ? copyCompletedSummary : null,
        onHistory: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
                builder: (_) => ResultLogScreen(
                    readOnlyRecords: checkedOut ? completedHistory : null))),
        onCheckout: saving || checkingOut || checkedOut ? null : checkout,
        checkoutLabel: checkingOut
            ? '퇴근 처리 중…'
            : checkedOut
                ? (checkoutConfirmed ? '퇴근 완료' : '퇴근 완료 · 서버 확인 필요')
                : '퇴근하기',
      );
    }
    final info = work!;
    if (!started) {
      final waiting =
          plannedStart != null && DateTime.now().isBefore(plannedStart!);
      final waitText = waiting
          ? '작업 시작까지 ${clock(plannedStart!.difference(DateTime.now()).inSeconds)}'
          : null;
      if (AppStyle.isBeta(context)) {
        return WorkHomePanel(
            info: info,
            name: displayName,
            onStart: waiting ? null : start,
            waitText: waitText,
            onCollector: showDeviceHistory,
            onCommunity: showCommunity,
            onHistory: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => ResultLogScreen())));
      }
      return WorkMessage(title: '안녕하세요!', children: [
        Text(info.name,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF5A83A7), fontSize: 24)),
        const SizedBox(height: 16),
        if (info.startTime != null)
          Text('시작: ${info.startTime}', textAlign: TextAlign.center),
        if (info.endTime != null)
          Text('종료: ${info.endTime}', textAlign: TextAlign.center),
        if (info.workMinutes != null)
          Text('기준 작업 시간: ${info.workMinutes}분', textAlign: TextAlign.center),
        if (info.restMinutes != null)
          Text('기준 휴식 시간: ${info.restMinutes}분', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        if (info.steps.isEmpty)
          const Text('진행할 작업 단계가 없습니다.', textAlign: TextAlign.center)
        else
          AppButton.filled(
              onPressed: waiting ? null : start, child: const Text('작업 시작')),
        if (waitText != null) Text(waitText, textAlign: TextAlign.center),
      ]);
    }
    if (awaitingSave) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const AppSymbol(Icons.cloud_upload_outlined, size: 64),
                const SizedBox(height: 16),
                const Text('작업이 끝났습니다. 서버 저장을 확인해 주세요.'),
                const SizedBox(height: 12),
                const Text(
                    '응답을 받지 못했다면 이미 저장됐을 수 있습니다. 서버 기록 확인 후 다시 전송하세요.'),
                const SizedBox(height: 16),
                AppButton.filled(
                    onPressed: saving ? null : finish,
                    child: Text(saving ? '저장 확인 중…' : '결과 저장 다시 시도')),
              ])));
    }
    if (restUntil != null) {
      return WorkMessage(title: '휴식 중', children: [
        const Text('편하게 쉬고 오세요!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF5A83A7), fontSize: 24)),
        const SizedBox(height: 16),
        Text(clock(restUntil!.difference(DateTime.now()).inSeconds),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displayMedium),
      ]);
    }
    final stepAt = stepSchedule;
    if (stepAt != null && DateTime.now().isBefore(stepAt)) {
      return WorkMessage(title: '${step.name} 시작 대기', children: [
        Text(clock(stepAt.difference(DateTime.now()).inSeconds),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displayMedium)
      ]);
    }
    if (questionVisible) {
      final total = info.steps.fold<int>(
          0,
          (sum, item) =>
              sum + (item.questions.isEmpty ? 1 : item.questions.length));
      final current = info.steps.take(index).fold<int>(
              0,
              (sum, item) =>
                  sum + (item.questions.isEmpty ? 1 : item.questions.length)) +
          questionIndex +
          1;
      return QuestionPanel(
          prompt: prompt,
          stepName: step.name,
          current: current,
          total: total,
          speaking: speaking,
          listening: listening,
          media: step.videoPath != null && step.videoPath!.isNotEmpty
              ? WorkVideo(
                  key: ValueKey('${step.id}-$index-$questionIndex'),
                  source: step.videoPath!,
                  onFinished: videoFinished,
                  paused: mediaBlocked || speaking || listening,
                  onRetry: () => setState(() => pendingVideoResult = null))
              : null,
          mediaStatus: pendingVideoResult == false
              ? '영상 재생을 다시 시도해 주세요.'
              : pendingVideoResult == true
                  ? '시청 완료 · 다음 단계까지 ${clock(remainingSeconds)}'
                  : '영상을 시청해 주세요.',
          speechUnavailable: speechUnavailable,
          onReplay: () => readPrompt(manual: true),
          onSpeech: toggleSpeech,
          onYes: saving ? null : () => answer(true),
          onNo: saving ? null : () => answer(false),
          onSettings: showSettings,
          onDevice: showDevice);
    }
    return const Center(child: Text('작업 상태를 확인하고 있습니다.'));
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !started || complete,
      child: Scaffold(
          backgroundColor: (AppStyle.isBeta(context)
              ? Colors.transparent
              : const Color(0xFFF2F2F2)),
          appBar: questionVisible || complete || workStatus != null
              ? null
              : AppNavigationBar(
                  backgroundColor: (AppStyle.isBeta(context)
                      ? Colors.transparent
                      : const Color(0xFFF2F2F2)),
                  automaticallyImplyLeading: false,
                  title: const Text('수호천사'),
                  actions: [
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '커뮤니티',
                            onPressed:
                                saving || awaitingSave ? null : showCommunity,
                            icon: const AppIcon(AppIconKind.community)),
                      if (PasskeyService().enrolled)
                        IconButton(
                            tooltip: '앱 잠그기',
                            onPressed: saving ? null : lockApp,
                            icon: const AppSymbol(Icons.lock_outline)),
                      IconButton(
                          tooltip: '패스키 로그인 설정',
                          onPressed: saving || awaitingSave
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                      builder: (_) => const PasskeyScreen())),
                          icon: const AppIcon(AppIconKind.passkey)),
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '기기 상태',
                            onPressed:
                                saving || awaitingSave ? null : showDevice,
                            icon: const AppSymbol(Icons.devices)),
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '작업 기록',
                            onPressed: saving || awaitingSave
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const ResultLogScreen())),
                            icon: const AppIcon(AppIconKind.history)),
                      IconButton(
                          tooltip: '로그아웃',
                          onPressed: saving ? null : logout,
                          icon: const AppSymbol(Icons.logout))
                    ]),
          bottomNavigationBar: AppStyle.isBeta(context) &&
                  !questionVisible &&
                  !complete &&
                  workStatus == null
              ? GlassActionBar(actions: [
                  (
                    label: '기기 상태',
                    icon: AppIconKind.collector,
                    onPressed:
                        saving || awaitingSave || loading ? null : showDevice
                  ),
                  (
                    label: '커뮤니티',
                    icon: AppIconKind.community,
                    onPressed:
                        saving || awaitingSave || loading ? null : showCommunity
                  ),
                  (
                    label: '작업 기록',
                    icon: AppIconKind.history,
                    onPressed: saving || awaitingSave || loading
                        ? null
                        : () => Navigator.push<void>(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const ResultLogScreen()))
                  ),
                ])
              : null,
          body: SafeArea(
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: content())))));
}
