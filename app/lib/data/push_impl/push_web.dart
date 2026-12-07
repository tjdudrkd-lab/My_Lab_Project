import 'dart:js_interop';

/// web/push.js 가 만들어 두는 window.hangeoleumPush
@JS('hangeoleumPush')
external _HangeoleumPush? get _push;

extension type _HangeoleumPush._(JSObject _) implements JSObject {
  external JSString status();
  external JSPromise<JSString> enable(JSString configJson);
  external JSPromise<JSString> disable();
}

/// unsupported / ios-home / default / granted / denied
String status() => _push?.status().toDart ?? 'unsupported';

/// "ok:<기기토큰>" 또는 "err:<이유>"
Future<String> enable(String configJson) async {
  final p = _push;
  if (p == null) return 'err:unsupported';
  return (await p.enable(configJson.toJS).toDart).toDart;
}

Future<String> disable() async {
  final p = _push;
  if (p == null) return 'ok';
  return (await p.disable().toDart).toDart;
}
