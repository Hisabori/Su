import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_style.dart';
import '../theme/glass_surface.dart';
import '../widgets/ios_controls.dart';

/// Stateless-timer 5-tap trigger. Uses wall-clock timestamps instead of a
/// pending [Timer] so widget tests and idle screens never leak timers.
class EasterEggTrigger extends StatefulWidget {
  const EasterEggTrigger({
    super.key,
    required this.child,
    required this.onTriggered,
    this.requiredTaps = 5,
    this.window = const Duration(milliseconds: 2500),
    this.semanticHint,
  });

  final Widget child;
  final VoidCallback onTriggered;
  final int requiredTaps;
  final Duration window;
  final String? semanticHint;

  @override
  State<EasterEggTrigger> createState() => _EasterEggTriggerState();
}

class _EasterEggTriggerState extends State<EasterEggTrigger> {
  int _taps = 0;
  DateTime? _lastTapAt;

  void _handleTap() {
    final now = DateTime.now();
    if (_lastTapAt == null || now.difference(_lastTapAt!) > widget.window) {
      _taps = 1;
    } else {
      _taps++;
    }
    _lastTapAt = now;

    if (_taps >= widget.requiredTaps) {
      _taps = 0;
      _lastTapAt = null;
      HapticFeedback.mediumImpact();
      widget.onTriggered();
    } else if (_taps >= widget.requiredTaps - 1) {
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: widget.child,
      );
}

class AngelFortune {
  const AngelFortune({
    required this.title,
    required this.message,
    required this.charm,
  });

  final String title;
  final String message;
  final String charm;
}

class SecretAngelHavenScreen extends StatefulWidget {
  const SecretAngelHavenScreen({super.key, this.seed});

  final int? seed;

  static const List<AngelFortune> fortunes = [
    AngelFortune(
      title: '천천히 가도 괜찮아요',
      message: '오늘 하루 숨 고르는 시간도 소중한 걸음이에요. 지금 속도 그대로 충분합니다.',
      charm: '오늘의 행운 조각 · 따뜻한 민트 차',
    ),
    AngelFortune(
      title: '작은 다정함이 빛나는 날',
      message: '스스로에게 건네는 짧은 칭찬 한마디가 하루 끝을 훨씬 포근하게 만들어 줄 거예요.',
      charm: '오늘의 행운 조각 · 포근한 구름',
    ),
    AngelFortune(
      title: '든든한 수호 날개',
      message: '보이지 않는 곳에서도 당신의 성실함은 차곡차곡 빛나고 있어요. 오늘도 참 애썼어요.',
      charm: '오늘의 행운 조각 · 하얀 깃털',
    ),
    AngelFortune(
      title: '기분 좋은 산들바람',
      message: '잠시 어깨 힘을 빼고 깊게 숨을 쉬어 보세요. 생각보다 훨씬 부드럽게 풀릴 거예요.',
      charm: '오늘의 행운 조각 · 오후의 산들바람',
    ),
    AngelFortune(
      title: '반짝이는 네잎클로버',
      message: '평범해 보이는 순간 속에 작은 기쁨이 숨어 있어요. 오늘 당신 편인 행운을 믿어 보세요.',
      charm: '오늘의 행운 조각 · 네잎클로버',
    ),
    AngelFortune(
      title: '고요한 별빛 쉼터',
      message: '모든 걸 완벽하게 해내지 않아도 괜찮아요. 오늘 여기까지 온 것만으로도 멋집니다.',
      charm: '오늘의 행운 조각 · 잔잔한 별빛',
    ),
    AngelFortune(
      title: '햇살 한 스푼',
      message: '마음이 분주할 땐 물 한 모금과 함께 창밖을 잠깐 바라봐요. 따뜻한 여유가 스며들 거예요.',
      charm: '오늘의 행운 조각 · 햇살 한 조각',
    ),
    AngelFortune(
      title: '당신은 소중한 사람',
      message: '누군가의 하루를 지탱하는 당신의 하루도 그만큼 따뜻하고 평안하기를 응원해요.',
      charm: '오늘의 행운 조각 · 은은한 무지개',
    ),
  ];

