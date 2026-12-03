import 'ios_controls.dart';
import '../screens/bus_info_screen.dart';
import 'package:flutter/cupertino.dart';
import '../theme/app_style.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/local_store.dart';
import '../services/weather_service.dart';
import '../services/weather_location.dart';

/// Independent from authentication, work drafts and result submission.
class WeatherCard extends StatefulWidget {
  const WeatherCard(
      {super.key, this.service, this.store = const SecureLocalStore()});
  final WeatherService? service;
  final LocalStore store;
  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const cities = <String, (double, double)>{
    '서울': (37.57, 126.98),
    '여주': (37.30, 127.64),
    '부산': (35.18, 129.08),
    '인천': (37.46, 126.71),
    '대전': (36.35, 127.38),
    '대구': (35.87, 128.60),
    '광주': (35.16, 126.85),
    '제주': (33.50, 126.53),
  };
  late final WeatherService service = widget.service ?? WeatherService();
  late final AnimationController motion =
      AnimationController(vsync: this, duration: const Duration(seconds: 12));
  Timer? timer;
  WeatherNow? weather;
  (double, double)? point;
  String? area, error;
  bool busy = false, effects = true, active = true, restored = false;
  bool routeVisible = true;
  int generation = 0;
  DateTime? fetchedAt;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    restore();
  }

  Future<void> restore() async {
    String? city;
    bool enabled = true;
    try {
      city = await widget.store.read('suho_weather_city');
      enabled = await widget.store.read('suho_weather_effects') != 'false';
    } catch (_) {/* Weather preferences must never block work. */}
    if (!mounted) return;
    setState(() {
      effects = enabled;
      restored = true;
      area = cities.containsKey(city) ? city : null;
      point = cities[area];
    });
    updateMotion();
    if (point != null) refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasVisible = routeVisible;
    routeVisible = TickerMode.valuesOf(context).enabled;
    updateMotion();
    if (!wasVisible &&
        routeVisible &&
        point != null &&
        (fetchedAt == null ||
            DateTime.now().difference(fetchedAt!).inMinutes >= 10)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) refresh();
      });
    }
  }

  void updateMotion() {
    if (!mounted) return;
    if (active && routeVisible && point != null) {
      timer ??= Timer.periodic(const Duration(minutes: 10), (_) => refresh());
    } else {
      timer?.cancel();
      timer = null;
    }
    final animate = active &&
        routeVisible &&
        effects &&
        weather != null &&
        weather!.kind != WeatherKind.unknown &&
        !weather!.staleAt(DateTime.now()) &&
        !(weather!.kind == WeatherKind.clear && !weather!.isDay) &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        !MediaQuery.highContrastOf(context);
    if (animate && !motion.isAnimating) motion.repeat();
    if (!animate) motion.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    updateMotion();
    if (active &&
        (fetchedAt == null ||
            DateTime.now().difference(fetchedAt!).inMinutes >= 10)) {
      refresh();
    }
  }

  Future<void> savePreference(String key, String value) async {
    try {
      await widget.store.write(key, value);
    } catch (_) {
      if (mounted) setState(() => error = '설정을 이 기기에 저장하지 못했습니다.');
    }
  }

  Future<void> choose(String choice) async {
    if (busy || !restored) return;
    if (choice == 'key') {
      final key = await showDialog<String>(
          context: context, builder: (_) => const _WeatherKeyDialog());
      if (key != null && mounted) {
        service.setSessionKey(key);
        generation++;
        setState(() {
          weather = null;
          fetchedAt = null;
          error = null;
        });
        updateMotion();
        if (point != null) await refresh();
      }
      return;
    }
    if (choice == 'off') {
      generation++;
      setState(() {
        area = null;
        point = null;
        weather = null;
        error = null;
      });
      updateMotion();
      await savePreference('suho_weather_city', '');
      return;
    }
    (double, double)? next = cities[choice];
    if (choice == 'location') {
      setState(() {
        busy = true;
        error = null;
      });
      try {
        next = await weatherLocation();
      } catch (_) {
        if (mounted) {
          setState(() {
            error = '위치를 확인하지 못했어요. 권한을 확인하거나 지역을 선택해 주세요.';
            busy = false;
          });
        }
        return;
      }
      if (!mounted) return;
      busy = false;
    }
    if (next == null || !mounted) return;
    generation++;
    setState(() {
      point = next;
      area = choice == 'location' ? '현재 위치 주변' : choice;
      weather = null;
      fetchedAt = null;
      error = null;
    });
    // Coordinates are transient; never persist or send to the work server.
    await savePreference(
        'suho_weather_city', cities.containsKey(choice) ? choice : '');
    await refresh();
  }

  Future<void> refresh() async {
    if (!mounted || busy || point == null || !active || !routeVisible) return;
    final token = generation;
    final p = point!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await service.fetch(p.$1, p.$2);
      if (mounted && token == generation) {
        setState(() {
          weather = value;
          fetchedAt = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted && token == generation) {
        setState(() => error = e is WeatherUnavailable
            ? e.message
            : '날씨를 갱신하지 못했어요. 연결을 확인해 주세요.');
      }
    } finally {
      if (mounted && token == generation) {
        setState(() => busy = false);
        updateMotion();
      }
    }
  }

  Future<void> showIosWeatherOptions() async {
    final choice = await showCupertinoModalPopup<String>(
        context: context,
        builder: (context) => CupertinoActionSheet(
              title: const Text('날씨 설정'),
              message: const Text('지역을 선택해 날씨를 확인하세요.'),
              actions: [
                if (service.provider != 'open-meteo')
                  CupertinoActionSheetAction(
                      onPressed: () => Navigator.pop(context, 'key'),
                      child: const Text('날씨 API 키 설정')),
                CupertinoActionSheetAction(
                    onPressed: () => Navigator.pop(context, 'location'),
                    child: const Text('현재 위치 사용')),
                for (final city in cities.keys)
                  CupertinoActionSheetAction(
                      onPressed: () => Navigator.pop(context, city),
                      child: Text(city)),
                CupertinoActionSheetAction(
                    isDestructiveAction: true,
                    onPressed: () => Navigator.pop(context, 'off'),
                    child: const Text('날씨 끄기')),
              ],
              cancelButton: CupertinoActionSheetAction(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소')),
            ));
    if (choice != null && mounted) await choose(choice);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    motion.dispose();
    if (widget.service == null) service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = weather;
    final high = MediaQuery.highContrastOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final night = w != null && !w.isDay;
    final sky = w == null
        ? const Color(0xFF264967)
        : switch (w.kind) {
            WeatherKind.clear =>
              night ? const Color(0xFF202E50) : const Color(0xFF135C92),
            WeatherKind.snow => const Color(0xFF405874),
            WeatherKind.rain || WeatherKind.storm => const Color(0xFF303E56),
            _ => const Color(0xFF42556C),
          };
    return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ColoredBox(
                color: high
                    ? (dark ? Colors.black : const Color(0xFF152A3D))
                    : sky,
                child: Stack(children: [
                  if (w != null &&
                      effects &&
                      !high &&
                      !w.staleAt(DateTime.now()))
                    Positioned.fill(
                        child: ExcludeSemantics(
                            child: IgnorePointer(
                                child: RepaintBoundary(
                      child: CustomPaint(
                          key: const ValueKey('weather-effects'),
                          painter: _WeatherPainter(w.kind, w.isDay, motion,
                              wind: w.wind, rain: w.rain)),
                    )))),
                  Padding(
                      padding: const EdgeInsets.all(20),
                      child: DefaultTextStyle(
                          style: const TextStyle(
                              fontFamily: 'NanumGothic',
                              color: Colors.white,
                              fontSize: 15,
                              height: 1.4),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const AppSymbol(Icons.location_on_outlined,
                                      size: 16, color: Colors.white),
                                  const SizedBox(width: 6),
                                  Expanded(
                                      child: Text(area ?? '오늘의 날씨',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700))),
                                  if (AppStyle.isIos(context))
                                    IconButton(
                                        tooltip: '날씨 설정',
                                        onPressed: !busy && restored
                                            ? showIosWeatherOptions
                                            : null,
                                        icon: const AppSymbol(
                                            CupertinoIcons.ellipsis_circle,
                                            color: Colors.white,
                                            size: 24))
                                  else
                                    PopupMenuButton<String>(
                                        tooltip: '날씨 설정',
                                        enabled: !busy && restored,
                                        icon: const AppSymbol(Icons.more_horiz,
                                            color: Colors.white),
                                        onSelected: choose,
                                        itemBuilder: (_) => [
                                              if (service.provider !=
                                                  'open-meteo')
                                                const PopupMenuItem(
                                                    value: 'key',
                                                    child: Text('날씨 API 키 설정')),
                                              const PopupMenuItem(
                                                  value: 'location',
                                                  child: Text('현재 위치 사용')),
                                              for (final city in cities.keys)
                                                PopupMenuItem(
                                                    value: city,
                                                    child: Text(city)),
                                              const PopupMenuItem(
                                                  value: 'off',
                                                  child: Text('날씨 끄기')),
                                            ]),
                                ]),
                                if (w == null) ...[
                                  const Text('하늘을 살피고,\n오늘을 시작해요.',
                                      style: TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w700,
                                          height: 1.35)),
                                  const SizedBox(height: 12),
                                  const Text(
                                      '지역을 선택하면 현재 날씨와 하늘 효과가 표시돼요. 위치는 선택할 때만 요청합니다.'),
                                  const SizedBox(height: 12),
                                  AppButton.outlined(
                                      onPressed: busy || !restored
                                          ? null
                                          : () => choose('location'),
                                      style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          disabledForegroundColor:
                                              Colors.white70,
                                          side: const BorderSide(
                                              color: Colors.white54)),
                                      child:
                                          Text(busy ? '날씨 확인 중…' : '현재 위치 날씨')),
                                  Wrap(spacing: 6, children: [
                                    for (final city in ['서울', '여주', '부산'])
                                      AppButton.plain(
                                          onPressed: busy || !restored
                                              ? null
                                              : () => choose(city),
                                          style: TextButton.styleFrom(
                                              foregroundColor: Colors.white),
                                          child: Text('$city 날씨'))
                                  ]),
                                ] else ...[
                                  Semantics(
                                      label:
                                          '${w.label}, 섭씨 ${w.temperature.round()}도',
                                      excludeSemantics: true,
                                      child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Text('${w.temperature.round()}°',
                                                style: const TextStyle(
                                                    fontSize: 60,
                                                    fontWeight: FontWeight.w400,
                                                    height: 1.1,
                                                    letterSpacing: -2)),
                                            const SizedBox(width: 16),
                                            Expanded(
                                                child: Text(w.label,
                                                    style: const TextStyle(
                                                        fontSize: 22,
                                                        fontWeight:
                                                            FontWeight.w600))),
                                          ])),
                                  const SizedBox(height: 12),
                                  Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 7),
                                      decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: .12),
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          border: Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: .2))),
                                      child: Text(
                                          w.staleAt(DateTime.now())
                                              ? '이전 관측 자료 · 새로고침해 주세요'
                                              : error != null
                                                  ? '갱신 실패 · 마지막 자료 표시'
                                                  : busy
                                                      ? '새 자료 확인 중'
                                                      : '최근 관측 자료',
                                          style:
                                              const TextStyle(fontSize: 12))),
                                  const SizedBox(height: 14),
                                  Wrap(spacing: 20, runSpacing: 8, children: [
                                    if (w.feelsLike != null)
                                      Text('체감 ${w.feelsLike!.round()}°'),
                                    Text('바람 ${w.wind.toStringAsFixed(1)}m/s'),
                                    Text(
                                        '1시간 강수 ${w.rain.toStringAsFixed(1)}mm'),
                                    Text(w.humidity == null
                                        ? '습도 자료 없음'
                                        : '습도 ${w.humidity!.round()}%'),
                                    Text(w.directionLabel)
                                  ]),
                                  const SizedBox(height: 10),
                                  Text(w.observationSummary,
                                      style: const TextStyle(
                                          fontSize: 13, height: 1.5)),
                                  const SizedBox(height: 12),
                                  const Text('이동·근무 준비 정보',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600)),
                                  for (final note
                                      in w.usefulNotes(DateTime.now()))
                                    Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(note,
                                            style: const TextStyle(
                                                fontSize: 13, height: 1.5))),
                                  const SizedBox(height: 6),
                                  const Text('관측값에 따른 앱 참고 안내 · 공식 특보 아님',
                                      style: TextStyle(
                                          fontSize: 11, color: Colors.white70)),
                                  Wrap(spacing: 12, children: [
                                    AppButton.plain(
                                        onPressed: () => launchUrl(
                                            Uri.parse(
                                                'https://www.weather.go.kr/w/index.do'),
                                            mode:
                                                LaunchMode.externalApplication),
                                        style: TextButton.styleFrom(
                                            foregroundColor: Colors.white),
                                        child: const Text('기상청 예보·특보 ↗')),
                                    AppButton.plain(
                                        onPressed: () => launchUrl(
                                            Uri.parse(
                                                'https://www.airkorea.or.kr/web'),
                                            mode:
                                                LaunchMode.externalApplication),
                                        style: TextButton.styleFrom(
                                            foregroundColor: Colors.white),
                                        child: const Text('에어코리아 대기질 ↗')),
                                  ]),
                                  const SizedBox(height: 8),
                                  Text(
                                      '${w.staleAt(DateTime.now()) ? '이전 자료 · ' : ''}${_time(w.time.toLocal())} 기준 · 10분마다 갱신',
                                      style: const TextStyle(fontSize: 12)),
                                  Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 6,
                                      children: [
                                        AppButton.plainIcon(
                                            onPressed: busy ? null : refresh,
                                            style: TextButton.styleFrom(
                                                foregroundColor: Colors.white,
                                                disabledForegroundColor:
                                                    Colors.white70),
                                            icon: const AppSymbol(Icons.refresh,
                                                size: 18),
                                            label:
                                                Text(busy ? '갱신 중…' : '새로고침')),
                                        AppButton.plainIcon(
                                            onPressed: () {
                                              setState(
                                                  () => effects = !effects);
                                              updateMotion();
                                              savePreference(
                                                  'suho_weather_effects',
                                                  effects.toString());
                                            },
                                            style: TextButton.styleFrom(
                                                foregroundColor: Colors.white),
                                            icon: AppSymbol(
                                                effects
                                                    ? Icons.motion_photos_on
                                                    : Icons.motion_photos_off,
                                                size: 18),
                                            label: Text(
                                                effects ? '효과 켜짐' : '효과 꺼짐')),
                                      ]),
                                ],
                                if (error != null)
                                  Text(error!,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600)),
                                AppButton.plainIcon(
                                    onPressed: () => Navigator.push(
                                        context,
                                        CupertinoPageRoute<void>(
                                            builder: (_) =>
                                                const BusInfoScreen())),
                                    style: TextButton.styleFrom(
                                        foregroundColor: Colors.white),
                                    icon: const AppSymbol(CupertinoIcons.bus),
                                    label: const Text('주변 버스 도착정보')),
                                AppButton.plain(
                                    onPressed: () => launchUrl(
                                        Uri.parse(w?.source == 'kma' ||
                                                (w == null &&
                                                    service.provider !=
                                                        'open-meteo')
                                            ? 'https://www.data.go.kr/data/15084084/openapi.do'
                                            : 'https://open-meteo.com/'),
                                        mode: LaunchMode.externalApplication),
                                    style: TextButton.styleFrom(
                                        foregroundColor: Colors.white70,
                                        padding: EdgeInsets.zero,
                                        textStyle:
                                            const TextStyle(fontSize: 12)),
                                    child: Text(w?.source == 'kma' ||
                                            (w == null &&
                                                service.provider !=
                                                    'open-meteo')
                                        ? '날씨 데이터 · 기상청 실황·하늘예보'
                                        : '날씨 데이터 · Open-Meteo')),
                              ]))),
                ]))));
  }

  String _time(DateTime t) =>
      '${t.month}/${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.kind, this.day, this.clock,
      {required this.wind, required this.rain})
      : super(repaint: clock);
  final double wind, rain;
  final WeatherKind kind;
  final bool day;
  final Animation<double> clock;
  double get phase => clock.value;
  @override
  void paint(Canvas canvas, Size size) {
    if (kind == WeatherKind.unknown) return;
    final p = Paint()..color = Colors.white.withValues(alpha: .14);
    final center = Offset(size.width * .83, 65);
    if (kind == WeatherKind.clear) {
      if (day) {
        for (int i = 3; i > 0; i--) {
          canvas.drawCircle(
              center,
              24 + i * 17 + math.sin(phase * math.pi * 2) * 3,
              Paint()
                ..color =
                    const Color(0xFFFFE7AA).withValues(alpha: .035 * (4 - i)));
        }
        canvas.drawCircle(center, 24,
            Paint()..color = const Color(0xFFFFE7AA).withValues(alpha: .65));
      } else {
        for (int i = 0; i < 20; i++) {
          canvas.drawCircle(
              Offset(
                  (i * 73 % 400) / 400 * size.width, (i * 43 % 180).toDouble()),
              1 + (i % 2) * .4,
              p);
        }
        canvas.drawCircle(
            center, 20, Paint()..color = Colors.white.withValues(alpha: .4));
      }
    } else if (kind == WeatherKind.rain ||
        kind == WeatherKind.snow ||
        kind == WeatherKind.sleet ||
        kind == WeatherKind.storm) {
      final count = (18 + rain.clamp(0, 15) * 2).round();
      for (int i = 0; i < count; i++) {
        final x = ((i * 83 + phase * (25 + wind.clamp(0, 20) * 7)) % 400) /
            400 *
            size.width;
        final y = ((i * 47 + phase * 600) % 420) / 420 * size.height;
        if (kind == WeatherKind.snow ||
            (kind == WeatherKind.sleet && i.isEven)) {
          canvas.drawCircle(Offset(x, y), 1.5 + i % 3, p);
        } else {
          canvas.drawLine(Offset(x, y),
              Offset(x - 3 - wind.clamp(0, 20), y + 13), p..strokeWidth = 1);
        }
      }
    } else {
      for (int i = 0; i < 4; i++) {
        final x = size.width * (.65 + .12 * math.sin(phase * math.pi * 2 + i));
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset(x, 45 + i * 30),
                width: 190,
                height: kind == WeatherKind.fog ? 12 : 55),
            p);
      }
    }
  }

  @override
  bool shouldRepaint(_WeatherPainter old) =>
      kind != old.kind ||
      day != old.day ||
      clock != old.clock ||
      wind != old.wind ||
      rain != old.rain;
}

