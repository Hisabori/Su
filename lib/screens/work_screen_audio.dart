part of 'work_screen.dart';

extension _WorkScreenAudioAndSheets on _WorkScreenState {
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
      updateState(() => listening = false);
      await tts.speak(text);
    } catch (e) {
      if (request == promptReadGeneration) {
        notice(e is TtsFailure ? e.message : '읽어주기를 시작하지 못했습니다.');
      }
    }
  }

  Future<void> stopAudio() async {
    speechRequestGeneration++;
    promptReadGeneration++;
    await Future.wait([
      (() async {
        try {
          await speech.stop().timeout(const Duration(seconds: 3));
        } catch (_) {}
      })(),
      (() async {
        try {
          await tts.stop().timeout(const Duration(seconds: 3));
        } catch (_) {}
      })(),
    ]);
    if (mounted) updateState(() => listening = false);
  }

  Future<void> toggleSpeech() async {
    if (listening) {
      speechRequestGeneration++;
      await speech.stop();
      if (mounted) updateState(() => listening = false);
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
        updateState(() => listening = false);
        if (value != null) {
          speechRequestGeneration++;
          answer(value, recognized: text);
        } else {
          notice('예 또는 아니요로 다시 말씀하거나 버튼으로 답해 주세요.');
        }
      });
      if (!mounted || request != speechRequestGeneration || received) return;
      updateState(() {
        listening = ok;
        speechUnavailable = !ok;
      });
      if (!ok && speech.lastError == null) {
        notice('마이크 권한과 음성 인식 지원 여부를 확인해 주세요.');
      }
    } catch (_) {
      if (!mounted || request != speechRequestGeneration) return;
      updateState(() {
        listening = false;
        speechUnavailable = true;
      });
      notice('음성 인식을 시작하지 못했습니다. 다시 누르거나 버튼으로 답해 주세요.');
    }
  }

  void videoFinished(bool success) {
    if (!mounted || !started || complete || awaitingSave) return;
    pendingVideoResult = pendingVideoResult == true || success;
    unawaited(checkpoint());
    tick();
  }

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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: (AppStyle.isBeta(context)
          ? AppStyle.surfaceOf(context)
          : const Color(0xFFF2F2F2)),
      builder: (_) => WorkSettingsSheet(
        preferences: preferences,
        autoLoginEnabled: autoLoginEnabled,
        speechEnabled: speechEnabled,
        speechSpeed: tts.speed,
        canReplayQuestion: started && !complete,
        pwaAdmin: pwaAdmin,
        kioskSyncPending: kioskSyncPending,
        checkedOut: checkedOut,
        completedHistory: completedHistory,
        isAccessRecording: () => accessRecording,
        isAccessRecorded: () => accessRecorded,
        accessError: () => accessError,
        onAutoLoginChanged: (value) {
          if (mounted) updateState(() => autoLoginEnabled = value);
        },
        onSpeechEnabledChanged: (value) {
          if (mounted) updateState(() => speechEnabled = value);
        },
        onSpeechSpeedChanged: (value) {
          if (mounted) updateState(() => tts.speed = value);
        },
        onStopAudio: stopAudio,
        onReplayQuestion: () => readPrompt(manual: true),
        onOpenDeviceHistory: () => showDeviceHistory(),
        onRecoverKioskSync: recoverKioskSync,
        onOpenCommunity: showCommunity,
        onLockApp: lockApp,
        onLogout: logout,
        onRetryAccess: recordAccess,
        onNotice: notice,
      ),
    ).whenComplete(() {
      if (mounted) releaseMedia();
    });
  }
}