  @override
  State<SecretAngelHavenScreen> createState() => _SecretAngelHavenScreenState();
}

class _SecretAngelHavenScreenState extends State<SecretAngelHavenScreen>
    with SingleTickerProviderStateMixin {
  late final math.Random _random = math.Random(widget.seed);
  late final AnimationController _sparkle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  late int _fortuneIndex = _random.nextInt(SecretAngelHavenScreen.fortunes.length);
  int _warmthScore = 0;
  int _sparkleSeed = 1;
  Alignment _featherAlignment = const Alignment(0, -0.1);
  int _featherHueIndex = 0;

  static const _featherSpots = <Alignment>[
    Alignment(-0.72, -0.58),
    Alignment(0.68, -0.52),
    Alignment(-0.55, 0.48),
    Alignment(0.64, 0.52),
    Alignment(0.05, -0.64),
    Alignment(-0.12, 0.58),
    Alignment(0.75, 0.04),
    Alignment(-0.74, -0.04),
    Alignment(0.0, 0.0),
  ];

  static const _featherColors = <Color>[
    Color(0xFF34C759),
    Color(0xFF0A84FF),
    Color(0xFFFF9F0A),
    Color(0xFFFF375F),
    Color(0xFF5E5CE6),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _canAnimate(context)) {
        _sparkle.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _sparkle.dispose();
    super.dispose();
  }

  bool _canAnimate(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) &&
      !MediaQuery.accessibleNavigationOf(context) &&
      !MediaQuery.highContrastOf(context);

  void _triggerSparkle() {
    _sparkleSeed++;
    if (_canAnimate(context)) {
      _sparkle.forward(from: 0);
    }
  }

  void _drawNextFortune() {
    HapticFeedback.lightImpact();
    setState(() {
      if (SecretAngelHavenScreen.fortunes.length > 1) {
        var next = _random.nextInt(SecretAngelHavenScreen.fortunes.length - 1);
        if (next >= _fortuneIndex) next++;
        _fortuneIndex = next;
      }
      _triggerSparkle();
    });
  }

  Future<void> _copyFortune() async {
    final fortune = SecretAngelHavenScreen.fortunes[_fortuneIndex];
    await Clipboard.setData(
      ClipboardData(
        text: '[수호천사 응원 카드] ${fortune.title}\n${fortune.message}\n(${fortune.charm})',
      ),
    );
    if (mounted) {
      AppNotice.of(context).showSnackBar(
        const SnackBar(content: Text('오늘의 응원 문구를 클립보드에 복사했어요.')),
      );
    }
  }

  void _catchFeather() {
    HapticFeedback.lightImpact();
    setState(() {
      _warmthScore++;
      var nextSpot = _featherSpots[_random.nextInt(_featherSpots.length)];
      if (nextSpot == _featherAlignment) {
        nextSpot = _featherSpots[(_warmthScore + 2) % _featherSpots.length];
      }
      _featherAlignment = nextSpot;
      _featherHueIndex = (_featherHueIndex + 1) % _featherColors.length;
      _triggerSparkle();
    });
  }

  void _resetWarmth() {
    HapticFeedback.selectionClick();
    setState(() {
      _warmthScore = 0;
      _featherAlignment = const Alignment(0, -0.1);
      _featherHueIndex = 0;
    });
  }

  String get _stageTitle {
    if (_warmthScore >= 30) return '오늘의 빛나는 수호별';
    if (_warmthScore >= 15) return '든든한 날개 수호천사';
    if (_warmthScore >= 5) return '포근한 날개짓';
    if (_warmthScore >= 1) return '깨어난 작은 온기';
    return '깃털을 터치해 온기를 모아 보세요';
  }

  @override
  Widget build(BuildContext context) {
    final fortune = SecretAngelHavenScreen.fortunes[_fortuneIndex];
    final animate = _canAnimate(context);
    final accent = _featherColors[_featherHueIndex];
    final dark = AppStyle.isDark(context);

    return Scaffold(
      appBar: const AppNavigationBar(
        title: Text('비밀 수호천사 쉼터'),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            if (animate)
              Positioned.fill(
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('easter-egg-sparkles'),
                        painter: _SparkleHavenPainter(
                          progress: _sparkle,
                          seed: _sparkleSeed,
                          dark: dark,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    GlassCard(
                      semanticContainer: false,
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppStyle.mintOf(context)
                                        .withValues(alpha: .14),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    CupertinoIcons.sparkles,
                                    color: AppStyle.mintOf(context),
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '찾아내셨군요! 숨겨진 작은 쉼터예요',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppStyle.mintOf(context),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '잠깐 숨 고르고 가세요',
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: AppStyle.inkOf(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '이 공간의 활동은 근무 기록이나 서버에 전송되지 않습니다. 편안하게 응원 카드를 뽑거나 반짝이는 날개 온기를 모아 보세요.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.55,
                                color: AppStyle.mutedOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    GlassCard(
                      semanticContainer: false,
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  CupertinoIcons.heart_circle_fill,
                                  color: AppStyle.blueOf(context),
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '오늘의 응원 뽑기',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppStyle.inkOf(context),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: AppStyle.blueOf(context)
                                    .withValues(alpha: dark ? .16 : .07),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fortune.title,
                                    key: const ValueKey('angel-fortune-title'),
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                      color: AppStyle.inkOf(context),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    fortune.message,
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.6,
                                      color: AppStyle.inkOf(context),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    fortune.charm,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppStyle.blueOf(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                AppButton.filledIcon(
                                  onPressed: _drawNextFortune,
                                  icon: const AppSymbol(Icons.auto_awesome,
                                      size: 18),
                                  label: const Text('새 응원 카드 뽑기'),
                                ),
                                AppButton.outlinedIcon(
                                  onPressed: _copyFortune,
                                  icon: const AppSymbol(
                                      Icons.copy_all_outlined,
                                      size: 18),
                                  label: const Text('응원 문구 복사'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    GlassCard(
                      semanticContainer: false,
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '날개 터치 힐링 미니게임',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: AppStyle.inkOf(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _stageTitle,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppStyle.mutedOf(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: .15),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '모은 온기 $_warmthScore',
                                    key: const ValueKey('angel-warmth-score'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              height: 210,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: dark
                                      ? const [
                                          Color(0xFF1A2636),
                                          Color(0xFF15202B),
                                        ]
                                      : const [
                                          Color(0xFFEAF6FF),
                                          Color(0xFFEFFAF3),
                                        ],
                                ),
                                border: Border.all(
                                  color: accent.withValues(alpha: .28),
                                ),
                              ),
                              child: AnimatedAlign(
                                alignment: _featherAlignment,
                                duration: animate
                                    ? const Duration(milliseconds: 320)
                                    : Duration.zero,
                                curve: Curves.easeOutBack,
                                child: Semantics(
                                  button: true,
                                  label: '반짝이는 수호 날개 터치',
                                  child: GestureDetector(
                                    key: const ValueKey('angel-wing-target'),
                                    onTap: _catchFeather,
                                    behavior: HitTestBehavior.opaque,
                                    child: Container(
                                      width: 64,
                                      height: 64,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: accent.withValues(alpha: .18),
                                        border: Border.all(
                                          color: accent,
                                          width: 2,
                                        ),
                                      ),
                                      child: Icon(
                                        CupertinoIcons.sparkles,
                                        color: accent,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (_warmthScore > 0) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: AppButton.plain(
                                  onPressed: _resetWarmth,
                                  child: const Text('온기 초기화'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SparkleHavenPainter extends CustomPainter {
  _SparkleHavenPainter({
    required this.progress,
    required this.seed,
    required this.dark,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final int seed;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || t >= 1) return;
    final fade = math.sin(t * math.pi).clamp(0.0, 1.0);
    const palette = <Color>[
      Color(0xFFFFD60A),
      Color(0xFF34C759),
      Color(0xFF5AC8FA),
      Color(0xFFFF9F0A),
    ];

    for (var i = 0; i < 18; i++) {
      final hashX = ((i * 73 + seed * 31) % 100) / 100.0;
      final hashY = ((i * 47 + seed * 19) % 100) / 100.0;
      final drift = (t * 36) * (i.isEven ? -1 : 1);
      final center = Offset(
        (hashX * size.width).clamp(16.0, math.max(16.0, size.width - 16.0)),
        ((hashY * size.height) - t * 44 + drift * 0.25)
            .clamp(16.0, math.max(16.0, size.height - 16.0)),
      );
      final radius = (2.2 + (i % 4) * 1.3) * (0.65 + 0.35 * fade);
      final color = palette[i % palette.length]
          .withValues(alpha: (dark ? 0.45 : 0.35) * fade);
      final paint = Paint()..color = color;
      canvas.drawCircle(center, radius, paint);
      if (i % 3 == 0) {
        final linePaint = Paint()
          ..color = color
          ..strokeWidth = 1.2;
        canvas.drawLine(
          center.translate(-radius * 1.9, 0),
          center.translate(radius * 1.9, 0),
          linePaint,
        );
        canvas.drawLine(
          center.translate(0, -radius * 1.9),
          center.translate(0, radius * 1.9),
          linePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SparkleHavenPainter oldDelegate) =>
      oldDelegate.seed != seed ||
      oldDelegate.dark != dark ||
      oldDelegate.progress != progress;
}
