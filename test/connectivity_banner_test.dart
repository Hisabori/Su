import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suho_angel/services/connectivity_service.dart';
import 'package:suho_angel/services/service_log_service.dart';
import 'package:suho_angel/widgets/connectivity_banner.dart';
import 'storage_submission_test.dart' show MemoryStore;

void main() {
  testWidgets('offline banner appears, stays non-blocking, and clears on reconnect',
      (tester) async {
    ServiceLog.configureStore(MemoryStore());
    ConnectivityService.online.value = true;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ConnectivityBanner(
                child: Center(
                    child: ElevatedButton(
                        onPressed: () => taps++, child: const Text('작업'))))))); 
    expect(find.textContaining('오프라인입니다'), findsNothing);

    ConnectivityService.update(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('오프라인입니다'), findsOneWidget);
    await tester.tap(find.text('작업'));
    expect(taps, 1);
    expect(
        ServiceLog.entries.any((e) => e.code == 'NET-OFFLINE'), isTrue);

    ConnectivityService.update(true);
    await tester.pumpAndSettle();
    expect(find.textContaining('오프라인입니다'), findsNothing);
    expect(ServiceLog.entries.any((e) => e.code == 'NET-ONLINE'), isTrue);
  });
}
