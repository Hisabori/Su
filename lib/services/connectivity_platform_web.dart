import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _onLine;

@JS('window.addEventListener')
external void _addListener(JSString type, JSFunction callback);

bool browserOnline() {
  try {
    return _onLine;
  } catch (_) {
    return true;
  }
}

void listenBrowserConnectivity(void Function(bool online) onChange) {
  try {
    _addListener('online'.toJS, (() => onChange(true)).toJS);
    _addListener('offline'.toJS, (() => onChange(false)).toJS);
  } catch (_) {
    // Missing browser events leave the app in its normal online state.
  }
}
