import 'dart:async';
import 'dart:js_interop';

@JS('navigator.geolocation.getCurrentPosition')
external void _position(JSFunction success, JSFunction error, JSObject options);
extension type _Position(JSObject _) implements JSObject {
  external _Coordinates get coords;
}
extension type _Coordinates(JSObject _) implements JSObject {
  external double get latitude;
  external double get longitude;
}

Future<(double, double)> weatherLocation() async {
  final result = Completer<(double, double)>();
  _position(
      ((_Position p) {
        if (!result.isCompleted) {
          result.complete((p.coords.latitude, p.coords.longitude));
        }
      }).toJS,
      ((JSAny error) {
        if (!result.isCompleted) {
          result.completeError(StateError('위치 권한 또는 위치 신호를 확인해 주세요.'));
        }
      }).toJS,
      {'enableHighAccuracy': false, 'timeout': 10000, 'maximumAge': 300000}
          .jsify()! as JSObject);
  return result.future.timeout(const Duration(seconds: 12));
}
