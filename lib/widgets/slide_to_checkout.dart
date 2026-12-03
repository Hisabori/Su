import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';

class SlideToCheckout extends StatefulWidget {
  const SlideToCheckout(
      {super.key, required this.onCheckout, this.status = '퇴근하기'});
  final VoidCallback? onCheckout;
  final String status;
  @override
  State<SlideToCheckout> createState() => _SlideToCheckoutState();
}

class _SlideToCheckoutState extends State<SlideToCheckout> {
  double progress = 0;
  bool dragging = false, fired = false, confirming = false;
  @override
  void didUpdateWidget(covariant SlideToCheckout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onCheckout == null && widget.onCheckout != null) {
      fired = false;
    }
    if (widget.onCheckout == null) {
      progress = 0;
      dragging = false;
    }
  }

  void finish() {
    if (fired || widget.onCheckout == null) return;
    setState(() {
      fired = true;
      progress = 0;
      dragging = false;
    });
    widget.onCheckout!();
  }

  Future<void> confirm() async {
    if (confirming || fired || widget.onCheckout == null) return;
    confirming = true;
    try {
      final accepted = await showCupertinoDialog<bool>(
          context: context,
          builder: (context) => CupertinoAlertDialog(
                  title: const Text('퇴근할까요?'),
                  content:
                      const Text('퇴근하면 현재 로그인 세션이 종료됩니다. 저장한 근무 기록은 유지됩니다.'),
                  actions: [
                    CupertinoDialogAction(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('취소')),
                    CupertinoDialogAction(
                        isDestructiveAction: true,
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('퇴근 확인')),
                  ]));
      if (accepted == true && mounted) finish();
    } finally {
      confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onCheckout != null && !fired;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
          container: true,
          button: true,
          enabled: enabled,
          liveRegion: true,
          label: widget.onCheckout == null ? widget.status : '밀어서 퇴근',
          hint: enabled ? '왼쪽 손잡이를 오른쪽 끝까지 밀거나 두 번 눌러 확인창을 여세요.' : null,
          onTap: enabled ? confirm : null,
          child: ExcludeSemantics(
              child: SizedBox(
                  height: 64,
                  child: LayoutBuilder(builder: (context, constraints) {
                    final travel =
                        (constraints.maxWidth - 64).clamp(1.0, double.infinity);
                    return GestureDetector(
                      key: const ValueKey('checkout-slide-track'),
                      dragStartBehavior: DragStartBehavior.down,
                      onHorizontalDragStart: enabled
                          ? (details) => setState(() {
                                dragging = details.localPosition.dx <= 64;
                                progress = 0;
                              })
                          : null,
                      onHorizontalDragUpdate: enabled
                          ? (details) {
                              if (dragging) {
                                setState(() => progress =
                                    (progress + details.delta.dx / travel)
                                        .clamp(0.0, 1.0));
                              }
                            }
                          : null,
                      onHorizontalDragCancel: () => setState(() {
                        progress = 0;
                        dragging = false;
                      }),
                      onHorizontalDragEnd: enabled
                          ? (_) {
                              if (dragging && progress >= .9) {
                                finish();
                              } else {
                                setState(() {
                                  progress = 0;
                                  dragging = false;
                                });
                              }
                            }
                          : null,
                      child: Container(
                          height: 64,
                          decoration: BoxDecoration(
                              color: CupertinoColors.tertiarySystemFill
                                  .resolveFrom(context),
                              borderRadius: BorderRadius.circular(32)),
                          child: Stack(children: [
                            Center(
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 64),
                                    child: Text(
                                        widget.onCheckout == null
                                            ? widget.status
                                            : '밀어서 퇴근',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)))),
                            Positioned(
                                left: progress * travel + 4,
                                top: 4,
                                bottom: 4,
                                width: 56,
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        color: enabled
                                            ? CupertinoTheme.of(context)
                                                .primaryColor
                                            : CupertinoColors.systemGrey,
                                        shape: BoxShape.circle),
                                    child: const Icon(
                                        CupertinoIcons.chevron_right_2,
                                        color: CupertinoColors.white))),
                          ])),
                    );
                  })))),
      if (enabled)
        CupertinoButton(
            onPressed: confirm, child: const Text('밀기 어려우면 눌러서 확인')),
    ]);
  }
}
