import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/widgets/glass_notice_dialog.dart';
void main() {
 testWidgets('notice fits narrow large text and dismisses without an action', (tester) async {
  tester.view.physicalSize = const Size(320,568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: Builder(builder:(context)=>Scaffold(body: TextButton(
   onPressed:()=>showDialog<void>(context:context,builder:(_)=>const MediaQuery(
    data:MediaQueryData(textScaler:TextScaler.linear(2),highContrast:true),
    child:GlassNoticeDialog(message:'먼저 체크리스트 질문에 모두 답변해 주세요. 완료 후 수거기를 조회할 수 있어요.'))),
   child:const Text('열기'))))));
  await tester.tap(find.text('열기'));await tester.pumpAndSettle();
  expect(find.text('수호천사 안내'),findsOneWidget);
  await tester.ensureVisible(find.text('확인'));
  await tester.tap(find.text('확인'));await tester.pumpAndSettle();
  expect(find.byType(GlassNoticeDialog),findsNothing);
  expect(tester.takeException(),isNull);
 });
}
