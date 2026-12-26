import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// 网页端通用隐藏 `<input type="file">` 文件选择 helper（带 `cancel` 与窗口回焦兜底）。
Future<List<web.File>> pickBrowserFiles({
  bool multiple = true,
  String? accept,
}) {
  final completer = Completer<List<web.File>>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = multiple;
  if (accept != null && accept.isNotEmpty) {
    input.accept = accept;
  }
  input.style.display = 'none';
  web.document.body?.append(input);

  var finished = false;
  Timer? focusFallbackTimer;
  late final JSFunction onChange;
  late final JSFunction onCancel;
  late final JSFunction onWindowFocus;

  void finish(List<web.File> result) {
    if (finished) return;
    finished = true;
    focusFallbackTimer?.cancel();
    input.removeEventListener('change', onChange);
    input.removeEventListener('cancel', onCancel);
    web.window.removeEventListener('focus', onWindowFocus);
    input.remove();
    if (!completer.isCompleted) completer.complete(result);
  }

  List<web.File> readInputFiles() {
    final list = input.files;
    if (list == null || list.length == 0) return const <web.File>[];
    final res = <web.File>[];
    for (var i = 0; i < list.length; i++) {
      final f = list.item(i);
      if (f != null) res.add(f);
    }
    return res;
  }

  onChange = ((web.Event _) {
    finish(readInputFiles());
  }).toJS;

  onCancel = ((web.Event _) {
    finish(const <web.File>[]);
  }).toJS;

  onWindowFocus = ((web.Event _) {
    focusFallbackTimer?.cancel();
    focusFallbackTimer = Timer(const Duration(milliseconds: 650), () {
      finish(readInputFiles());
    });
  }).toJS;

  input.addEventListener('change', onChange);
  input.addEventListener('cancel', onCancel);
  web.window.addEventListener('focus', onWindowFocus);
  input.click();

  return completer.future;
}
