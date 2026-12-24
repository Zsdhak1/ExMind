import 'package:web/web.dart' as web;

bool _signaled = false;

void notifyWebFirstFrameReadyImpl() {
  if (_signaled) return;
  _signaled = true;
  try {
    web.window.dispatchEvent(web.Event('exmind-first-frame'));
  } catch (_) {}
}
