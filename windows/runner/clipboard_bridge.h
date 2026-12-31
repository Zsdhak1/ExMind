#ifndef RUNNER_CLIPBOARD_BRIDGE_H_
#define RUNNER_CLIPBOARD_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Native Win32 bridge exposing CF_UNICODETEXT, CF_HTML ("HTML Format"), and
// MathML clipboard payloads over MethodChannel("exmind/clipboard") with zero
// PowerShell dependency.
class ClipboardBridge {
 public:
  ClipboardBridge();
  ~ClipboardBridge();

  void Attach(HWND hwnd, flutter::BinaryMessenger* messenger);
  void OnDestroy();

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableMap ReadRichClipboard() const;

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_CLIPBOARD_BRIDGE_H_
