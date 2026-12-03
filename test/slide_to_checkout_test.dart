import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/widgets/slide_to_checkout.dart';

void main() {
  testWidgets(
      'tap, short drag and wrong start cannot checkout; full handle drag fires once',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(CupertinoApp(
        home: CupertinoPageScaffold(
            child: Center(
                child: SizedBox(
                    width: 360,
                    child: SlideToCheckout(onCheckout: () => calls++))))));
    final track = find.byKey(const ValueKey('checkout-slide-track'));
    await tester.tap(track);
    expect(calls, 0);
    final origin = tester.getTopLeft(track);
    await tester.dragFrom(origin + const Offset(30, 32), const Offset(60, 0));
    await tester.pump();
    expect(calls, 0);
    await tester.dragFrom(origin + const Offset(160, 32), const Offset(180, 0));
    await tester.pump();
    expect(calls, 0);
    await tester.dragFrom(origin + const Offset(30, 32), const Offset(300, 0));
    await tester.pump();
    expect(calls, 1);
    await tester.dragFrom(origin + const Offset(30, 32), const Offset(300, 0));
    expect(calls, 1);
  });
  testWidgets(
      'accessible alternative requires explicit confirmation; cancel preserves state',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(CupertinoApp(
        home: CupertinoPageScaffold(
            child: SlideToCheckout(onCheckout: () => calls++))));
    await tester.tap(find.text('밀기 어려우면 눌러서 확인'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.text('밀기 어려우면 눌러서 확인'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('퇴근 확인'));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
}
