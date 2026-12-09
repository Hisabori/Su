import 'package:url_launcher/url_launcher.dart';
import '../widgets/ios_controls.dart';
import 'diagnostic_log_screen.dart';
import 'package:flutter/cupertino.dart'
    show
        showCupertinoDialog,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        CupertinoPageRoute;
import '../widgets/weather_card.dart';
import '../widgets/glass_notice_dialog.dart';
import '../services/device_check_journal.dart';
import '../services/weather_service.dart';
import '../services/server_work_hours_service.dart';
import '../services/kiosk_result_sync.dart';
import '../services/kiosk_sync_scope.dart';
import '../widgets/glass_action_bar.dart';
import '../widgets/app_switch_tile.dart';
import '../services/update_checkpoint.dart';
import '../services/app_shortcut.dart';
import '../widgets/app_activity_indicator.dart';
import '../models/work_hours.dart';
import '../services/diagnostic_log.dart';
import '../services/access_service.dart';
import '../services/device_cloud_service.dart';
import '../widgets/loading_skeleton.dart';
import '../theme/appearance_mode_picker.dart';
import '../widgets/work_home_panel.dart';
import '../widgets/app_icon.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_style.dart';
import '../theme/appearance_scope.dart';
import '../models/work_info.dart';
import '../models/work_result.dart';
import '../models/work_schedule.dart';
import '../services/api_service.dart';
import '../services/token_storage_service.dart';
import '../services/tts_service.dart';
import '../services/speech_service.dart';
import '../services/work_log_service.dart';
import '../services/work_draft_service.dart';
import '../services/result_submission_service.dart';
import '../widgets/work_video.dart';
import '../widgets/work_message.dart';
import '../widgets/question_panel.dart';
import '../widgets/kiosk_status_dialog.dart';
import '../widgets/completion_panel.dart';
import 'result_log_screen.dart';
import 'community_screen.dart';
import 'device_history_screen.dart';
import '../utils/kiosk_values.dart';
import '../services/device_history_service.dart';
import 'passkey_screen.dart';
import '../services/passkey_service.dart';
import '../services/app_preferences.dart';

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    registerUpdateCheckpoint(() async {
      while (mounted && (saving || checkingOut)) {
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

  Future<void> recordAccess({bool newEvent = false}) async {
    if (accessRecording) return;
    if (newEvent) access.startEvent();
    if (mounted) setState(() => accessRecording = true);
    String? failure;
    for (var attempt = 0; attempt < 3 && mounted; attempt++) {
      try {
        await access.recordOpen();
        DiagnosticLog.record('access', 'access_recorded');
        if (mounted) {
          setState(() {
            accessRecorded = true;
            accessError = null;
            accessRecording = false;
          });
        }
        return;
      } catch (e) {
        failure = e is ApiFailure ? e.message : '접속 기록 연결을 확인해 주세요. [ACC-203]';
        if (attempt < 2) {
          DiagnosticLog.record('access', 'access_retry');
          await Future<void>.delayed(Duration(seconds: attempt + 1));
        }
      }
    }
    DiagnosticLog.record('access', 'save_failed');
    if (mounted) {
      setState(() {
        accessRecorded = false;
        accessError = failure;
        accessRecording = false;
      });
      AppNotice.of(context).showSnackBar(SnackBar(
          content: Text(failure ?? '접속 기록 저장을 확인하지 못했습니다. [ACC-202]')));
    }
  }

  bool pwaAdmin = false;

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
      if (!accessStarted) {
        accessStarted = true;
        unawaited(recordAccess());
      }
      final profile = await api.tokens.device();
      pwaAdmin = profile['pwa_admin'] == true;
      displayName =
          profile['name'] is String ? profile['name'] as String : null;
      final data = await api.getWorkInfo();
      if (mounted) {
        setState(() {
          work = data;
          work!.steps.sort((a, b) => a.order.compareTo(b.order));
          plannedStart = WorkSchedule.timeOnDay(
              work!.steps.isNotEmpty
                  ? work!.steps.first.startTime ?? work!.startTime
                  : work!.startTime,
              DateTime.now());
        });
        if (!await restoreCompletion()) await restoreDraft();
      }
    } on WorkStatusResponse catch (status) {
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
        timer = Timer.periodic(Duration(seconds: 1), (_) => tick());
      }
    }
  }

  Future<void> openShortcut() async {
    if (!mounted || checkedOut || sessionUser == null) return;
    final target = AppShortcut.take();
    if (target == null) return;
    try {
      switch (target) {
        case 'collector':
          await showDeviceHistory();
        case 'community':
          await showCommunity();
        case 'history':
          await Navigator.push<void>(context,
              MaterialPageRoute<void>(builder: (_) => ResultLogScreen()));
      }
    } catch (_) {
      if (mounted) notice('바로가기를 열지 못했습니다. 홈 화면에서 다시 선택해 주세요.');
    }
  }

  Future<void> checkpoint() async {
    if (work == null || !started || complete || sessionUser == null) return;
    lastCheckpoint = DateTime.now();
    try {
      await drafts.save(sessionUser!, work!, {
        'index': index,
        'question_index': questionIndex,
        'started_at': startedAt!.toUtc().toIso8601String(),
        'step_started_at': stepStartedAt!.toUtc().toIso8601String(),
        'schedule_anchor': scheduleAnchor!.toUtc().toIso8601String(),
        'rest_started_at': restStartedAt?.toUtc().toIso8601String(),
        'rest_until': restUntil?.toUtc().toIso8601String(),
        'rest_seconds': restSeconds,
        'step_rest_seconds': stepRestSeconds,
        'answers': answers,
        'device_checks': deviceChecks,
        'device_check_keys': deviceCheckKeys,
        'pending_record': pendingRecord,
        'awaiting_save': awaitingSave,
        'prompt_pending': promptPending,
        'automatic_end': automaticEnd,
        'video_result': pendingVideoResult,
      });
      draftWarning = false;
    } catch (_) {
      if (!draftWarning) notice('기기 내 자동 저장에 실패했습니다. 창을 닫기 전에 작업을 완료해 주세요.');
      draftWarning = true;
    }
    updateWorkCheckNotice();
  }

  void attachServerHours(Map<String, dynamic> record) {
    if (work == null || WorkHours.fromRecord(record).isComplete) return;
    final day = DateTime.tryParse('${record['started_at'] ?? ''}')?.toLocal() ??
        startedAt ??
        DateTime.now();
    record.addAll(WorkHours.fromRecord(record)
        .fillMissing(WorkHours.forWork(work!, day))
        .snapshot);
  }

  Future<void> recoverStoredWorkHours() async {
    final record = pendingRecord, userId = sessionUser;
    if (hoursLookupBusy ||
        record == null ||
        userId == null ||
        !complete ||
        checkedOut ||
        WorkHours.forDisplay(record).isComplete ||
        ServerWorkHoursService.context(record, userId) == null) {
      return;
    }
    hoursLookupBusy = true;
    try {
      final data = await ServerWorkHoursService(api).fetchFor(record, userId);
      if (!mounted ||
          sessionUser != userId ||
          !identical(pendingRecord, record) ||
          await api.tokens.userId() != userId) {
        return;
      }
      setState(() {
        hoursLookupMessage = data == null
            ? '서버에 예정 근무시간이 없고, 이 결과와 일치하는 저장 시간을 찾지 못했습니다.'
            : null;
        if (data != null) record['server_recorded_hours'] = data;
      });
      if (data != null) {
        try {
          await logs.save(userId, record);
        } catch (_) {
          if (mounted) notice('근무시간은 확인했지만 기기 내 저장에 실패했습니다.');
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => hoursLookupMessage =
            '예정 근무시간이 설정되지 않았습니다. 서버 저장 시간도 조회하지 못해 다시 확인이 필요합니다.');
      }
    } finally {
      hoursLookupBusy = false;
    }
  }

  Future<bool> restoreCompletion() async {
    if (sessionUser == null) return false;
    try {
      final record = await logs.completedAssignment(
          sessionUser!, drafts.signature(work!), DateTime.now());
      if (record == null || !mounted) return false;
      if (!WorkHours.fromRecord(record).isComplete) {
        attachServerHours(record);
        try {
          await logs.save(sessionUser!, record);
        } catch (_) {
          DiagnosticLog.record('work_history', 'save_failed');
        }
      }
      setState(() {
        pendingRecord = record;
        startedAt = DateTime.parse(record['started_at'] as String).toLocal();
        complete = true;
        started = false;
        awaitingSave = false;
      });
      return true;
    } catch (_) {
      throw ApiFailure('완료 기록을 확인하지 못했습니다. 기기 저장 공간을 확인한 뒤 다시 시도해 주세요.');
    }
  }

  Future<void> restoreDraft() async {
    if (sessionUser == null || work!.steps.isEmpty) return;
    Map<String, dynamic>? state;
    try {
      state = await drafts.load(sessionUser!, work!);
    } catch (_) {
      notice('이전 작업의 자동 저장을 확인하지 못했습니다.');
      return;
    }
    if (state == null || !mounted) return;
    final restored = state;
    setState(() {
      index = restored['index'] as int;
      questionIndex = restored['question_index'] as int;
      startedAt = DateTime.parse(restored['started_at'] as String).toLocal();
      stepStartedAt =
          DateTime.parse(restored['step_started_at'] as String).toLocal();
      scheduleAnchor =
          DateTime.parse(restored['schedule_anchor'] as String).toLocal();
      restStartedAt =
          DateTime.tryParse(restored['rest_started_at']?.toString() ?? '')
              ?.toLocal();
      restUntil = DateTime.tryParse(restored['rest_until']?.toString() ?? '')
          ?.toLocal();
      restSeconds = restored['rest_seconds'] as int;
      stepRestSeconds = restored['step_rest_seconds'] as int;
      answers
          .addAll((restored['answers'] as List).cast<Map<String, dynamic>>());
      deviceChecks.addAll(
          (restored['device_checks'] as List).cast<Map<String, dynamic>>());
      deviceCheckKeys.addAll(
          (restored['device_check_keys'] as List? ?? []).whereType<String>());
      pendingRecord = restored['pending_record'] as Map<String, dynamic>?;
      awaitingSave = restored['awaiting_save'] == true || pendingRecord != null;
      promptPending = restored['prompt_pending'] == true;
      automaticEnd = restored['automatic_end'] == true;
      pendingVideoResult = restored['video_result'] is bool
          ? restored['video_result'] as bool
          : null;
      started = true;
    });
    notice(awaitingSave
        ? '저장 대기 중인 작업을 복구했습니다. 결과 저장을 확인해 주세요.'
        : '진행 중이던 작업을 복구했습니다.');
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
      setState(() {});
    }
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
    timer = Timer.periodic(Duration(seconds: 1), (_) => tick());
    unawaited(checkpoint());
    readPrompt();
  }

  String clock(int seconds) {
    final n = seconds < 0 ? 0 : seconds;
    return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  Future<void> readPrompt({bool manual = false}) async {
    if (stepSchedule != null && DateTime.now().isBefore(stepSchedule!)) {
      promptPending = true;
      return;
    }
    if (!speechEnabled && !manual) return;
    final request = ++promptReadGeneration;
    speechRequestGeneration++;
    final text = prompt;
    try {
      await speech.stop();
      if (!mounted ||
          request != promptReadGeneration ||
          !started ||
          complete ||
          awaitingSave) {
        return;
      }
      setState(() => listening = false);
      await tts.speak(text);
    } catch (e) {
      if (request == promptReadGeneration) {
        notice(e is TtsFailure ? e.message : '읽어주기를 시작하지 못했습니다.');
      }
    }
  }

  Future<DeviceReading?> fetchDeviceReading() async {
    final userId = await api.tokens.userId();
    if (userId == null || checkedOut) return null;
    final device = await api.tokens.device();
    final partner = (device['company_device_name'] ?? '').toString().trim();
    final kiosk = (device['kiosk_id'] ?? '').toString().trim();
    if (partner.isEmpty || kiosk.isEmpty) {
      DiagnosticLog.record('device_query', 'assignment_missing');
      throw ApiFailure(missingKioskAssignmentMessage);
    }
    final at = DateTime.now();
    try {
      DiagnosticLog.record('device_query', 'query_started');
      final response = await api.kioskInfo(partner, kioskId: kiosk);
      final values = response['kiosks'];
      if (values is! List) throw ApiFailure('수거기 현황을 불러오지 못했습니다.');
      final matches = values
          .whereType<Map>()
          .where((r) => kioskIdentity(r) == kiosk)
          .toList();
      if (matches.isEmpty) throw ApiFailure('배정된 수거기를 찾을 수 없습니다.');
      final data = matches.first;
      final raw = data['isAvailable'];
      DiagnosticLog.record(
          'device_query',
          kioskHasUsableCapacity(data) &&
                  (raw == true || raw == false || raw == 0 || raw == 1)
              ? 'query_ok'
              : 'response_invalid');
      return DeviceReading(
          assignedWorkIds: KioskSyncScope.assignedWorkIds(data, userId),
          userId: userId,
          partner: partner,
          kiosk: kiosk,
          name: '${data['name'] ?? partner}',
          at: at,
          current: kioskNumber(data['currentCapacity']),
          capacity: kioskNumber(data['maxCapacity']),
          available: raw == true || raw == 1
              ? true
              : raw == false || raw == 0
                  ? false
                  : null);
    } catch (e) {
      DiagnosticLog.record(
          'device_query',
          e is ApiFailure && [401, 403].contains(e.code)
              ? 'auth_failed'
              : 'query_failed');
      return DeviceReading(
          userId: userId,
          partner: partner,
          kiosk: kiosk,
          name: partner,
          at: at,
          error: e is ApiFailure ? e.message : '수거기 상태를 확인하지 못했습니다.');
    }
  }

  Future<void> pollDevice({bool force = false, bool announce = true}) async {
    if (!mounted || checkedOut || checkingOut) return;
    try {
      final reading =
          await deviceMonitor.poll(force: force, foreground: foreground);
      if (!mounted || checkedOut || reading == null || !announce) return;
      notice(reading.error != null
          ? '페트병 수거기 상태를 확인하지 못했습니다.'
          : '${reading.name} 적재율 ${reading.percentLabel}${reading.available == false ? ' · 사용 불가' : ''}');
      if (deviceMonitor.storageFailed) notice('수거기 조회 결과를 기기에 저장하지 못했습니다.');
    } catch (_) {
      if (mounted && announce && !checkedOut) notice('수거기 상태를 확인하지 못했습니다.');
    }
  }

  bool get canRecordDeviceCheck =>
      mounted &&
      started &&
      !complete &&
      !awaitingSave &&
      !submitting &&
      !checkedOut &&
      !checkingOut &&
      pendingRecord == null &&
      sessionUser != null;

  void updateWorkCheckNotice() {
    if (!mounted) return;
    if (KioskSyncScope.allows(sessionUser) && adminCheckNotice != null) {
      workCheckNotice.value = adminCheckNotice!;
      return;
    }
    if (checkedOut || complete) {
      workCheckNotice.value = '근무가 끝난 뒤의 조회입니다. 기존 근무 결과에 점검을 추가하지 않습니다.';
    } else if (!started) {
      workCheckNotice.value =
          '작업 시작 전 조회입니다. 그래프에는 표시되지만 근무 결과 점검에는 추가되지 않습니다.';
    } else if (draftWarning || deviceCheckJournal.persistenceFailed) {
      workCheckNotice.value =
          '점검 ${deviceChecks.length}건을 현재 창에 보관 중입니다. 기기 저장에 실패해 새로고침하면 잃을 수 있습니다.';
    } else if (awaitingSave || submitting || pendingRecord != null) {
      workCheckNotice.value =
          '점검 ${deviceChecks.length}건의 근무 결과 저장을 확인 중입니다. 지금 조회로 기존 결과를 다시 전송하지 않습니다.';
    } else {
      workCheckNotice.value =
          '근무 결과에 포함할 점검 ${deviceChecks.length}건 · 근무 종료 시 함께 전송합니다.${manualCheckIssue == null ? '' : '\n$manualCheckIssue'}';
    }
  }

  Future<void> recordDeviceCheck(DeviceReading reading) async {
    if (!canRecordDeviceCheck) return;
    await deviceCheckJournal.record(reading, userId: sessionUser!);
    if (deviceCheckJournal.persistenceFailed) {
      notice('점검 기록은 보관 중입니다. 기기 내 저장을 다시 시도해 주세요.');
    }
    updateWorkCheckNotice();
  }

  bool collectorNoticeOpen = false;
  bool allowManualCollectorQuery() {
    if (complete || workStatus != null) return true;
    if (mounted && !collectorNoticeOpen) {
      collectorNoticeOpen = true;
      unawaited(showDialog<void>(
              context: context,
              barrierColor: Colors.black.withValues(alpha: .24),
              builder: (_) => const GlassNoticeDialog(
                  message: '먼저 체크리스트 질문에 모두 답변해 주세요. 완료 후 수거기를 조회할 수 있어요.'))
          .whenComplete(() => collectorNoticeOpen = false));
    }
    return false;
  }

  Future<DeviceReading?> fetchManualDeviceReading(
      {Future<void> Function()? beforeRead}) {
    if (!allowManualCollectorQuery()) return Future.value(null);
    final recordForWork = canRecordDeviceCheck;
    adminCheckNotice = null;
    final user = sessionUser;
    late final Future<DeviceReading?> request;
    // Register the user's intent before audio/storage preparation can yield to finish.
    request = Future<void>.value().then((_) async {
      try {
        await beforeRead?.call();
        final reading = await fetchDeviceReading();
        // Finish drains reads that began during work before freezing its payload.
        if (recordForWork &&
            reading != null &&
            mounted &&
            !complete &&
            !checkedOut &&
            pendingRecord == null &&
            sessionUser == user) {
          final outcome =
              await deviceCheckJournal.record(reading, userId: user!);
          manualCheckIssue = outcome == DeviceCheckOutcome.rejected
              ? '이번 조회는 상태·용량·배정 정보를 확인하지 못해 근무 점검에 추가되지 않았습니다.'
              : null;
          if (deviceCheckJournal.persistenceFailed) {
            notice('점검 기록은 보관 중입니다. 기기 내 저장을 다시 시도해 주세요.');
          }
        }
        final workActive = started && !complete ||
            awaitingSave ||
            submitting ||
            (pendingRecord != null &&
                pendingRecord!['server_submitted'] != true);
        if (reading != null &&
            sessionUser == user &&
            KioskSyncScope.allows(user) &&
            !recordForWork &&
            !workActive) {
          adminSyncing = true;
          try {
            adminCheckNotice =
                await kioskResultSync.sync(reading, workActive: false);
          } finally {
            adminSyncing = false;
          }
          if (mounted && adminCheckNotice != null) {
            notice(adminCheckNotice!);
          }
        }
        return reading;
      } catch (e) {
        notice(e is ApiFailure ? e.message : '기기 조회에 실패했습니다. 기존 점검 기록은 유지됩니다.');
        return null;
      } finally {
        _manualDeviceReads.remove(request);
        updateWorkCheckNotice();
      }
    });
    if (recordForWork) _manualDeviceReads.add(request);
    return request;
  }

  Future<void> showDeviceHistory({bool recordOnOpen = true}) async {
    if (!mounted || checkedOut || checkingOut) return;
    if (!allowManualCollectorQuery()) return;
    holdMedia();
    final reading =
        recordOnOpen ? fetchManualDeviceReading(beforeRead: stopAudio) : null;
    try {
      final user = await api.tokens.userId();
      final device = await api.tokens.device();
      final partner = (device['company_device_name'] ?? '').toString().trim();
      final kiosk = (device['kiosk_id'] ?? '').toString().trim();
      if (!mounted) return;
      if (user == null || partner.isEmpty || kiosk.isEmpty || checkedOut) {
        notice(missingKioskAssignmentMessage);
        return;
      }
      if (reading != null) {
        await reading;
      } else {
        await stopAudio();
      }
      if (!mounted) return;
      await pollDevice(announce: false);
      if (!mounted) return;
      updateWorkCheckNotice();
      await Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => DeviceHistoryScreen(
                  monitor: deviceMonitor,
                  userId: user,
                  partner: partner,
                  kiosk: kiosk,
                  workCheckNotice: workCheckNotice,
                  onRefresh: () async {
                    if (!allowManualCollectorQuery()) return;
                    await fetchManualDeviceReading();
                    await pollDevice(force: true);
                  })));
    } finally {
      if (mounted) releaseMedia();
    }
  }

  Future<void> showDevice() async {
    if (!mounted || checkedOut || checkingOut) return;
    if (!allowManualCollectorQuery()) return;
    holdMedia();
    try {
      final reading = await fetchManualDeviceReading(beforeRead: stopAudio);
      if (!mounted || reading == null) return;
      if (reading.error != null) throw ApiFailure(reading.error!);
      if (AppStyle.isBeta(context)) {
        await showDeviceHistory(recordOnOpen: false);
        return;
      }
      final current = reading.current, max = reading.capacity;
      final status = reading.available == null
          ? '상태 미확인'
          : reading.available == false
              ? '사용 불가'
              : reading.percent == null
                  ? '상태 미확인'
                  : current! >= max!
                      ? '가득참'
                      : current == 0
                          ? '비어있음'
                          : '사용중';
      await showDialog<void>(
          context: context,
          builder: (context) => KioskStatusDialog(
              name: reading.name,
              status: status,
              current: current,
              capacity: max,
              onHistory: () {
                Navigator.pop(context);
                showDeviceHistory(recordOnOpen: false);
              }));
    } catch (e) {
      notice(e is ApiFailure ? e.message : '기기 현황을 불러오지 못했습니다.');
    } finally {
      if (mounted) releaseMedia();
    }
  }

  void notice(String message) {
    if (mounted) {
      AppNotice.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> stopAudio() async {
    speechRequestGeneration++;
    promptReadGeneration++;
    await Future.wait([
      (() async {
        try {
          await speech.stop().timeout(Duration(seconds: 3));
        } catch (_) {}
      })(),
      (() async {
        try {
          await tts.stop().timeout(Duration(seconds: 3));
        } catch (_) {}
      })(),
    ]);
    if (mounted) setState(() => listening = false);
  }

  Future<void> toggleSpeech() async {
    if (listening) {
      speechRequestGeneration++;
      await speech.stop();
      if (mounted) setState(() => listening = false);
      return;
    }
    final request = ++speechRequestGeneration;
    final question = prompt;
    var received = false;
    promptReadGeneration++;
    await tts.stop();
    if (!mounted || request != speechRequestGeneration) return;
    try {
      final ok = await speech.listen((text) {
        if (!mounted ||
            request != speechRequestGeneration ||
            question != prompt ||
            restUntil != null ||
            saving ||
            complete ||
            awaitingSave) {
          return;
        }
        received = true;
        final value = interpretSpokenAnswer(text);
        setState(() => listening = false);
        if (value != null) {
          speechRequestGeneration++;
          answer(value, recognized: text);
        } else {
          notice('예 또는 아니요로 다시 말씀하거나 버튼으로 답해 주세요.');
        }
      });
      if (!mounted || request != speechRequestGeneration || received) return;
      setState(() {
        listening = ok;
        speechUnavailable = !ok;
      });
      if (!ok && speech.lastError == null) {
        notice('마이크 권한과 음성 인식 지원 여부를 확인해 주세요.');
      }
    } catch (_) {
      if (!mounted || request != speechRequestGeneration) return;
      setState(() {
        listening = false;
        speechUnavailable = true;
      });
      notice('음성 인식을 시작하지 못했습니다. 다시 누르거나 버튼으로 답해 주세요.');
    }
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

  void videoFinished(bool success) {
    if (!mounted || !started || complete || awaitingSave) return;
    pendingVideoResult = pendingVideoResult == true || success;
    unawaited(checkpoint());
    tick();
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
      final id = await TokenStorageService().userId();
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
    final end = now.isAfter(until) ? until : now;
    final seconds = end.difference(began).inSeconds;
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

  Future<void> lockApp() async {
    if (adminSyncBlocksSession) return;
    if (saving) return;
    await checkpoint();
    await stopAudio();
    if (!mounted) return;
    PasskeyService().lock();
    setState(() => started = false);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> checkout() async {
    if (adminSyncBlocksSession) return;
    if (checkingOut || checkedOut || (!complete && workStatus == null)) return;
    setState(() => checkingOut = true);
    try {
      try {
        completedHistory =
            sessionUser == null ? [] : await logs.load(sessionUser!);
      } catch (_) {
        completedHistory = pendingRecord == null ? [] : [pendingRecord!];
      }
      await stopAudio();
      try {
        await api.logout();
        checkoutConfirmed = true;
      } catch (_) {
        checkoutConfirmed = false;
        notice('기기에서 퇴근 처리했습니다. 서버 로그아웃은 확인하지 못했습니다.');
      }
      if (!mounted) return;
      setState(() {
        checkedOut = true;
        checkingOut = false;
        started = false;
      });
    } finally {
      if (mounted && checkingOut) setState(() => checkingOut = false);
    }
  }

  Future<void> logout() async {
    if (adminSyncBlocksSession) return;
    if (started && !complete) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AppAlertDialog(
                  title: Text('작업을 중단할까요?'),
                  content: Text(
                      '현재 진행 상태는 기기에 보관됩니다. 같은 계정으로 다시 로그인하면 이어서 진행할 수 있습니다.'),
                  actions: [
                    AppButton.plain(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text('계속하기')),
                    AppButton.plain(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text('로그아웃'))
                  ]));
      if (ok != true) return;
    }
    try {
      await checkpoint();
      await stopAudio();
      try {
        await api.logout();
      } catch (_) {
        notice('서버 로그아웃을 확인하지 못했지만 기기에서 로그아웃했습니다.');
      }
      if (mounted) {
        setState(() => started = false);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {
      notice('로그아웃에 실패했습니다.');
    }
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

  Widget content() {
    if (loading) {
      if (AppStyle.isBeta(context)) {
        return const LoadingSkeleton(
            label: '오늘의 근무 정보를 확인하고 있어요.', layout: SkeletonLayout.work);
      }
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppActivityIndicator(),
        SizedBox(height: 20),
        Text('오늘의 근무 정보를 확인하고 있어요.', textAlign: TextAlign.center),
      ]));
    }
    if (error != null) {
      return WorkMessage(title: '근무 정보를 확인해 주세요', children: [
        Text(error!, textAlign: TextAlign.center),
        SizedBox(height: 20),
        AppButton.filledIcon(
            onPressed: load,
            icon: AppSymbol(Icons.refresh),
            label: Text('다시 시도')),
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
      if (AppStyle.isBeta(context)) {
        final waiting =
            plannedStart != null && DateTime.now().isBefore(plannedStart!);
        return WorkHomePanel(
            info: info,
            name: displayName,
            onStart: waiting ? null : start,
            waitText: waiting
                ? '작업 시작까지 ${clock(plannedStart!.difference(DateTime.now()).inSeconds)}'
                : null,
            onCollector: showDeviceHistory,
            onCommunity: showCommunity,
            onHistory: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => ResultLogScreen())));
      }
      return WorkMessage(title: '안녕하세요!', children: [
        Text(info.name,
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF5A83A7), fontSize: 24)),
        if (AppStyle.isBeta(context)) ...[
          SizedBox(height: 10),
          Text(
              displayName == null || displayName!.trim().isEmpty
                  ? '오늘도 차근차근 함께해요.'
                  : '${displayName!.trim()} 님, 오늘도 차근차근 함께해요.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppStyle.mutedOf(context), height: 1.6)),
        ],
        SizedBox(height: 16),
        if (info.startTime != null)
          Text('시작: ${info.startTime}', textAlign: TextAlign.center),
        if (info.endTime != null)
          Text('종료: ${info.endTime}', textAlign: TextAlign.center),
        if (info.workMinutes != null)
          Text('기준 작업 시간: ${info.workMinutes}분', textAlign: TextAlign.center),
        if (info.restMinutes != null)
          Text('기준 휴식 시간: ${info.restMinutes}분', textAlign: TextAlign.center),
        SizedBox(height: 24),
        if (info.steps.isEmpty)
          Text('진행할 작업 단계가 없습니다.', textAlign: TextAlign.center)
        else
          AppButton.filled(
              onPressed:
                  plannedStart != null && DateTime.now().isBefore(plannedStart!)
                      ? null
                      : start,
              child: Text('작업 시작')),
        if (AppStyle.isBeta(context) && info.steps.isNotEmpty) ...[
          SizedBox(height: 12),
          Text('버튼을 누르면 오늘의 안내가 시작돼요.\n질문은 음성으로 듣고 버튼으로 답할 수 있어요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: AppStyle.mutedOf(context), fontSize: 13, height: 1.7)),
        ],
        if (plannedStart != null && DateTime.now().isBefore(plannedStart!))
          Text(
              '작업 시작까지 ${clock(plannedStart!.difference(DateTime.now()).inSeconds)}',
              textAlign: TextAlign.center),
        if (AppStyle.isBeta(context)) ...[
          SizedBox(height: 28),
          Divider(),
          SizedBox(height: 12),
          Text('필요한 기능을 바로 찾아보세요',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppStyle.mutedOf(context), fontSize: 13)),
          SizedBox(height: 12),
          Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                AppButton.outlinedIcon(
                    onPressed: () => showDeviceHistory(),
                    icon: AppIcon(AppIconKind.collector),
                    label: Text('수거기 기록')),
                AppButton.outlinedIcon(
                    onPressed: showCommunity,
                    icon: AppIcon(AppIconKind.community),
                    label: Text('동료 이야기')),
                AppButton.outlinedIcon(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) => ResultLogScreen())),
                    icon: AppIcon(AppIconKind.history),
                    label: Text('내 근무기록')),
              ]),
        ],
      ]);
    }
    if (awaitingSave) {
      return Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AppSymbol(Icons.cloud_upload_outlined, size: 64),
                SizedBox(height: 16),
                Text('작업이 끝났습니다. 서버 저장을 확인해 주세요.'),
                SizedBox(height: 12),
                Text('응답을 받지 못했다면 이미 저장됐을 수 있습니다. 서버 기록 확인 후 다시 전송하세요.'),
                SizedBox(height: 16),
                AppButton.filled(
                    onPressed: saving ? null : finish,
                    child: Text(saving ? '저장 확인 중…' : '결과 저장 다시 시도')),
              ])));
    }
    if (restUntil != null) {
      return WorkMessage(title: '휴식 중', children: [
        Text('편하게 쉬고 오세요!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF5A83A7), fontSize: 24)),
        SizedBox(height: 16),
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
    return Center(child: Text('작업 상태를 확인하고 있습니다.'));
  }

  bool get questionVisible =>
      work != null &&
      started &&
      !complete &&
      !awaitingSave &&
      restUntil == null &&
      (stepSchedule == null || !DateTime.now().isBefore(stepSchedule!));

  Future<void> showWeather() async {
    if (!mounted) return;
    holdMedia();
    await stopAudio();
    if (!mounted) return;
    try {
      await Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => Scaffold(
                  appBar: AppNavigationBar(title: const Text('오늘의 날씨')),
                  body: Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: const SingleChildScrollView(
                              padding: EdgeInsets.all(20),
                              child: WeatherCard()))))));
    } finally {
      if (mounted) releaseMedia();
    }
  }

  Future<void> showCommunity() async {
    if (checkedOut) {
      await showCupertinoDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (dialog) => CupertinoAlertDialog(
                  title: const Text('다시 로그인해 주세요'),
                  content:
                      const Text('퇴근으로 로그아웃됐습니다. 커뮤니티를 이용하려면 다시 로그인해 주세요.'),
                  actions: [
                    CupertinoDialogAction(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('확인'))
                  ]));
      return;
    }
    holdMedia();
    await stopAudio();
    if (!mounted) return;
    try {
      await Navigator.push<void>(
          context, MaterialPageRoute(builder: (_) => CommunityScreen()));
    } finally {
      if (mounted) releaseMedia();
    }
  }

  void showSettings() {
    holdMedia();
    unawaited(stopAudio());
    var preferenceSaving = false;
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: (AppStyle.isBeta(context)
            ? AppStyle.surfaceOf(context)
            : Color(0xFFF2F2F2)),
        builder: (sheet) => StatefulBuilder(
            builder: (sheet, updateSheet) => ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheet).height * .85),
                child: SingleChildScrollView(
                    child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24),
                              child: Row(children: [
                                Expanded(
                                    child: Text('설정',
                                        style: TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800))),
                                IconButton(
                                    tooltip: '설정 닫기',
                                    onPressed: () => Navigator.pop(sheet),
                                    icon: AppSymbol(Icons.close)),
                              ])),
                          ListTile(
                              leading: AppSymbol(
                                  AppearanceScope.of(sheet)?.enabled == true
                                      ? Icons.toggle_off
                                      : Icons.toggle_on),
                              title: Text(
                                  AppearanceScope.of(sheet)?.enabled == true
                                      ? '레거시 모드 켜기'
                                      : '레거시 모드 끄기'),
                              subtitle: Text(
                                  AppearanceScope.of(sheet)?.enabled == true
                                      ? '이전 글래스 디자인으로 전환합니다.'
                                      : '기본 iOS 스타일로 돌아갑니다.'),
                              enabled:
                                  AppearanceScope.of(sheet)?.saving != true,
                              onTap: () async {
                                final appearance = AppearanceScope.of(sheet);
                                if (appearance == null) return;
                                final saved = await appearance
                                    .setEnabled(!appearance.enabled);
                                if (!saved && mounted) {
                                  notice('화면 설정을 저장하지 못했습니다. 다시 시도해 주세요.');
                                }
                              }),
                          Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16),
                              child: AppearanceModePicker()),
                          AppSwitchTile(
                              title: Text('자동 로그인'),
                              subtitle: Text('앱을 다시 열 때 저장된 세션을 서버에서 확인합니다.'),
                              value: autoLoginEnabled,
                              onChanged: preferenceSaving
                                  ? null
                                  : (value) async {
                                      updateSheet(
                                          () => preferenceSaving = true);
                                      try {
                                        await preferences
                                            .setAutoLoginEnabled(value);
                                        if (mounted) {
                                          setState(
                                              () => autoLoginEnabled = value);
                                        }
                                      } catch (_) {
                                        if (mounted) {
                                          notice('자동 로그인 설정을 저장하지 못했습니다.');
                                        }
                                      } finally {
                                        if (sheet.mounted) {
                                          updateSheet(
                                              () => preferenceSaving = false);
                                        }
                                      }
                                    }),
                          AppSwitchTile(
                              title: Text('질문 자동 읽기'),
                              subtitle: Text(speechEnabled
                                  ? '질문을 자동으로 읽습니다.'
                                  : '자동 읽기가 꺼져 있습니다.'),
                              value: speechEnabled,
                              onChanged: preferenceSaving
                                  ? null
                                  : (value) async {
                                      updateSheet(
                                          () => preferenceSaving = true);
                                      try {
                                        await preferences
                                            .setSpeechEnabled(value);
                                        if (!mounted) return;
                                        setState(() => speechEnabled = value);
                                        if (!value) await stopAudio();
                                      } catch (_) {
                                        notice(
                                            '음성 설정을 저장하지 못했습니다. 다시 시도해 주세요.');
                                      } finally {
                                        if (sheet.mounted) {
                                          updateSheet(
                                              () => preferenceSaving = false);
                                        }
                                      }
                                    }),
                          Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              child: AppSelectionField<double>(
                                key: ValueKey(tts.speed),
                                initialValue: tts.speed,
                                decoration: InputDecoration(labelText: '읽기 속도'),
                                items: [
                                  DropdownMenuItem(
                                      value: .85, child: Text('천천히')),
                                  DropdownMenuItem(
                                      value: 1.0, child: Text('보통')),
                                  DropdownMenuItem(
                                      value: 1.1, child: Text('조금 빠르게'))
                                ],
                                onChanged: preferenceSaving
                                    ? null
                                    : (value) async {
                                        if (value == null) return;
                                        updateSheet(
                                            () => preferenceSaving = true);
                                        try {
                                          await preferences
                                              .setSpeechSpeed(value);
                                          if (!mounted) return;
                                          setState(() => tts.speed = value);
                                          await stopAudio();
                                        } catch (_) {
                                          notice('읽기 속도를 저장하지 못했습니다.');
                                        } finally {
                                          if (sheet.mounted) {
                                            updateSheet(
                                                () => preferenceSaving = false);
                                          }
                                        }
                                      },
                              )),
                          if (started && !complete)
                            ListTile(
                                leading: AppSymbol(Icons.volume_up),
                                title: Text('현재 질문 다시 듣기'),
                                onTap: () {
                                  Navigator.pop(sheet);
                                  readPrompt(manual: true);
                                }),
                          Divider(),
                          ListTile(
                              leading: AppIcon(AppIconKind.chart),
                              title: Text('기기 기록 · 그래프'),
                              onTap: () {
                                Navigator.pop(sheet);
                                showDeviceHistory();
                              }),
                          if (pwaAdmin)
                            ListTile(
                                leading: const AppSymbol(
                                    Icons.admin_panel_settings_outlined),
                                title: const Text('PWA 관리페이지'),
                                subtitle: const Text('점검·접속기록·커뮤니티 관리'),
                                onTap: () => launchUrl(
                                    Uri.parse(
                                        'https://suho-angel.vercel.app/pwa-admin.html'),
                                    webOnlyWindowName: '_blank')),
                          ListTile(
                              leading: AppIcon(AppIconKind.community),
                              title: Text('커뮤니티'),
                              onTap: () {
                                Navigator.pop(sheet);
                                showCommunity();
                              }),
                          ListTile(
                              leading: AppIcon(AppIconKind.passkey),
                              title: Text('패스키 로그인 설정'),
                              onTap: () {
                                Navigator.pop(sheet);
                                Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) => PasskeyScreen()));
                              }),
                          ListTile(
                              leading: AppIcon(AppIconKind.history),
                              title: Text('근무 기록'),
                              onTap: () {
                                Navigator.pop(sheet);
                                Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) => ResultLogScreen(
                                            readOnlyRecords: checkedOut
                                                ? completedHistory
                                                : null)));
                              }),
                          if (PasskeyService().enrolled)
                            ListTile(
                                leading: AppSymbol(Icons.lock_outline),
                                title: Text('앱 잠그기'),
                                onTap: () {
                                  Navigator.pop(sheet);
                                  lockApp();
                                }),
                          ListTile(
                              leading: AppSymbol(Icons.logout),
                              title: Text('로그아웃'),
                              onTap: () {
                                Navigator.pop(sheet);
                                logout();
                              }),
                          SizedBox(height: 8),
                          ListTile(
                              title: const Text('접속 기록'),
                              subtitle: Text(accessRecording
                                  ? '서버 기록 확인 중…'
                                  : accessRecorded
                                      ? '서버에 접속 기록 저장됨'
                                      : accessError ?? '접속 기록 확인 필요'),
                              trailing: IconButton(
                                  tooltip: '접속 기록 다시 저장',
                                  onPressed: accessRecording || checkedOut
                                      ? null
                                      : () async {
                                          final saving = recordAccess();
                                          updateSheet(() {});
                                          await saving;
                                          if (sheet.mounted) updateSheet(() {});
                                        },
                                  icon: const AppSymbol(Icons.refresh))),
                          ListTile(
                              title: const Text('진단 기록'),
                              subtitle: const Text('조회·접속·전송 상태 확인 및 복사'),
                              onTap: () {
                                Navigator.pop(sheet);
                                Navigator.push(
                                    context,
                                    CupertinoPageRoute<void>(
                                        builder: (_) =>
                                            const DiagnosticLogScreen()));
                              }),
                          Text('수호천사 v1.31.0',
                              style: TextStyle(color: Colors.grey)),
                        ])))))).whenComplete(() {
      if (mounted) releaseMedia();
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !started || complete,
      child: Scaffold(
          backgroundColor: (AppStyle.isBeta(context)
              ? Colors.transparent
              : Color(0xFFF2F2F2)),
          appBar: questionVisible || complete || workStatus != null
              ? null
              : AppNavigationBar(
                  backgroundColor: (AppStyle.isBeta(context)
                      ? Colors.transparent
                      : Color(0xFFF2F2F2)),
                  automaticallyImplyLeading: false,
                  title: Text('수호천사'),
                  actions: [
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '커뮤니티',
                            onPressed:
                                saving || awaitingSave ? null : showCommunity,
                            icon: AppIcon(AppIconKind.community)),
                      if (PasskeyService().enrolled)
                        IconButton(
                            tooltip: '앱 잠그기',
                            onPressed: saving ? null : lockApp,
                            icon: AppSymbol(Icons.lock_outline)),
                      IconButton(
                          tooltip: '패스키 로그인 설정',
                          onPressed: saving || awaitingSave
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                      builder: (_) => PasskeyScreen())),
                          icon: AppIcon(AppIconKind.passkey)),
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '기기 상태',
                            onPressed:
                                saving || awaitingSave ? null : showDevice,
                            icon: AppSymbol(Icons.devices)),
                      if (!AppStyle.isBeta(context))
                        IconButton(
                            tooltip: '작업 기록',
                            onPressed: saving || awaitingSave
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                        builder: (_) => ResultLogScreen())),
                            icon: AppIcon(AppIconKind.history)),
                      IconButton(
                          tooltip: '로그아웃',
                          onPressed: saving ? null : logout,
                          icon: AppSymbol(Icons.logout))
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
                                builder: (_) => ResultLogScreen()))
                  ),
                ])
              : null,
          body: SafeArea(
              child: Center(
                  child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 900),
                      child: content())))));
}
