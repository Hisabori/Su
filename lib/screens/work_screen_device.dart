part of 'work_screen.dart';

extension _WorkScreenDevice on _WorkScreenState {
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
            final stillPending = await kioskResultSync.hasPending(user);
            if (mounted && sessionUser == user) {
              updateState(() => kioskSyncPending = stillPending);
            }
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

  Future<bool> recoverKioskSync() async {
    final user = sessionUser;
    if (user == null || checkedOut || checkingOut) return kioskSyncPending;
    if (adminSyncing || saving || (started && !complete)) {
      notice('근무 진행 또는 저장 중에는 복구를 실행할 수 없습니다.');
      return kioskSyncPending;
    }
    adminSyncing = true;
    try {
      final message = await kioskResultSync.recoverPending(user);
      final stillPending = await kioskResultSync.hasPending(user);
      if (mounted && sessionUser == user) {
        updateState(() {
          kioskSyncPending = stillPending;
          adminCheckNotice = message;
        });
        updateWorkCheckNotice();
        notice(message);
      }
      return stillPending;
    } finally {
      adminSyncing = false;
    }
  }
}
