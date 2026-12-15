import 'dart:js_interop';

@JS('downloadStressReport')
external JSPromise<JSAny?> _download(JSString payload);

Future<void> saveReport(String data) async {
  await _download(data.toJS).toDart;
}
