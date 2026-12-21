part of 'work_screen.dart';

extension _WorkScreenSession on _WorkScreenState {
  Future<void> recordAccess({bool newEvent = false}) async {
    if (accessRecording) return;
    if (newEvent) access.startEvent();
    if (mounted) updateState(() => accessRecording = true);
    String? failure;
    for (var attempt = 0; attempt < 3 && mounted; attempt++) {
      try {
        await access.recordOpen();
        DiagnosticLog.record('access', 'access_recorded');
        if (mounted) {
          updateState(() {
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
      updateState(() {
        accessRecorded = false;
        accessError = failure;
        accessRecording = false;
      });
      AppNotice.of(context).showSnackBar(SnackBar(
          content: Text(failure ?? '접속 기록 저장을 확인하지 못했습니다. [ACC-202]')));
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
      updateState(() {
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
        updateState(() => hoursLookupMessage =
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
      updateState(() {
        pendingRecord = record;
        startedAt =
            DateTime.tryParse('${record['started_at'] ?? ''}')?.toLocal() ??
                DateTime.now();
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
    updateState(() {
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
        ..clear()
        ..addAll((restored['answers'] as List).cast<Map<String, dynamic>>());
      deviceChecks
        ..clear()
        ..addAll(
            (restored['device_checks'] as List).cast<Map<String, dynamic>>());
      deviceCheckKeys
        ..clear()
        ..addAll(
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

  Future<void> lockApp() async {
    if (adminSyncBlocksSession) return;
    if (saving) return;
    await checkpoint();
    await stopAudio();
    if (!mounted) return;
    PasskeyService().lock();
    updateState(() => started = false);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> checkout() async {
    if (adminSyncBlocksSession) return;
    if (checkingOut || checkedOut || (!complete && workStatus == null)) return;
    updateState(() => checkingOut = true);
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
      updateState(() {
        checkedOut = true;
        checkingOut = false;
        started = false;
      });
    } finally {
      if (mounted && checkingOut) updateState(() => checkingOut = false);
    }
  }

  Future<void> logout() async {
    if (adminSyncBlocksSession) return;
    if (started && !complete) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AppAlertDialog(
                  title: const Text('작업을 중단할까요?'),
                  content: const Text(
                      '현재 진행 상태는 기기에 보관됩니다. 같은 계정으로 다시 로그인하면 이어서 진행할 수 있습니다.'),
                  actions: [
                    AppButton.plain(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('계속하기')),
                    AppButton.plain(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('로그아웃'))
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
        updateState(() => started = false);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {
      notice('로그아웃에 실패했습니다.');
    }
  }
}