class _WeatherKeyDialog extends StatefulWidget {
  const _WeatherKeyDialog();
  @override
  State<_WeatherKeyDialog> createState() => _WeatherKeyDialogState();
}

class _WeatherKeyDialogState extends State<_WeatherKeyDialog> {
  final input = TextEditingController();
  String? error;
  void submit() {
    final value = input.text.trim();
    if (!RegExp(r'^[A-Za-z0-9+/=%_-]{20,400}$').hasMatch(value)) {
      setState(() => error = '일반 인증키를 확인해 주세요.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  void dispose() {
    input.clear();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
        title: const Text('날씨 API 키'),
        content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              const Text('공공데이터포털의 일반 인증키를 입력하세요. 기상청 단기예보 활용승인이 필요합니다.'),
              const SizedBox(height: 16),
              AppTextField(
                  controller: input,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  keyboardType: TextInputType.visiblePassword,
                  decoration:
                      InputDecoration(labelText: '일반 인증키', errorText: error),
                  onSubmitted: (_) => submit()),
              const SizedBox(height: 16),
              const Text(
                  '키는 현재 로그인 세션에서만 사용하며, 로그아웃·새로고침 시 지워집니다. 조회할 때 이 사이트 서버로 전송되며 저장하거나 로그에 남기지 않습니다.',
                  style: TextStyle(fontSize: 13, height: 1.5)),
            ])),
        actions: [
          AppButton.plain(
              onPressed: () => Navigator.of(context).pop(''),
              child: const Text('입력 키 지우기')),
          AppButton.plain(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('취소')),
          AppButton.plain(onPressed: submit, child: const Text('적용')),
        ],
      );
}
