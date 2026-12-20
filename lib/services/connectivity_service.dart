import 'package:flutter/foundation.dart';
import 'connectivity_platform.dart';
import 'service_log_service.dart';

/// Browser online/offline state. Informational only: it never retries or
/// resends anything by itself.
abstract final class ConnectivityService {
  static final ValueNotifier<bool> online = ValueNotifier<bool>(true);
  static bool _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    online.value = browserOnline();
    listenBrowserConnectivity(update);
  }

  @visibleForTesting
  static void update(bool value) {
    if (online.value == value) return;
    online.value = value;
    ServiceLog.record(
      category: 'network',
      level: value ? 'info' : 'warning',
      code: value ? 'NET-ONLINE' : 'NET-OFFLINE',
      message: value ? '인터넷 연결이 복구되었습니다.' : '인터넷 연결이 끊겼습니다.',
    );
  }
}
