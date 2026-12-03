import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/theme/app_style.dart';
import 'package:suho_angel/widgets/ios_controls.dart';

void main() {
  testWidgets(
      'default controls use Cupertino; disabled action cannot submit; legacy is preserved',
      (tester) async {
    final semantics = tester.ensureSemantics();
    var calls = 0;
    Widget app(ThemeData theme) => MaterialApp(
        theme: theme,
        home: Scaffold(
            body: Column(children: [
          AppButton.filled(onPressed: null, child: const Text('등록')),
          AppButton.plain(onPressed: () => calls++, child: const Text('취소')),
          const AppTextField(decoration: InputDecoration(labelText: '검색')),
        ])));
    await tester.pumpWidget(app(AppStyle.theme()));
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.bySemanticsLabel('등록'), findsOneWidget);
    await tester.tap(find.text('등록'));
    expect(calls, 0);
    await tester.tap(find.text('취소'));
    expect(calls, 1);
    await tester.pumpWidget(app(AppStyle.legacyTheme()));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    semantics.dispose();
  });
}
