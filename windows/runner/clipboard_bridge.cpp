#include "clipboard_bridge.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstring>
#include <string>
#include <vector>

namespace {

constexpr char kChannelName[] = "exmind/clipboard";
constexpr size_t kMaxPayloadBytes = 4u * 1024u * 1024u;  // 4 MB cap

class ClipboardGuard {
 public:
  explicit ClipboardGuard(HWND hwnd) {
    for (int attempt = 0; attempt < 3; ++attempt) {
      if (OpenClipboard(hwnd)) {
        open_ = true;
        return;
      }
      Sleep(5);
    }
  }

  ~ClipboardGuard() {
    if (open_) {
      CloseClipboard();
    }
  }

  bool is_open() const { return open_; }

 private:
  bool open_ = false;
};

class GlobalLockGuard {
 public:
  explicit GlobalLockGuard(HANDLE handle) : handle_(handle) {
    if (handle_ != nullptr) {
      data_ = GlobalLock(handle_);
    }
  }

  ~GlobalLockGuard() {
    if (handle_ != nullptr && data_ != nullptr) {
      GlobalUnlock(handle_);
    }
  }

  const void* data() const { return data_; }

 private:
  HANDLE handle_ = nullptr;
  void* data_ = nullptr;
};

std::string WideToUtf8(const wchar_t* wstr, size_t wchar_count) {
  if (wstr == nullptr || wchar_count == 0) {
    return {};
  }
  const int needed = WideCharToMultiByte(
      CP_UTF8, 0, wstr, static_cast<int>(wchar_count), nullptr, 0, nullptr,
      nullptr);
  if (needed <= 0) {
    return {};
  }
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wstr, static_cast<int>(wchar_count),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::string ReadUnicodeText() {
  if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    return {};
  }
  HANDLE handle = GetClipboardData(CF_UNICODETEXT);
  if (handle == nullptr) {
    return {};
  }
  const SIZE_T byte_size = GlobalSize(handle);
  if (byte_size == 0) {
    return {};
  }
  GlobalLockGuard lock(handle);
  const auto* wstr = static_cast<const wchar_t*>(lock.data());
  if (wstr == nullptr) {
    return {};
  }
  const size_t max_chars =
      std::min<size_t>(byte_size, kMaxPayloadBytes) / sizeof(wchar_t);
  size_t len = 0;
  while (len < max_chars && wstr[len] != L'\0') {
    ++len;
  }
  return WideToUtf8(wstr, len);
}

std::string DecodeRawBytesToUtf8(const unsigned char* bytes, size_t raw_size) {
  if (bytes == nullptr || raw_size == 0) {
    return {};
  }
  size_t size = std::min(raw_size, kMaxPayloadBytes);

  // Detect UTF-16LE BOM (0xFF 0xFE).
  if (size >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    const size_t body_bytes = size - 2;
    const size_t max_chars = body_bytes / 2;
    std::vector<wchar_t> wbuf(max_chars);
    std::memcpy(wbuf.data(), bytes + 2, max_chars * sizeof(wchar_t));
    size_t len = 0;
    while (len < max_chars && wbuf[len] != L'\0') {
      ++len;
    }
    return WideToUtf8(wbuf.data(), len);
  }

  // Detect UTF-16LE without BOM (common for Windows Word MathML clipboard).
  size_t sample_len = std::min<size_t>(size, 64);
  if (sample_len >= 4) {
    size_t zero_odd = 0;
    size_t pairs = sample_len / 2;
    for (size_t i = 0; i < pairs; ++i) {
      if (bytes[i * 2 + 1] == 0 && bytes[i * 2] != 0) {
        ++zero_odd;
      }
    }
    if (zero_odd >= pairs / 2) {
      const size_t max_chars = size / 2;
      std::vector<wchar_t> wbuf(max_chars);
      std::memcpy(wbuf.data(), bytes, max_chars * sizeof(wchar_t));
      size_t len = 0;
      while (len < max_chars && wbuf[len] != L'\0') {
        ++len;
      }
      return WideToUtf8(wbuf.data(), len);
    }
  }

  // Trim at first NUL byte for UTF-8 / ANSI payloads.
  size_t len = 0;
  while (len < size && bytes[len] != 0) {
    ++len;
  }
  if (len == 0) {
    return {};
  }
  // Strip UTF-8 BOM if present.
  size_t start = 0;
  if (len >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
    start = 3;
  }
  return std::string(reinterpret_cast<const char*>(bytes + start), len - start);
}

std::string ReadNamedFormatUtf8(const wchar_t* format_name) {
  const UINT format = RegisterClipboardFormatW(format_name);
  if (format == 0 || !IsClipboardFormatAvailable(format)) {
    return {};
  }
  HANDLE handle = GetClipboardData(format);
  if (handle == nullptr) {
    return {};
  }
  const SIZE_T byte_size = GlobalSize(handle);
  if (byte_size == 0) {
    return {};
  }
  GlobalLockGuard lock(handle);
  const auto* bytes = static_cast<const unsigned char*>(lock.data());
  return DecodeRawBytesToUtf8(bytes, static_cast<size_t>(byte_size));
}

}  // namespace

ClipboardBridge::ClipboardBridge() = default;

ClipboardBridge::~ClipboardBridge() {
  OnDestroy();
}

void ClipboardBridge::Attach(HWND hwnd, flutter::BinaryMessenger* messenger) {
  OnDestroy();
  hwnd_ = hwnd;
  if (messenger == nullptr) {
    return;
  }
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });
}

void ClipboardBridge::OnDestroy() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  hwnd_ = nullptr;
}

void ClipboardBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (method_call.method_name() == "readRichClipboard") {
    result->Success(flutter::EncodableValue(ReadRichClipboard()));
    return;
  }
  result->NotImplemented();
}

flutter::EncodableMap ClipboardBridge::ReadRichClipboard() const {
  flutter::EncodableMap out;
  ClipboardGuard guard(hwnd_);
  if (!guard.is_open()) {
    return out;
  }

  const std::string plain = ReadUnicodeText();
  if (!plain.empty()) {
    out[flutter::EncodableValue("plainText")] = flutter::EncodableValue(plain);
  }

  const std::string html = ReadNamedFormatUtf8(L"HTML Format");
  if (!html.empty()) {
    out[flutter::EncodableValue("html")] = flutter::EncodableValue(html);
  }

  std::string mathml = ReadNamedFormatUtf8(L"MathML");
  if (mathml.empty()) {
    mathml = ReadNamedFormatUtf8(L"application/mathml+xml");
  }
  if (!mathml.empty()) {
    out[flutter::EncodableValue("mathml")] = flutter::EncodableValue(mathml);
  }

  return out;
}
