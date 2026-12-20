import 'package:flutter/material.dart';
import '../services/connectivity_service.dart';

/// Shows a non-blocking notice while offline. Saved work stays on the device;
/// nothing is resent automatically when the connection returns.
class ConnectivityBanner extends StatelessWidget {
  const ConnectivityBanner({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: ConnectivityService.online,
        builder: (context, online, _) => Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (!online)
              Positioned(
                left: 12,
                right: 12,
                top: MediaQuery.paddingOf(context).top + 8,
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  label: '오프라인 상태입니다. 로그인과 결과 저장은 연결 후 가능합니다.',
                  child: Material(
                    color: const Color(0xFF3A3A3C),
                    elevation: 4,
                    borderRadius: BorderRadius.circular(14),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(children: [
                        Icon(Icons.wifi_off, size: 18, color: Colors.white),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '오프라인입니다. 로그인·결과 저장은 연결 후 가능하며, 저장 대기 결과는 연결 뒤 근무 기록에서 직접 확인해 주세요.',
                            style: TextStyle(
                                color: Colors.white, fontSize: 13, height: 1.5),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}
