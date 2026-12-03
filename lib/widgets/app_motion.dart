import 'ios_controls.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../theme/app_style.dart';

/// Bundled, finite decorative feedback. Never delays a workflow action.
class AppMotion extends StatefulWidget {
  const AppMotion({super.key, required this.success, this.size = 48});
  final bool success;
  final double size;
  @override
  State<AppMotion> createState() => _AppMotionState();
}

class _AppMotionState extends State<AppMotion> with WidgetsBindingObserver {
  bool active = true;
  @override
  void initState() {
    super.initState();
    active = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => active = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = AppSymbol(
        widget.success ? Icons.check_circle_outline : Icons.more_horiz,
        size: widget.size,
        color: Theme.of(context).colorScheme.primary);
    final reduced = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    return ExcludeSemantics(
        child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: !AppStyle.isIos(context) || reduced || !active
                ? fallback
                : Lottie.asset(
                    'assets/animations/${widget.success ? 'success' : 'loading'}.json',
                    repeat: false,
                    frameRate: const FrameRate(30),
                    errorBuilder: (_, error, stack) => fallback)));
  }
}
