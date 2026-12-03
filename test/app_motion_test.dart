import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:suho_angel/widgets/app_motion.dart';
import 'package:suho_angel/theme/app_style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bundled animations parse without external artwork or image assets',
      () async {
    for (final name in ['loading', 'success']) {
      final data = await rootBundle.load('assets/animations/$name.json');
      final composition =
          await LottieComposition.fromBytes(data.buffer.asUint8List());
      expect(composition.duration.inMilliseconds, 1200);
      expect(composition.layers, isNotEmpty);
    }
  });
  testWidgets('reduced motion uses static feedback without Lottie',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppStyle.theme(),
        home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const AppMotion(success: true))));
    await tester.pumpAndSettle();
    expect(find.byType(Lottie), findsNothing);
    expect(find.byIcon(CupertinoIcons.checkmark_circle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
